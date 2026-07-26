-- StarWork settings additions: persisted notification prefs + real
-- account-deletion requests. Applied directly via the Management API.

alter table public.profiles add column if not exists notif_prefs jsonb not null default
  '{"push":true,"jobs":true,"resp":true,"msgs":true,"cands":true,"email":true,"news":true,"sms":false,"smsUrgent":false}'::jsonb;

create table public.account_deletion_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  reason text,
  created_at timestamptz not null default now(),
  processed_at timestamptz
);
alter table public.account_deletion_requests enable row level security;
create policy "account_deletion_requests: user can view own"
  on public.account_deletion_requests for select
  using (user_id = auth.uid());
create policy "account_deletion_requests: user can request own"
  on public.account_deletion_requests for insert
  with check (user_id = auth.uid());
