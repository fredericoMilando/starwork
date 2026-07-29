-- Base StarWork schema (F1 — MVP): user profiles, companies, jobs and
-- applications. Reconstructed from the live project on 2026-07-29 (this
-- migration was applied out-of-band when the project was first set up and
-- never got committed) so the schema history in this repo is complete.
-- Everything added after this point (messages, notifications, reviews,
-- saved jobs, GPS/work tracking, Pro subscriptions, job analytics events,
-- profile verification fields, etc.) lives in the later numbered
-- migrations in this folder — this file intentionally does not duplicate
-- any of it.
create extension if not exists pgcrypto;

create type public.user_role as enum ('candidate', 'company', 'admin');
create type public.job_type as enum ('full_time', 'part_time', 'contract', 'freelance');
create type public.job_level as enum ('entry', 'mid', 'senior');
create type public.job_status as enum ('draft', 'published', 'closed');
create type public.application_status as enum ('applied', 'reviewing', 'interview', 'rejected', 'accepted');

-- profiles ------------------------------------------------------------
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  role user_role not null,
  full_name text not null,
  phone text,
  nif text,
  avatar_url text,
  headline text,
  bio text,
  skills text[] not null default '{}'::text[],
  verification_status text not null default 'unverified'
    check (verification_status in ('unverified', 'pending', 'verified', 'rejected')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.profiles enable row level security;

create policy "profiles are self-readable" on public.profiles
  for select using (auth.uid() = id);
create policy "profiles: user can insert own row" on public.profiles
  for insert with check (auth.uid() = id);
create policy "profiles: user can update own row" on public.profiles
  for update using (auth.uid() = id) with check (auth.uid() = id);

grant select, insert, update, delete on public.profiles to anon, authenticated;

-- companies -------------------------------------------------------------
create table public.companies (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id) on delete cascade,
  name text not null,
  website text,
  about text,
  logo_url text,
  location text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.companies enable row level security;

create policy "companies are publicly readable" on public.companies
  for select using (true);
create policy "companies: owner can insert" on public.companies
  for insert with check (
    owner_id = auth.uid()
    and exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'company')
  );
create policy "companies: owner can update" on public.companies
  for update using (owner_id = auth.uid()) with check (owner_id = auth.uid());

grant select, insert, update, delete on public.companies to anon, authenticated;

-- jobs --------------------------------------------------------------------
create table public.jobs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  title text not null,
  description text not null,
  location text not null,
  job_type job_type not null,
  level job_level not null,
  salary_min integer,
  salary_max integer,
  currency text not null default 'AKZ',
  skills text[] not null default '{}'::text[],
  status job_status not null default 'published',
  deadline date,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index jobs_company_id_idx on public.jobs (company_id);
create index jobs_status_idx on public.jobs (status);

alter table public.jobs enable row level security;

create policy "published jobs are publicly readable" on public.jobs
  for select using (
    status = 'published'
    or company_id in (select id from public.companies where owner_id = auth.uid())
  );
create policy "jobs: company can insert own jobs" on public.jobs
  for insert with check (company_id in (select id from public.companies where owner_id = auth.uid()));
create policy "jobs: company can update own jobs" on public.jobs
  for update
  using (company_id in (select id from public.companies where owner_id = auth.uid()))
  with check (company_id in (select id from public.companies where owner_id = auth.uid()));
create policy "jobs: company can delete own jobs" on public.jobs
  for delete using (company_id in (select id from public.companies where owner_id = auth.uid()));

grant select, insert, update, delete on public.jobs to anon, authenticated;

-- applications --------------------------------------------------------------
create table public.applications (
  id uuid primary key default gen_random_uuid(),
  job_id uuid not null references public.jobs(id) on delete cascade,
  candidate_id uuid not null references public.profiles(id) on delete cascade,
  status application_status not null default 'applied',
  cover_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (job_id, candidate_id)
);

create index applications_job_id_idx on public.applications (job_id);
create index applications_candidate_id_idx on public.applications (candidate_id);

alter table public.applications enable row level security;

create policy "applications: candidate can apply" on public.applications
  for insert with check (
    candidate_id = auth.uid()
    and exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'candidate')
    and exists (select 1 from public.jobs j where j.id = applications.job_id and j.status = 'published')
  );
create policy "applications: candidate can view own" on public.applications
  for select using (candidate_id = auth.uid());
create policy "applications: candidate can withdraw" on public.applications
  for delete using (candidate_id = auth.uid());
create policy "applications: company can view applications to its jobs" on public.applications
  for select using (
    job_id in (select j.id from public.jobs j join public.companies c on c.id = j.company_id where c.owner_id = auth.uid())
  );
create policy "applications: company can update status on its jobs" on public.applications
  for update
  using (job_id in (select j.id from public.jobs j join public.companies c on c.id = j.company_id where c.owner_id = auth.uid()))
  with check (job_id in (select j.id from public.jobs j join public.companies c on c.id = j.company_id where c.owner_id = auth.uid()));

grant select, insert, update, delete on public.applications to anon, authenticated;
