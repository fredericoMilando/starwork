-- StarWork Pro plans: structure only, no payment processor wired yet.
-- Rows in this table will be written by whatever activates a real
-- subscription in the future (e.g. a Multicaixa Express payment
-- webhook) — there is deliberately no INSERT/UPDATE policy for
-- authenticated clients, so nobody can self-activate Pro from the
-- browser.

create table public.subscriptions (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.profiles(id) on delete cascade,
  plan text not null check (plan in ('company_pro','candidate_pro')),
  status text not null default 'active' check (status in ('active','canceled','expired')),
  price_akz integer not null,
  payment_ref text,
  started_at timestamptz not null default now(),
  current_period_end timestamptz,
  created_at timestamptz not null default now()
);
alter table public.subscriptions enable row level security;
create policy "subscriptions: owner can view own"
  on public.subscriptions for select
  using (profile_id = auth.uid());
