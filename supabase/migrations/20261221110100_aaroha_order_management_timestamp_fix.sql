-- Return the persisted production timestamp, not the current save time, when only payment changes.
create or replace function public.update_aaroha_order_management(
  p_order_id text,
  p_payment_status text,
  p_production_status text
)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $function$
declare
  old_status text;
  changed_at timestamptz := now();
  saved_status_updated_at timestamptz;
begin
  if lower(coalesce(auth.jwt() ->> 'email','')) <> 'bnonlyuser@gmail.com' then
    raise exception 'Not authorized to manage AAROHA orders' using errcode = '42501';
  end if;
  if p_payment_status not in ('unpaid','paid') then
    raise exception 'Invalid payment status' using errcode = '22023';
  end if;
  if p_production_status not in ('received','processing','printed','ready','collected') then
    raise exception 'Invalid production status' using errcode = '22023';
  end if;
  select production_status into old_status
  from public.aaroha_orders
  where order_id = upper(trim(p_order_id))
  for update;
  if not found then
    raise exception 'Order not found' using errcode = 'P0002';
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
$function$;
