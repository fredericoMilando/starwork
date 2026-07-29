-- Postgres does not auto-update a timestamp column on UPDATE without a
-- trigger. Analytics ("Tempo de resposta") and get_platform_benchmark()
-- (0010_platform_benchmark_rpc.sql) both compute elapsed time as
-- updated_at - created_at on public.applications, but no committed migration
-- ever attached a trigger to keep updated_at current. Without this, every
-- status change leaves updated_at frozen at insert time and those metrics
-- silently read as ~0 days instead of erroring.
create or replace function public.set_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists on_application_set_updated_at on public.applications;
create trigger on_application_set_updated_at
before update on public.applications
for each row execute function public.set_updated_at();
