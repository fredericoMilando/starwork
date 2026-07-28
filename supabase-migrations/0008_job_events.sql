-- Job impression/click tracking, needed for real Analytics (Overview & Vagas
-- tabs) instead of the hardcoded prototype numbers. No new business concept,
-- just an event log: a row per time a job is shown in the list ('impression')
-- or its detail page is opened ('click').

create table public.job_events (
  id uuid primary key default gen_random_uuid(),
  job_id uuid not null references public.jobs(id) on delete cascade,
  event_type text not null check (event_type in ('impression', 'click')),
  viewer_id uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now()
);

create index job_events_job_id_idx on public.job_events(job_id);
create index job_events_created_at_idx on public.job_events(created_at);

alter table public.job_events enable row level security;

-- Job listings are public (see "published jobs are publicly readable" in
-- 0001_init.sql), so logging has to work for anon browsers too. Scoped to
-- published jobs only, and viewer_id (when present) must be the caller's own
-- id, so nobody can inflate another job's stats or spoof a viewer.
create policy "job_events: anyone can log events for published jobs"
  on public.job_events for insert
  with check (
    job_id in (select id from public.jobs where status = 'published')
    and (viewer_id is null or viewer_id = auth.uid())
  );

-- Only the owning company reads its own jobs' events.
create policy "job_events: company can view own jobs' events"
  on public.job_events for select
  using (
    job_id in (
      select j.id from public.jobs j
      join public.companies c on c.id = j.company_id
      where c.owner_id = auth.uid()
    )
  );
