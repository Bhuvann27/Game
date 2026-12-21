alter table public.aaroha_orders
  add column if not exists order_state text not null default 'active',
  add column if not exists cancelled_at timestamptz;

alter table public.aaroha_orders
  drop constraint if exists aaroha_orders_order_state_check;
alter table public.aaroha_orders
  add constraint aaroha_orders_order_state_check
  check (order_state in ('active','cancelled'));

create or replace function public.cancel_aaroha_order(p_order_id text)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $function$
declare
  changed_at timestamptz := now();
  current_payment text;
  current_production text;
  current_state text;
begin
  if lower(coalesce(auth.jwt() ->> 'email','')) <> 'bhuvan.mtis@gmail.com' then
    raise exception 'Not authorized to cancel AAROHA orders' using errcode = '42501';
  end if;
  select payment_status, production_status, order_state
    into current_payment, current_production, current_state
  from public.aaroha_orders where order_id = upper(trim(p_order_id)) for update;
  if not found then raise exception 'Order not found' using errcode = 'P0002'; end if;
  if current_state = 'cancelled' then
    return jsonb_build_object('order_id',upper(trim(p_order_id)),'order_state','cancelled','already_cancelled',true);
  end if;
  if current_payment = 'paid' or current_production <> 'received' then
    raise exception 'Only unpaid orders that have not entered production can be cancelled here.' using errcode = '22023';
  end if;
  update public.aaroha_orders set order_state='cancelled',cancelled_at=changed_at
   where order_id=upper(trim(p_order_id));
  return jsonb_build_object('order_id',upper(trim(p_order_id)),'order_state','cancelled','cancelled_at',changed_at);
end;
$function$;

revoke all on function public.cancel_aaroha_order(text) from public;
grant execute on function public.cancel_aaroha_order(text) to authenticated;

create or replace function public.get_aaroha_order_tracking(p_order_id text)
returns jsonb language plpgsql stable security definer set search_path = ''
as $function$
declare result jsonb;
begin
  if p_order_id is null or p_order_id !~ '^A26-[0-9]{1,8}$' then return jsonb_build_object('found',false); end if;
  select jsonb_build_object(
    'found',true,'order_id',o.order_id,'created_at',o.created_at,
    'production_status',o.production_status,'status_updated_at',o.status_updated_at,
    'order_state',o.order_state,'cancelled_at',o.cancelled_at,
    'timeline',coalesce((
      select jsonb_agg(jsonb_build_object('status',h.production_status,'created_at',h.created_at) order by h.created_at asc)
      from public.aaroha_order_status_history h where h.order_id=o.order_id
    ),jsonb_build_array(jsonb_build_object('status','received','created_at',o.created_at)))
  ) into result from public.aaroha_orders o where o.order_id=upper(trim(p_order_id));
  return coalesce(result,jsonb_build_object('found',false));
end;
$function$;
