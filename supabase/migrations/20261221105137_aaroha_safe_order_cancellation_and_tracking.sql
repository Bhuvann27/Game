-- AAROHA safe operator cancellation. Orders are retained for audit/history.
alter table public.aaroha_orders
  add column if not exists order_state text not null default 'active',
  add column if not exists cancelled_at timestamptz;

do $$
begin
  if not exists (select 1 from pg_constraint where conrelid='public.aaroha_orders'::regclass and conname='aaroha_orders_order_state_check') then
    alter table public.aaroha_orders add constraint aaroha_orders_order_state_check check (order_state in ('active','cancelled'));
  end if;
end $$;

CREATE OR REPLACE FUNCTION public.cancel_aaroha_order(p_order_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  current_order record;
begin
  if lower(coalesce(auth.jwt() ->> 'email','')) <> 'bhuvan.mtis@gmail.com' then
    raise exception 'Not authorized to cancel AAROHA orders' using errcode = '42501';
  end if;

  select order_id, payment_status, production_status, order_state
    into current_order
  from public.aaroha_orders
  where order_id = upper(trim(p_order_id))
  for update;

  if not found then
    raise exception 'Order not found' using errcode = 'P0002';
  end if;

  if current_order.order_state = 'cancelled' then
    return jsonb_build_object('order_id', current_order.order_id, 'order_state', 'cancelled', 'already_cancelled', true);
  end if;

  if current_order.payment_status <> 'unpaid' then
    raise exception 'This order cannot be cancelled because payment has already been received.' using errcode = '22023';
  end if;

  if current_order.production_status <> 'received' then
    raise exception 'This order can no longer be cancelled because production has started.' using errcode = '22023';
  end if;

  update public.aaroha_orders
  set order_state = 'cancelled',
      cancelled_at = now(),
      status_updated_at = now()
  where order_id = current_order.order_id;

  return jsonb_build_object('order_id', current_order.order_id, 'order_state', 'cancelled', 'already_cancelled', false);
end;
$function$

revoke all on function public.cancel_aaroha_order(text) from public, anon;
grant execute on function public.cancel_aaroha_order(text) to authenticated;

CREATE OR REPLACE FUNCTION public.get_aaroha_order_tracking(p_order_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  result jsonb;
begin
  if p_order_id is null or p_order_id !~ '^A26-[0-9]{1,8}$' then
    return jsonb_build_object('found', false);
  end if;

  select jsonb_build_object(
    'found', true,
    'order_id', o.order_id,
    'created_at', o.created_at,
    'production_status', o.production_status,
    'status_updated_at', o.status_updated_at,
    'order_state', o.order_state,
    'cancelled_at', o.cancelled_at,
    'timeline', coalesce((
      select jsonb_agg(jsonb_build_object(
        'status', h.production_status,
        'created_at', h.created_at
      ) order by h.created_at asc)
      from public.aaroha_order_status_history h
      where h.order_id = o.order_id
    ), jsonb_build_array(jsonb_build_object(
      'status', 'received',
      'created_at', o.created_at
    )))
  )
  into result
  from public.aaroha_orders o
  where o.order_id = upper(trim(p_order_id));

  return coalesce(result, jsonb_build_object('found', false));
end;
$function$

revoke all on function public.get_aaroha_order_tracking(text) from public;
grant execute on function public.get_aaroha_order_tracking(text) to anon, authenticated;

CREATE OR REPLACE FUNCTION public.update_aaroha_order_management(p_order_id text, p_payment_status text, p_production_status text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  old_status text;
  current_order_state text;
  changed_at timestamptz := now();
  saved_status_updated_at timestamptz;
begin
  if lower(coalesce(auth.jwt() ->> 'email','')) <> 'bhuvan.mtis@gmail.com' then
    raise exception 'Not authorized to manage AAROHA orders' using errcode = '42501';
  end if;
  if p_payment_status not in ('unpaid','paid') then
    raise exception 'Invalid payment status' using errcode = '22023';
  end if;
  if p_production_status not in ('received','processing','printed','ready','collected') then
    raise exception 'Invalid production status' using errcode = '22023';
  end if;

  select production_status, order_state
    into old_status, current_order_state
  from public.aaroha_orders
  where order_id = upper(trim(p_order_id))
  for update;

  if not found then
    raise exception 'Order not found' using errcode = 'P0002';
  end if;
  if current_order_state = 'cancelled' then
    raise exception 'This order has been cancelled and cannot be edited.' using errcode = '22023';
  end if;

  update public.aaroha_orders
  set payment_status = p_payment_status,
      production_status = p_production_status,
      status_updated_at = case when old_status is distinct from p_production_status then changed_at else status_updated_at end,
      print_status = case when p_production_status in ('printed','ready','collected') then 'printed' else 'pending' end
  where order_id = upper(trim(p_order_id));

  if old_status is distinct from p_production_status then
    insert into public.aaroha_order_status_history(order_id, production_status, created_at)
    values (upper(trim(p_order_id)), p_production_status, changed_at);
  end if;

  select status_updated_at into saved_status_updated_at
  from public.aaroha_orders where order_id = upper(trim(p_order_id));

  return jsonb_build_object(
    'order_id', upper(trim(p_order_id)),
    'payment_status', p_payment_status,
    'production_status', p_production_status,
    'status_updated_at', saved_status_updated_at
  );
end;
$function$


CREATE OR REPLACE FUNCTION public.get_aaroha_analytics(p_since timestamp with time zone, p_until timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  result jsonb;
begin
  if lower(coalesce(auth.jwt() ->> 'email','')) <> 'bhuvan.mtis@gmail.com' then
    raise exception 'Not authorized to view AAROHA analytics' using errcode = '42501';
  end if;

  with ev as (
    select * from public.aaroha_analytics_events
    where created_at >= p_since and created_at < p_until
  ),
  ord as (
    select * from public.aaroha_orders
    where created_at >= p_since and created_at < p_until
      and order_state <> 'cancelled'
  ),
  event_daily as (
    select created_at::date as day,
      count(*) filter (where event_name = 'page_view') as page_views,
      count(distinct session_id) filter (where event_name = 'upload_started') as upload_sessions,
      count(*) filter (where event_name = 'photo_uploaded') as photos_uploaded
    from ev group by created_at::date
  ),
  order_daily as (
    select created_at::date as day,
      count(*) as orders,
      coalesce(sum(total_amount_inr),0) as order_value
    from ord group by created_at::date
  )
  select jsonb_build_object(
    'generated_at', now(),
    'window_start', p_since,
    'window_end', p_until,
    'summary', jsonb_build_object(
      'visitors', (select count(distinct visitor_id) from ev where event_name = 'page_view'),
      'sessions', (select count(distinct session_id) from ev where event_name = 'page_view'),
      'page_views', (select count(*) from ev where event_name = 'page_view'),
      'upload_started_sessions', (select count(distinct session_id) from ev where event_name = 'upload_started'),
      'upload_attempts', (select count(*) from ev where event_name = 'upload_started'),
      'photo_uploaded_sessions', (select count(distinct session_id) from ev where event_name = 'photo_uploaded'),
      'photos_uploaded', (select count(*) from ev where event_name = 'photo_uploaded'),
      'upload_failed_sessions', (select count(distinct session_id) from ev where event_name = 'photo_upload_failed'),
      'design_added_sessions', (select count(distinct session_id) from ev where event_name = 'design_added_to_cart'),
      'cart_sessions', (select count(distinct session_id) from ev where event_name = 'cart_opened'),
      'checkout_sessions', (select count(distinct session_id) from ev where event_name = 'order_started'),
      'whatsapp_sessions', (select count(distinct session_id) from ev where event_name = 'whatsapp_opened'),
      'tracked_orders', (select count(distinct session_id) from ev where event_name = 'order_created'),
      'tracked_order_visitors', (select count(distinct visitor_id) from ev where event_name = 'order_created'),
      'orders', (select count(*) from ord),
      'paid_orders', (select count(*) from ord where payment_status = 'paid'),
      'pending_payment_orders', (select count(*) from ord where payment_status = 'unpaid'),
      'printed_orders', (select count(*) from ord where print_status = 'printed'),
      'pending_print_orders', (select count(*) from ord where print_status = 'pending'),
      'order_value_inr', (select coalesce(sum(total_amount_inr),0) from ord),
      'paid_revenue_inr', (select coalesce(sum(total_amount_inr),0) from ord where payment_status = 'paid'),
      'total_copies', (select coalesce(sum(total_copies),0) from ord),
      'total_designs', (select coalesce(sum(total_designs),0) from ord),
      'average_order_value_inr', (select coalesce(round(avg(total_amount_inr),2),0) from ord),
      'average_session_seconds', (select coalesce(round(avg(case when jsonb_typeof(metadata->'duration_seconds') = 'number' then (metadata->>'duration_seconds')::numeric end),1),0) from ev where event_name = 'session_end'),
      'order_conversion_percent', case
        when (select count(distinct visitor_id) from ev where event_name = 'page_view') = 0 then 0
        else round(100.0 * (select count(distinct visitor_id) from ev where event_name = 'order_created') /
          (select count(distinct visitor_id) from ev where event_name = 'page_view'), 2)
      end
    ),
    'funnel', coalesce((
      select jsonb_agg(jsonb_build_object('key', step_key, 'label', label, 'sessions', sessions) order by sort_order)
      from (values
        (1,'visitors','Visitors', (select count(distinct session_id) from ev where event_name = 'page_view')),
        (2,'upload_started','Started photo upload', (select count(distinct session_id) from ev where event_name = 'upload_started')),
        (3,'photo_uploaded','Uploaded at least one photo', (select count(distinct session_id) from ev where event_name = 'photo_uploaded')),
        (4,'style','Reached Style Studio', (select count(distinct session_id) from ev where event_name = 'step_view' and route = 'style')),
        (5,'cart','Opened cart', (select count(distinct session_id) from ev where event_name = 'cart_opened')),
        (6,'checkout','Started order', (select count(distinct session_id) from ev where event_name = 'order_started')),
        (7,'order','Order created', (select count(distinct session_id) from ev where event_name = 'order_created'))
      ) as f(sort_order,step_key,label,sessions)
    ), '[]'::jsonb),
    'sections', coalesce((
      select jsonb_agg(jsonb_build_object('route', route, 'sessions', sessions) order by sort_order)
      from (
        select route, count(distinct session_id) as sessions,
          case route when 'welcome' then 1 when 'photo:0' then 2 when 'photo:1' then 3
            when 'photo:2' then 4 when 'style' then 5 when 'cart' then 6 when 'confirmed' then 7 else 99 end as sort_order
        from ev where event_name = 'step_view' and route is not null
        group by route
      ) s
    ), '[]'::jsonb),
    'events', coalesce((
      select jsonb_agg(jsonb_build_object('event', event_name, 'count', event_count, 'sessions', sessions) order by event_name)
      from (select event_name,count(*) event_count,count(distinct session_id) sessions from ev group by event_name) x
    ), '[]'::jsonb),
    'daily', coalesce((
      select jsonb_agg(jsonb_build_object(
        'day', coalesce(e.day,o.day),'visits',coalesce(e.page_views,0),
        'upload_sessions',coalesce(e.upload_sessions,0),'photos_uploaded',coalesce(e.photos_uploaded,0),
        'orders',coalesce(o.orders,0),'order_value_inr',coalesce(o.order_value,0)
      ) order by coalesce(e.day,o.day))
      from event_daily e full outer join order_daily o on o.day=e.day
    ), '[]'::jsonb),
    'hourly', coalesce((
      select jsonb_agg(jsonb_build_object('hour',h.bucket,'visits',coalesce(v.visits,0),
        'unique_visitors',coalesce(v.unique_visitors,0),'sessions',coalesce(v.sessions,0)) order by h.bucket)
      from generate_series(date_trunc('hour',p_since),date_trunc('hour',p_until),interval '1 hour') h(bucket)
      left join (
        select date_trunc('hour',created_at) bucket,
          count(*) filter(where event_name='page_view') visits,
          count(distinct visitor_id) filter(where event_name='page_view') unique_visitors,
          count(distinct session_id) filter(where event_name='page_view') sessions
        from ev group by 1
      ) v on v.bucket=h.bucket
    ), '[]'::jsonb),
    'visitor_opens', coalesce((
      select jsonb_agg(jsonb_build_object('opened_at',opened_at) order by opened_at desc)
      from (select min(created_at) opened_at from ev where event_name='page_view'
        group by visitor_id order by min(created_at) desc limit 200) x
    ), '[]'::jsonb),
    'sources', coalesce((
      select jsonb_agg(jsonb_build_object('source',source,'sessions',sessions) order by sessions desc)
      from (select coalesce(nullif(utm_source,''),nullif(source_host,''),'Direct / unknown') source,
        count(distinct session_id) sessions from ev where event_name='page_view' group by 1) x
    ), '[]'::jsonb),
    'devices', coalesce((
      select jsonb_agg(jsonb_build_object('device',device_type,'sessions',sessions) order by sessions desc)
      from (select coalesce(device_type,'unknown') device_type,count(distinct session_id) sessions
        from ev where event_name='page_view' group by 1) x
    ), '[]'::jsonb),
    'device_details', coalesce((
      select jsonb_agg(jsonb_build_object('device',device_type,'model',model,'browser',browser,'os',os,'sessions',sessions) order by sessions desc)
      from (
        select coalesce(device_type,'unknown') device_type,
          coalesce(metadata->'device_info'->>'model','Model not shared by browser') model,
          coalesce(metadata->'device_info'->>'browser','Unknown browser') browser,
          coalesce(metadata->'device_info'->>'os','Unknown OS') os,
          count(distinct session_id) sessions
        from ev where event_name='page_view' group by 1,2,3,4
      ) x
    ), '[]'::jsonb),
    'recent_orders', coalesce((
      select jsonb_agg(jsonb_build_object(
        'order_id',order_id,'created_at',created_at,'student_name',student_name,'student_phone',student_phone,
        'designs',total_designs,'copies',total_copies,'amount_inr',total_amount_inr,
        'payment_status',payment_status,'print_status',print_status,'items',designs
      ) order by created_at desc)
      from (select * from ord order by created_at desc limit 100) recent
    ), '[]'::jsonb),
    'recent_events', coalesce((
      select jsonb_agg(jsonb_build_object(
        'event',event_name,'route',route,'format',format,'photo_index',photo_index,'created_at',created_at,
        'device_type',device_type,'model',metadata->'device_info'->>'model',
        'browser',metadata->'device_info'->>'browser','os',metadata->'device_info'->>'os',
        'visitor_id',visitor_id,'session_id',session_id
      ) order by created_at desc)
      from ev
    ), '[]'::jsonb)
  ) into result;

  return result;
end;
$function$

