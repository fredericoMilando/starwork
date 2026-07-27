-- StarWork GPS work-tracking: job coordinates (for geocoded jobs) +
-- a candidate-only work_status state machine, updated exclusively
-- through a security-definer RPC so candidates never get a raw
-- UPDATE grant on applications.

alter table public.jobs add column if not exists lat double precision;
alter table public.jobs add column if not exists lng double precision;

alter table public.applications add column if not exists work_status text not null default 'scheduled'
  check (work_status in ('scheduled','traveling','arrived'));
alter table public.applications add column if not exists work_status_at timestamptz not null default now();

create or replace function public.set_work_status(p_application_id uuid, p_status text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_status not in ('scheduled','traveling','arrived') then
    raise exception 'invalid status';
  end if;
  update public.applications
    set work_status = p_status, work_status_at = now()
    where id = p_application_id
      and candidate_id = auth.uid()
      and status = 'accepted';
  if not found then
    raise exception 'not authorized or application not accepted';
  end if;
end;
$$;
grant execute on function public.set_work_status(uuid, text) to authenticated;
