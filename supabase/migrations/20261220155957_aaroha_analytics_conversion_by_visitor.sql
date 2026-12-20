CREATE OR REPLACE FUNCTION public.get_aaroha_analytics(p_since timestamp with time zone, p_until timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare
  result jsonb;
begin
  if coalesce(auth.jwt() ->> 'email', '') <> 'bnonlyuser@gmail.com' then
    raise exception 'Not authorized to view AAROHA analytics' using errcode = '42501';
  end if;

  with ev as (
    select * from public.aaroha_analytics_events
    where created_at >= p_since and created_at < p_until
  ),
  ord as (
    select * from public.aaroha_orders
    where created_at >= p_since and created_at < p_until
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
        else round(
          100.0 * (select count(distinct visitor_id) from ev where event_name = 'order_created') /
          (select count(distinct visitor_id) from ev where event_name = 'page_view'), 2
        )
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
      from (
        select event_name, count(*) as event_count, count(distinct session_id) as sessions
        from ev group by event_name
      ) x
    ), '[]'::jsonb),
    'daily', coalesce((
      select jsonb_agg(jsonb_build_object(
        'day', coalesce(e.day,o.day),
        'visits', coalesce(e.page_views,0),
        'upload_sessions', coalesce(e.upload_sessions,0),
        'photos_uploaded', coalesce(e.photos_uploaded,0),
        'orders', coalesce(o.orders,0),
        'order_value_inr', coalesce(o.order_value,0)
      ) order by coalesce(e.day,o.day))
      from event_daily e full outer join order_daily o on o.day = e.day
    ), '[]'::jsonb),
    'sources', coalesce((
      select jsonb_agg(jsonb_build_object('source', source, 'sessions', sessions) order by sessions desc)
      from (
        select coalesce(nullif(utm_source,''), nullif(source_host,''), 'Direct / unknown') as source,
          count(distinct session_id) as sessions
        from ev where event_name = 'page_view'
        group by 1
      ) x
    ), '[]'::jsonb),
    'devices', coalesce((
      select jsonb_agg(jsonb_build_object('device', device_type, 'sessions', sessions) order by sessions desc)
      from (
        select coalesce(device_type,'unknown') as device_type, count(distinct session_id) as sessions
        from ev where event_name = 'page_view'
        group by 1
      ) x
    ), '[]'::jsonb),
    'recent_orders', coalesce((
      select jsonb_agg(jsonb_build_object(
        'order_id', order_id, 'created_at', created_at, 'designs', total_designs,
        'copies', total_copies, 'amount_inr', total_amount_inr,
        'payment_status', payment_status, 'print_status', print_status
      ) order by created_at desc)
      from (select * from ord order by created_at desc limit 25) recent
    ), '[]'::jsonb),
    'recent_events', coalesce((
      select jsonb_agg(jsonb_build_object(
        'event', event_name, 'route', route, 'format', format,
        'photo_index', photo_index, 'created_at', created_at
      ) order by created_at desc)
      from (select * from ev order by created_at desc limit 40) recent
    ), '[]'::jsonb)
  ) into result;

  return result;
end;
$function$
;
revoke all on function public.get_aaroha_analytics(timestamptz,timestamptz) from public, anon, authenticated;
grant execute on function public.get_aaroha_analytics(timestamptz,timestamptz) to authenticated;
