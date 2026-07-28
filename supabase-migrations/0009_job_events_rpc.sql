-- Anonymous browsers (candidates without an account) need to log job
-- impressions/clicks, but direct anon INSERT into job_events fails at the
-- Supabase API/gateway layer even though the RLS policy + grants are
-- correct and the same insert succeeds both via raw SQL (SET ROLE anon)
-- and via an authenticated API request. Root cause not identified at the
-- infra level; routing through a SECURITY DEFINER RPC sidesteps it: the
-- function runs with the owner's privileges, so it doesn't depend on
-- whatever is blocking direct anon table writes, and it re-implements the
-- same "published jobs only" check that the RLS policy was doing.
create or replace function public.log_job_events(p_job_ids uuid[], p_event_type text)
returns void
language plpgsql
security definer set search_path = public
as $$
begin
  if p_event_type not in ('impression', 'click') then
    raise exception 'invalid event_type: %', p_event_type;
  end if;

  insert into public.job_events (job_id, event_type, viewer_id)
  select j.id, p_event_type, auth.uid()
  from public.jobs j
  where j.id = any(p_job_ids) and j.status = 'published';
end;
$$;

grant execute on function public.log_job_events(uuid[], text) to anon, authenticated;
