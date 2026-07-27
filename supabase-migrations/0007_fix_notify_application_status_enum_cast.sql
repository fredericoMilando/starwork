-- Fixes a real bug found while browser-testing the "Aceitar candidato"
-- flow: notify_application_status_change() (from 0002) used new.status
-- directly inside a CASE whose other branches return text literals.
-- Postgres unifies a CASE's branches to a single type, and since one
-- branch was the application_status enum, it tried to cast every text
-- literal ('está em análise', etc.) to that enum and failed with
-- "invalid input value for enum application_status" — which aborted
-- the whole UPDATE, so accepting/rejecting/interviewing a candidate
-- always failed with a 400. Casting new.status to text fixes it.

create or replace function public.notify_application_status_change()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_job_title text; v_label text;
begin
  if new.status = old.status then return new; end if;
  select title into v_job_title from public.jobs where id = new.job_id;
  v_label := case new.status::text
    when 'reviewing' then 'está em análise'
    when 'interview' then 'foi convidada para entrevista'
    when 'accepted' then 'foi aceite'
    when 'rejected' then 'não foi aceite desta vez'
    else new.status::text end;
  insert into public.notifications (user_id, type, title, body, data)
  values (new.candidate_id, 'application_status', 'Candidatura atualizada', 'A tua candidatura a ' || coalesce(v_job_title,'uma vaga') || ' ' || v_label,
    jsonb_build_object('job_id', new.job_id, 'application_id', new.id, 'status', new.status));
  return new;
end;
$$;
