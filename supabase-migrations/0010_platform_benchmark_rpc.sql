-- Real "you vs market" benchmark data for the company Analytics > Benchmark
-- tab. A company can only SELECT its own jobs/applications/job_events under
-- RLS, so there's no way to compute a cross-company average from the client.
-- This SECURITY DEFINER function computes platform-wide aggregates only
-- (no per-company breakdown is returned), which is safe to expose to any
-- authenticated company.
create or replace function public.get_platform_benchmark()
returns table(
  avg_ctr numeric,
  avg_application_rate numeric,
  avg_response_days numeric,
  avg_hire_days numeric,
  company_count bigint
)
language sql
security definer set search_path = public
stable
as $$
  with per_job as (
    select
      job_id,
      count(*) filter (where event_type = 'impression') as impr,
      count(*) filter (where event_type = 'click') as clk
    from public.job_events
    group by job_id
    having count(*) filter (where event_type = 'impression') > 0
  ),
  apps_per_job as (
    select job_id, count(*) as apps from public.applications group by job_id
  ),
  joined as (
    select p.job_id, p.impr, p.clk, coalesce(a.apps, 0) as apps
    from per_job p
    left join apps_per_job a on a.job_id = p.job_id
  ),
  resp as (
    select extract(epoch from (updated_at - created_at)) / 86400 as days
    from public.applications
    where status <> 'applied'
  ),
  hire as (
    select extract(epoch from (updated_at - created_at)) / 86400 as days
    from public.applications
    where status = 'accepted'
  )
  select
    (select avg(clk::numeric / nullif(impr, 0)) * 100 from joined) as avg_ctr,
    (select avg(apps::numeric / nullif(clk, 0)) * 100 from joined where clk > 0) as avg_application_rate,
    (select avg(days) from resp) as avg_response_days,
    (select avg(days) from hire) as avg_hire_days,
    (select count(distinct company_id) from public.jobs) as company_count;
$$;

grant execute on function public.get_platform_benchmark() to anon, authenticated;
