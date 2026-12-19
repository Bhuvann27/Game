-- AAROHA-26 order backend. Existing Anise-Flow tables are untouched.
create sequence if not exists public.aaroha_order_seq
  as bigint start with 200 increment by 1 minvalue 1;

create or replace function public.get_next_order_id()
returns text language sql volatile set search_path = ''
as $$ select 'A26-' || nextval('public.aaroha_order_seq')::text; $$;

create table if not exists public.aaroha_orders (
  id uuid primary key default gen_random_uuid(),
  order_id text not null unique,
  student_name text not null check (char_length(trim(student_name)) between 1 and 100),
  student_phone text not null check (student_phone ~ '^[0-9]{10}$'),
  total_designs integer not null check (total_designs between 1 and 20),
  total_copies integer not null check (total_copies between 1 and 200),
  total_amount_inr numeric(10,2) not null check (total_amount_inr > 0),
  payment_status text not null default 'unpaid' check (payment_status in ('unpaid','paid')),
  print_status text not null default 'pending' check (print_status in ('pending','printed')),
  designs jsonb not null default '[]'::jsonb check (jsonb_typeof(designs) = 'array'),
  created_at timestamptz not null default now()
);

alter table public.aaroha_orders enable row level security;
grant usage on schema public to anon, authenticated;
grant usage, select on sequence public.aaroha_order_seq to anon, authenticated;
grant execute on function public.get_next_order_id() to anon, authenticated;
revoke all on table public.aaroha_orders from anon, public;
grant insert on public.aaroha_orders to anon;
grant select, update on public.aaroha_orders to authenticated;

drop policy if exists "AAROHA booth can create orders" on public.aaroha_orders;
create policy "AAROHA booth can create orders" on public.aaroha_orders
for insert to anon with check (
  payment_status = 'unpaid' and print_status = 'pending'
  and total_designs = jsonb_array_length(designs)
);

drop policy if exists "AAROHA operator can read orders" on public.aaroha_orders;
create policy "AAROHA operator can read orders" on public.aaroha_orders
for select to authenticated
using ((select auth.jwt() ->> 'email') = 'bnonlyuser@gmail.com');

drop policy if exists "AAROHA operator can update orders" on public.aaroha_orders;
create policy "AAROHA operator can update orders" on public.aaroha_orders
for update to authenticated
using ((select auth.jwt() ->> 'email') = 'bnonlyuser@gmail.com')
with check ((select auth.jwt() ->> 'email') = 'bnonlyuser@gmail.com');

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname='supabase_realtime' and schemaname='public' and tablename='aaroha_orders'
  ) then
    alter publication supabase_realtime add table public.aaroha_orders;
  end if;
end $$;
