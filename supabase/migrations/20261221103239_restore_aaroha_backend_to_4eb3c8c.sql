-- Restore AAROHA runtime schema to the state represented by commit 4eb3c8c.
-- Existing orders, status history, and analytics events are preserved.
-- The later private TXT bucket is empty; its policies are removed and it is left private/inert
-- because Supabase protects storage metadata from direct SQL deletion.

drop function if exists public.update_aaroha_order_upload(text,text,text,text,text);
drop function if exists public.cancel_aaroha_order(text);

drop policy if exists "AAROHA booth can upload order TXT" on storage.objects;
drop policy if exists "AAROHA operator can read order TXT" on storage.objects;

create or replace function public.get_aaroha_order_tracking(p_order_id text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $function$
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
$function$;

revoke all on function public.get_aaroha_order_tracking(text) from public;
grant execute on function public.get_aaroha_order_tracking(text) to anon, authenticated;

do $restore_analytics$
declare
  definition text;
  updated text;
begin
  definition := pg_get_functiondef('public.get_aaroha_analytics(timestamptz,timestamptz)'::regprocedure);
  updated := replace(definition, E'      and order_state <> ''cancelled''\n', '');
  if updated = definition then
    raise exception 'Expected post-4eb3c8c analytics filter was not found; refusing partial rollback.';
  end if;
  execute updated;
end;
$restore_analytics$;

alter table public.aaroha_orders
  drop column if exists file_path,
  drop column if exists upload_status,
  drop column if exists upload_error,
  drop column if exists attempt_token,
  drop column if exists order_state,
  drop column if exists cancelled_at;
