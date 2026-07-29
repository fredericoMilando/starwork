-- Real (simplified) profile verification: candidates can submit their NIF,
-- birth date and diploma for manual review. No automated liveness detection
-- or reference-check emails yet (that's a separate, bigger feature) — those
-- steps in the UI stay prototype-only until that's built for real.
-- profiles.nif and profiles.verification_status already exist (from the
-- original, uncommitted init migration); the rest is new.
alter table public.profiles
  add column if not exists birth_date date,
  add column if not exists diploma_type text,
  add column if not exists diploma_institution text,
  add column if not exists diploma_year int,
  add column if not exists diploma_path text;

-- Companies aren't verified through any real process yet either — this
-- column lets an admin mark one as verified manually via the Supabase
-- dashboard. Until that happens, the job-detail "verified" badge stays off
-- instead of showing on every company unconditionally.
alter table public.companies
  add column if not exists verification_status text not null default 'unverified';

-- Private bucket for verification documents (diploma uploads). Each user can
-- only write/read files under a path prefixed with their own user id, e.g.
-- '{auth.uid()}/diploma.pdf'.
insert into storage.buckets (id, name, public)
values ('verification-docs', 'verification-docs', false)
on conflict (id) do nothing;

drop policy if exists "verification docs: owner insert" on storage.objects;
create policy "verification docs: owner insert" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'verification-docs' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "verification docs: owner read" on storage.objects;
create policy "verification docs: owner read" on storage.objects
  for select to authenticated
  using (bucket_id = 'verification-docs' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "verification docs: owner update" on storage.objects;
create policy "verification docs: owner update" on storage.objects
  for update to authenticated
  using (bucket_id = 'verification-docs' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "verification docs: owner delete" on storage.objects;
create policy "verification docs: owner delete" on storage.objects
  for delete to authenticated
  using (bucket_id = 'verification-docs' and (storage.foldername(name))[1] = auth.uid()::text);
