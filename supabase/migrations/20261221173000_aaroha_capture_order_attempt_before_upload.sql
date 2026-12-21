-- Capture customer order details before attempting the large TXT upload.
-- Existing orders are backfilled as placed; new orders begin as initiated.
alter table public.aaroha_orders
  add column if not exists upload_status text not null default 'placed',
  add column if not exists upload_error text,
  add column if not exists attempt_token text;

alter table public.aaroha_orders
  alter column upload_status set default 'initiated';

alter table public.aaroha_orders
  drop constraint if exists aaroha_orders_upload_status_check;
alter table public.aaroha_orders
  add constraint aaroha_orders_upload_status_check
  check (upload_status in ('initiated','uploading','upload_failed','placed'));

-- A random per-attempt token allows the public booth client to update only
-- the upload state for the order it just registered. The token is never selected
-- by the customer-facing API and is not included in Workstation queries.
create or replace function public.update_aaroha_order_upload(
  p_order_id text,
  p_attempt_token text,
  p_upload_status text,
  p_file_path text default null,
  p_upload_error text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  changed integer;
begin
  if p_order_id is null or p_order_id !~ '^A26-[0-9]{1,8}$'
     or p_attempt_token is null or length(p_attempt_token) < 32 then
    raise exception 'Invalid order attempt credentials' using errcode = '22023';
  end if;

  if p_upload_status not in ('uploading','upload_failed','placed') then
    raise exception 'Invalid upload status' using errcode = '22023';
  end if;

  if p_upload_status = 'placed' and coalesce(p_file_path,'') = '' then
    raise exception 'A stored file is required before confirming an order' using errcode = '22023';
  end if;

  update public.aaroha_orders
     set upload_status = p_upload_status,
         file_path = case when p_upload_status = 'placed' then p_file_path else file_path end,
         upload_error = case when p_upload_status = 'upload_failed' then left(coalesce(p_upload_error,'Upload failed'),500) else null end
   where order_id = upper(trim(p_order_id))
     and attempt_token = p_attempt_token;

  get diagnostics changed = row_count;
  if changed = 0 then
    raise exception 'Order attempt not found or expired' using errcode = 'P0002';
  end if;

  return jsonb_build_object('order_id',upper(trim(p_order_id)),'upload_status',p_upload_status);
end;
$function$;

revoke all on function public.update_aaroha_order_upload(text,text,text,text,text) from public;
grant execute on function public.update_aaroha_order_upload(text,text,text,text,text) to anon, authenticated;
