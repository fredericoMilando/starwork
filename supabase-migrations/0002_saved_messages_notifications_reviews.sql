-- StarWork F2 schema additions: saved jobs, messaging, notifications, reviews.
-- Applied directly to the project via the Management API; kept here too so
-- the schema history lives in the repo, not just in the live database.

-- ---------------------------------------------------------------------------
-- saved_jobs
-- ---------------------------------------------------------------------------
create table public.saved_jobs (
  id uuid primary key default gen_random_uuid(),
  candidate_id uuid not null references public.profiles(id) on delete cascade,
  job_id uuid not null references public.jobs(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique (candidate_id, job_id)
);
alter table public.saved_jobs enable row level security;
create policy "saved_jobs: candidate manages own"
  on public.saved_jobs for all
  using (candidate_id = auth.uid())
  with check (candidate_id = auth.uid());

-- ---------------------------------------------------------------------------
-- conversations + messages
-- ---------------------------------------------------------------------------
create table public.conversations (
  id uuid primary key default gen_random_uuid(),
  candidate_id uuid not null references public.profiles(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  job_id uuid references public.jobs(id) on delete set null,
  created_at timestamptz not null default now(),
  last_message_at timestamptz not null default now(),
  unique (candidate_id, company_id, job_id)
);
alter table public.conversations enable row level security;

create policy "conversations: participants can view"
  on public.conversations for select
  using (
    candidate_id = auth.uid()
    or company_id in (select id from public.companies where owner_id = auth.uid())
  );
create policy "conversations: a participant can start one"
  on public.conversations for insert
  with check (
    candidate_id = auth.uid()
    or company_id in (select id from public.companies where owner_id = auth.uid())
  );
create policy "conversations: participants can update"
  on public.conversations for update
  using (
    candidate_id = auth.uid()
    or company_id in (select id from public.companies where owner_id = auth.uid())
  )
  with check (
    candidate_id = auth.uid()
    or company_id in (select id from public.companies where owner_id = auth.uid())
  );

create table public.messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  content text not null,
  created_at timestamptz not null default now(),
  read_at timestamptz
);
alter table public.messages enable row level security;

create policy "messages: participants can view"
  on public.messages for select
  using (exists (
    select 1 from public.conversations c
    where c.id = conversation_id
      and (c.candidate_id = auth.uid() or c.company_id in (select id from public.companies where owner_id = auth.uid()))
  ));
create policy "messages: participants can send"
  on public.messages for insert
  with check (
    sender_id = auth.uid()
    and exists (
      select 1 from public.conversations c
      where c.id = conversation_id
        and (c.candidate_id = auth.uid() or c.company_id in (select id from public.companies where owner_id = auth.uid()))
    )
  );
create policy "messages: recipient can mark read"
  on public.messages for update
  using (exists (
    select 1 from public.conversations c
    where c.id = conversation_id
      and (c.candidate_id = auth.uid() or c.company_id in (select id from public.companies where owner_id = auth.uid()))
  ))
  with check (sender_id <> auth.uid());

create function public.bump_conversation_last_message()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  update public.conversations set last_message_at = new.created_at where id = new.conversation_id;
  return new;
end;
$$;
create trigger on_message_bump_conversation
  after insert on public.messages
  for each row execute procedure public.bump_conversation_last_message();

-- ---------------------------------------------------------------------------
-- notifications (written only by triggers below, never directly by clients)
-- ---------------------------------------------------------------------------
create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  type text not null,
  title text not null,
  body text,
  data jsonb,
  read_at timestamptz,
  created_at timestamptz not null default now()
);
alter table public.notifications enable row level security;
create policy "notifications: owner can view"
  on public.notifications for select
  using (user_id = auth.uid());
create policy "notifications: owner can mark read"
  on public.notifications for update
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

create function public.notify_new_application()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_company_owner uuid; v_job_title text; v_candidate_name text;
begin
  select c.owner_id, j.title into v_company_owner, v_job_title
    from public.jobs j join public.companies c on c.id = j.company_id where j.id = new.job_id;
  select full_name into v_candidate_name from public.profiles where id = new.candidate_id;
  if v_company_owner is not null then
    insert into public.notifications (user_id, type, title, body, data)
    values (v_company_owner, 'new_application', 'Nova candidatura', coalesce(v_candidate_name,'Um candidato') || ' candidatou-se a ' || coalesce(v_job_title,'uma vaga'),
      jsonb_build_object('job_id', new.job_id, 'application_id', new.id));
  end if;
  return new;
end;
$$;
create trigger on_application_created_notify
  after insert on public.applications
  for each row execute procedure public.notify_new_application();

create function public.notify_application_status_change()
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
create trigger on_application_status_notify
  after update on public.applications
  for each row execute procedure public.notify_application_status_change();

create function public.notify_new_message()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_candidate uuid; v_company_owner uuid; v_recipient uuid; v_sender_name text;
begin
  select cv.candidate_id, c.owner_id into v_candidate, v_company_owner
    from public.conversations cv join public.companies c on c.id = cv.company_id where cv.id = new.conversation_id;
  v_recipient := case when new.sender_id = v_candidate then v_company_owner else v_candidate end;
  select full_name into v_sender_name from public.profiles where id = new.sender_id;
  if v_recipient is not null then
    insert into public.notifications (user_id, type, title, body, data)
    values (v_recipient, 'new_message', 'Nova mensagem', coalesce(v_sender_name,'Alguém') || ' enviou-te uma mensagem',
      jsonb_build_object('conversation_id', new.conversation_id));
  end if;
  return new;
end;
$$;
create trigger on_message_created_notify
  after insert on public.messages
  for each row execute procedure public.notify_new_message();

-- ---------------------------------------------------------------------------
-- reviews (left after a completed/accepted application)
-- ---------------------------------------------------------------------------
create table public.reviews (
  id uuid primary key default gen_random_uuid(),
  application_id uuid not null references public.applications(id) on delete cascade,
  reviewer_id uuid not null references public.profiles(id) on delete cascade,
  reviewee_id uuid not null references public.profiles(id) on delete cascade,
  rating int not null check (rating between 1 and 5),
  comment text,
  created_at timestamptz not null default now(),
  unique (application_id, reviewer_id)
);
alter table public.reviews enable row level security;
create policy "reviews: publicly readable"
  on public.reviews for select
  using (true);
create policy "reviews: reviewer can leave one on their own accepted application"
  on public.reviews for insert
  with check (
    reviewer_id = auth.uid()
    and exists (
      select 1 from public.applications a
      join public.jobs j on j.id = a.job_id
      join public.companies c on c.id = j.company_id
      where a.id = application_id
        and a.status = 'accepted'
        and (a.candidate_id = auth.uid() or c.owner_id = auth.uid())
        and reviewee_id in (a.candidate_id, c.owner_id)
        and reviewee_id <> auth.uid()
    )
  );
