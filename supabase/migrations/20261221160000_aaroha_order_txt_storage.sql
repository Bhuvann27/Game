-- AAROHA order TXT files are stored privately in Supabase Storage.
-- The booth can upload only A26-<number>.txt objects; only the authorised
-- operator can read them from the private bucket.
alter table public.aaroha_orders
  add column if not exists file_path text;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('aaroha-order-files', 'aaroha-order-files', false, 52428800, array['text/plain'])
on conflict (id) do update
set public = false,
    file_size_limit = 52428800,
    allowed_mime_types = array['text/plain'];

drop policy if exists "AAROHA booth can upload order TXT" on storage.objects;
create policy "AAROHA booth can upload order TXT"
on storage.objects for insert to anon
with check (
  bucket_id = 'aaroha-order-files'
  and name ~ '^A26-[0-9]+\.txt$'
);

drop policy if exists "AAROHA operator can read order TXT" on storage.objects;
create policy "AAROHA operator can read order TXT"
on storage.objects for select to authenticated
using (
  bucket_id = 'aaroha-order-files'
  and lower(coalesce((select auth.jwt() ->> 'email'), '')) = 'bhuvan.mtis@gmail.com'
);
