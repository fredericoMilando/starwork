-- Real "hiring likelihood" score for candidates, computed server-side
-- from actual data (never fabricated client-side): profile
-- completeness, real accepted/total application ratio, and real
-- average review rating. Recomputed automatically via triggers
-- whenever the underlying data changes. Displayed only for candidates
-- with an active candidate_pro subscription (see 0005).

alter table public.profiles add column if not exists hire_score smallint;

create or replace function public.compute_hire_score(p_candidate_id uuid)
returns smallint language plpgsql security definer set search_path = public as $$
declare
  v_headline text; v_bio text; v_skills text[];
  v_total_apps int; v_accepted_apps int;
  v_avg_rating numeric;
  v_completeness numeric; v_track_record numeric; v_rating_score numeric;
  v_score smallint;
begin
  select headline, bio, skills into v_headline, v_bio, v_skills from public.profiles where id = p_candidate_id;
  v_completeness := (case when coalesce(trim(v_headline),'')<>'' then 10 else 0 end)
    + (case when coalesce(trim(v_bio),'')<>'' then 10 else 0 end)
    + (case when coalesce(array_length(v_skills,1),0) > 0 then 10 else 0 end);

  select count(*), count(*) filter (where status='accepted') into v_total_apps, v_accepted_apps
    from public.applications where candidate_id = p_candidate_id;
  v_track_record := case when v_total_apps > 0 then (v_accepted_apps::numeric / v_total_apps) * 40 else 20 end;

  select avg(rating) into v_avg_rating from public.reviews where reviewee_id = p_candidate_id;
  v_rating_score := case when v_avg_rating is not null then (v_avg_rating / 5) * 30 else 15 end;

  v_score := round(v_completeness + v_track_record + v_rating_score);
  update public.profiles set hire_score = v_score where id = p_candidate_id;
  return v_score;
end;
$$;

create or replace function public.trg_recompute_hire_score_from_application()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform public.compute_hire_score(new.candidate_id);
  return new;
end;
$$;
drop trigger if exists on_application_change_hire_score on public.applications;
create trigger on_application_change_hire_score
  after insert or update of status on public.applications
  for each row execute procedure public.trg_recompute_hire_score_from_application();

create or replace function public.trg_recompute_hire_score_from_review()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform public.compute_hire_score(new.reviewee_id);
  return new;
end;
$$;
drop trigger if exists on_review_change_hire_score on public.reviews;
create trigger on_review_change_hire_score
  after insert on public.reviews
  for each row execute procedure public.trg_recompute_hire_score_from_review();

create or replace function public.trg_recompute_hire_score_from_profile()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.headline is distinct from old.headline or new.bio is distinct from old.bio or new.skills is distinct from old.skills then
    perform public.compute_hire_score(new.id);
  end if;
  return new;
end;
$$;
drop trigger if exists on_profile_change_hire_score on public.profiles;
create trigger on_profile_change_hire_score
  after update of headline, bio, skills on public.profiles
  for each row execute procedure public.trg_recompute_hire_score_from_profile();

-- Exposes real Pro flags (from 0005's subscriptions table) alongside
-- hire_score. This view's owner bypasses RLS on the underlying
-- tables (the same reason it could already show other users' names),
-- so it's the only place client code can tell whether ANOTHER user's
-- subscription is active — subscriptions itself only allows a client
-- to read their own row.
create or replace view public.public_profiles as
select p.id, p.full_name, p.avatar_url, p.role, p.hire_score,
  exists(select 1 from public.subscriptions s where s.profile_id=p.id and s.plan='candidate_pro' and s.status='active' and (s.current_period_end is null or s.current_period_end>now())) as is_candidate_pro,
  exists(select 1 from public.subscriptions s where s.profile_id=p.id and s.plan='company_pro' and s.status='active' and (s.current_period_end is null or s.current_period_end>now())) as is_company_pro
from public.profiles p;
