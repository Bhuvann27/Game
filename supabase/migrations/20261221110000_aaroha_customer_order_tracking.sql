-- Customer-facing AAROHA order progress and private operator status controls.
alter table public.aaroha_orders
  add column if not exists production_status text not null default 'received',
  add column if not exists status_updated_at timestamptz not null default now();

alter table public.aaroha_orders
  drop constraint if exists aaroha_orders_production_status_check;
alter table public.aaroha_orders
  add constraint aaroha_orders_production_status_check
  check (production_status in ('received','processing','printed','ready','collected'));

create table if not exists public.aaroha_order_status_history (
  id uuid primary key default gen_random_uuid(),
  order_id text not null references public.aaroha_orders(order_id) on delete cascade,
  production_status text not null check (production_status in ('received','processing','printed','ready','collected')),
  created_at timestamptz not null default now()
);
create index if not exists aaroha_order_status_history_order_created_idx
  on public.aaroha_order_status_history(order_id, created_at asc);

alter table public.aaroha_order_status_history enable row level security;
revoke all on public.aaroha_order_status_history from anon, public;
grant select, insert on public.aaroha_order_status_history to authenticated;

drop policy if exists "AAROHA operator can read order status history" on public.aaroha_order_status_history;
create policy "AAROHA operator can read order status history"
  on public.aaroha_order_status_history for select to authenticated
  using ((select auth.jwt() ->> 'email') = 'bnonlyuser@gmail.com');

drop policy if exists "AAROHA operator can add order status history" on public.aaroha_order_status_history;
create policy "AAROHA operator can add order status history"
  on public.aaroha_order_status_history for insert to authenticated
  with check ((select auth.jwt() ->> 'email') = 'bnonlyuser@gmail.com');

insert into public.aaroha_order_status_history(order_id, production_status, created_at)
select o.order_id, 'received', o.created_at
from public.aaroha_orders o
where not exists (
  select 1 from public.aaroha_order_status_history h where h.order_id = o.order_id
);

update public.aaroha_orders
set status_updated_at=created_at
where production_status='received' and status_updated_at > created_at;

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

revoke all on function public.update_aaroha_order_management(text,text,text) from public, anon;
grant execute on function public.update_aaroha_order_management(text,text,text) to authenticated;
