-- Run in the SQL Editor of the Supabase project for this app.
begin;

create schema if not exists yapac_private;
revoke all on schema yapac_private from public, anon, authenticated;
grant usage on schema yapac_private to service_role;

create table if not exists public.yapac_officers (
  user_id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null check (char_length(btrim(display_name)) between 1 and 100)
);

create table if not exists public.yapac_announcements (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(btrim(title)) between 1 and 120),
  kind text not null,
  body text not null check (char_length(btrim(body)) between 1 and 4000),
  notice_no text check (char_length(notice_no) <= 40),
  meeting_at timestamptz,
  venue text check (char_length(venue) <= 160),
  is_published boolean not null default false,
  published_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint yapac_meeting_details check (
    kind <> 'meeting' or not is_published or (meeting_at is not null and length(btrim(coalesce(venue, ''))) > 0)
  )
);

alter table public.yapac_announcements add column if not exists attachment_path text;
alter table public.yapac_announcements add column if not exists audience text not null default 'all';
alter table public.yapac_announcements drop constraint if exists yapac_announcements_kind_check;
alter table public.yapac_announcements add constraint yapac_announcements_kind_check
  check (kind in ('update', 'meeting', 'recruitment', 'minutes'));
alter table public.yapac_announcements drop constraint if exists yapac_notice_attachment;
alter table public.yapac_announcements add constraint yapac_notice_attachment check (
  attachment_path is null or (
    (kind = 'meeting' and attachment_path ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}[.]pdf$')
    or (kind = 'minutes' and attachment_path ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}[.](pdf|docx)$')
  )
);
alter table public.yapac_announcements drop constraint if exists yapac_notice_audience;
alter table public.yapac_announcements add constraint yapac_notice_audience
  check (audience = 'all' or (kind = 'meeting' and audience = 'selected'));
create unique index if not exists yapac_notice_attachment_path on public.yapac_announcements (attachment_path)
  where attachment_path is not null;

create table if not exists public.yapac_notice_recipients (
  notice_id uuid not null references public.yapac_announcements(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  primary key (notice_id, user_id)
);
create index if not exists yapac_recipient_notices on public.yapac_notice_recipients (user_id, notice_id);

create table if not exists public.yapac_events (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(btrim(title)) between 1 and 120),
  category text not null check (category in ('dance', 'music', 'theater', 'culture')),
  description text not null check (char_length(btrim(description)) between 1 and 4000),
  venue text not null check (char_length(btrim(venue)) between 1 and 160),
  starts_at timestamptz not null,
  ends_at timestamptz check (ends_at > starts_at),
  is_published boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.yapac_applications (
  user_id uuid primary key default auth.uid() references auth.users(id) on delete cascade,
  email text not null default (auth.jwt() ->> 'email'),
  full_name text not null check (char_length(btrim(full_name)) between 1 and 100),
  program text not null default '',
  discipline text check (discipline in ('dance', 'music', 'theater', 'culture')),
  message text not null default '' check (char_length(message) <= 500),
  status text not null default 'pending',
  created_at timestamptz not null default now()
);

alter table public.yapac_applications alter column program set default '';
alter table public.yapac_applications alter column discipline drop not null;
alter table public.yapac_applications drop constraint if exists yapac_applications_program_check;
alter table public.yapac_applications add constraint yapac_applications_program_check check (char_length(program) <= 100);
alter table public.yapac_applications add column if not exists member_code text check (char_length(btrim(member_code)) between 1 and 40);
alter table public.yapac_applications add column if not exists committee text not null default '' check (char_length(committee) <= 80);
alter table public.yapac_applications add column if not exists requested_role text not null default 'member'
  check (requested_role in ('member', 'org_officer'));
alter table public.yapac_applications add column if not exists requested_position text check (char_length(requested_position) <= 80);
alter table public.yapac_applications add column if not exists member_role text not null default 'member'
  check (member_role in ('member', 'performer', 'org_officer'));
alter table public.yapac_applications add column if not exists member_position text check (char_length(member_position) <= 80);
alter table public.yapac_applications drop constraint if exists yapac_application_positions;
alter table public.yapac_applications add constraint yapac_application_positions check (
  (requested_role = 'org_officer') = (requested_position is not null)
  and (member_role = 'org_officer') = (member_position is not null)
);
alter table public.yapac_applications drop constraint if exists yapac_applications_status_check;
alter table public.yapac_applications add constraint yapac_applications_status_check
  check (status in ('pending', 'approved', 'declined', 'suspended'));

create table if not exists public.yapac_attendance_sessions (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(btrim(title)) between 1 and 120),
  attendance_date date not null,
  created_at timestamptz not null default now(),
  unique (attendance_date, title)
);

create table if not exists public.yapac_attendance_records (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references public.yapac_attendance_sessions(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  status text not null check (status in ('present', 'late', 'absent', 'excused')),
  remarks text not null default '' check (char_length(remarks) <= 200),
  recorded_at timestamptz not null default now(),
  unique (session_id, user_id)
);
create index if not exists yapac_attendance_owner on public.yapac_attendance_records (user_id, recorded_at desc);

create table if not exists yapac_private.attendance_uploads (
  id uuid primary key,
  officer_id uuid not null references auth.users(id) on delete cascade,
  session_id uuid not null references public.yapac_attendance_sessions(id) on delete cascade,
  record_count int not null,
  input_hash text not null,
  created_at timestamptz not null default now()
);

create table if not exists public.yapac_chat_messages (
  id bigint generated always as identity primary key,
  room text not null check (room in ('general', 'rehearsals')),
  sender_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  sender_name text not null check (char_length(btrim(sender_name)) between 1 and 100),
  body text not null check (char_length(btrim(body)) between 1 and 1200),
  created_at timestamptz not null default now()
);

create index if not exists yapac_chat_room_recent on public.yapac_chat_messages (room, id desc);
create index if not exists yapac_events_published_start on public.yapac_events (starts_at, id) where is_published;
create index if not exists yapac_notices_published_date on public.yapac_announcements (published_at desc, id) where is_published;

create table if not exists public.yapac_push_subscriptions (
  endpoint text primary key check (char_length(endpoint) between 16 and 2048),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  p256dh text not null check (p256dh ~ '^[A-Za-z0-9_-]{87}$'),
  auth_secret text not null check (auth_secret ~ '^[A-Za-z0-9_-]{22}$'),
  created_at timestamptz not null default now()
);
create index if not exists yapac_push_owner on public.yapac_push_subscriptions (user_id);

create table if not exists yapac_private.push_deliveries (
  id bigint generated always as identity primary key,
  announcement_id uuid references public.yapac_announcements(id) on delete cascade,
  endpoint text not null references public.yapac_push_subscriptions(endpoint) on delete cascade,
  attempts smallint not null default 0,
  available_at timestamptz not null default now(),
  lease_id uuid,
  created_at timestamptz not null default now()
);
alter table yapac_private.push_deliveries alter column announcement_id drop not null;
alter table yapac_private.push_deliveries drop constraint if exists push_deliveries_announcement_id_endpoint_key;
alter table yapac_private.push_deliveries add column if not exists attendance_id uuid
  references public.yapac_attendance_records(id) on delete cascade;
alter table yapac_private.push_deliveries add column if not exists dispatch_id uuid not null default gen_random_uuid();
alter table yapac_private.push_deliveries drop constraint if exists yapac_push_single_target;
alter table yapac_private.push_deliveries add constraint yapac_push_single_target
  check (num_nonnulls(announcement_id, attendance_id) = 1);
create unique index if not exists yapac_push_dispatch_endpoint
  on yapac_private.push_deliveries (dispatch_id, endpoint);
create index if not exists yapac_push_delivery_announcement on yapac_private.push_deliveries (announcement_id);
create index if not exists yapac_push_delivery_attendance on yapac_private.push_deliveries (attendance_id);
create index if not exists yapac_push_due on yapac_private.push_deliveries (available_at, id);
create index if not exists yapac_push_delivery_endpoint on yapac_private.push_deliveries (endpoint);

alter table public.yapac_officers enable row level security;
alter table public.yapac_announcements enable row level security;
alter table public.yapac_notice_recipients enable row level security;
alter table public.yapac_events enable row level security;
alter table public.yapac_applications enable row level security;
alter table public.yapac_chat_messages enable row level security;
alter table public.yapac_attendance_sessions enable row level security;
alter table public.yapac_attendance_records enable row level security;
alter table public.yapac_push_subscriptions enable row level security;

revoke all on public.yapac_officers, public.yapac_announcements, public.yapac_events,
  public.yapac_applications, public.yapac_chat_messages, public.yapac_push_subscriptions,
  public.yapac_attendance_sessions, public.yapac_attendance_records, public.yapac_notice_recipients
  from public, anon, authenticated;

grant select on public.yapac_announcements, public.yapac_events,
  public.yapac_attendance_sessions, public.yapac_attendance_records, public.yapac_notice_recipients to authenticated;
grant select on public.yapac_officers, public.yapac_applications, public.yapac_chat_messages,
  public.yapac_push_subscriptions to authenticated;
revoke insert (title, kind, body, notice_no, meeting_at, venue, is_published, attachment_path),
  update (title, kind, body, notice_no, meeting_at, venue, is_published, attachment_path)
  on public.yapac_announcements from public, anon, authenticated;
grant insert (title, category, description, venue, starts_at, ends_at, is_published),
  update (title, category, description, venue, starts_at, ends_at, is_published)
  on public.yapac_events to authenticated;
grant insert (full_name, program, discipline, message, member_code, committee, requested_role, requested_position),
  update (status, member_role, member_position) on public.yapac_applications to authenticated;
grant insert (room, body) on public.yapac_chat_messages to authenticated;
grant insert (endpoint, p256dh, auth_secret), update (endpoint, p256dh, auth_secret), delete
  on public.yapac_push_subscriptions to authenticated;
grant select, delete on public.yapac_push_subscriptions to service_role;
grant select on public.yapac_announcements, public.yapac_officers to service_role;
grant select, update, delete on yapac_private.push_deliveries to service_role;

drop policy if exists yapac_officer_self on public.yapac_officers;
create policy yapac_officer_self on public.yapac_officers for select to authenticated
  using (user_id = (select auth.uid()));

drop policy if exists yapac_read_notice_recipients on public.yapac_notice_recipients;
create policy yapac_read_notice_recipients on public.yapac_notice_recipients for select to authenticated
  using (user_id = (select auth.uid()) or
    (select exists(select 1 from public.yapac_officers where user_id = auth.uid())));

drop policy if exists yapac_public_announcements on public.yapac_announcements;
drop policy if exists yapac_member_announcements on public.yapac_announcements;
create policy yapac_member_announcements on public.yapac_announcements for select to authenticated
  using (
    is_published
    and (select exists(select 1 from public.yapac_applications where user_id = auth.uid() and status = 'approved'))
    and (audience = 'all' or exists (
      select 1 from public.yapac_notice_recipients as recipient
      where recipient.notice_id = yapac_announcements.id and recipient.user_id = (select auth.uid())
    ))
  );
drop policy if exists yapac_officer_announcements on public.yapac_announcements;
create policy yapac_officer_announcements on public.yapac_announcements for all to authenticated
  using ((select exists(select 1 from public.yapac_officers where user_id = auth.uid())))
  with check ((select exists(select 1 from public.yapac_officers where user_id = auth.uid())));

drop policy if exists yapac_public_events on public.yapac_events;
drop policy if exists yapac_member_events on public.yapac_events;
create policy yapac_member_events on public.yapac_events for select to authenticated
  using (is_published and (select exists(
    select 1 from public.yapac_applications where user_id = auth.uid() and status = 'approved'
  )));
drop policy if exists yapac_officer_events on public.yapac_events;
create policy yapac_officer_events on public.yapac_events for all to authenticated
  using ((select exists(select 1 from public.yapac_officers where user_id = auth.uid())))
  with check ((select exists(select 1 from public.yapac_officers where user_id = auth.uid())));

drop policy if exists yapac_read_application on public.yapac_applications;
create policy yapac_read_application on public.yapac_applications for select to authenticated
  using (user_id = (select auth.uid()) or
    (select exists(select 1 from public.yapac_officers where user_id = auth.uid())));
drop policy if exists yapac_apply_as_self on public.yapac_applications;
create policy yapac_apply_as_self on public.yapac_applications for insert to authenticated
  with check (user_id = (select auth.uid()) and email = (select auth.jwt() ->> 'email') and status = 'pending');
drop policy if exists yapac_officer_review on public.yapac_applications;
create policy yapac_officer_review on public.yapac_applications for update to authenticated
  using ((select exists(select 1 from public.yapac_officers where user_id = auth.uid())))
  with check ((select exists(select 1 from public.yapac_officers where user_id = auth.uid())));

drop policy if exists yapac_read_attendance on public.yapac_attendance_records;
create policy yapac_read_attendance on public.yapac_attendance_records for select to authenticated
  using (
    (select exists(select 1 from public.yapac_officers where user_id = auth.uid())) or
    (user_id = (select auth.uid()) and
      (select exists(select 1 from public.yapac_applications where user_id = auth.uid() and status = 'approved')))
  );
drop policy if exists yapac_read_attendance_session on public.yapac_attendance_sessions;
create policy yapac_read_attendance_session on public.yapac_attendance_sessions for select to authenticated
  using (
    (select exists(select 1 from public.yapac_officers where user_id = auth.uid())) or
    exists (
      select 1 from public.yapac_attendance_records as record
      where record.session_id = yapac_attendance_sessions.id and record.user_id = (select auth.uid())
    )
  );

-- Meeting PDFs follow the access policy of their published announcement.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('yapac-meeting-notices', 'yapac-meeting-notices', false, 8388608,
  array['application/pdf', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists yapac_notice_files_read on storage.objects;
create policy yapac_notice_files_read on storage.objects for select to authenticated
  using (bucket_id = 'yapac-meeting-notices' and (
    (select exists(select 1 from public.yapac_officers where user_id = auth.uid())) or
    exists (select 1 from public.yapac_announcements as notice
      where notice.attachment_path = storage.objects.name and notice.is_published)
  ));
drop policy if exists yapac_notice_files_upload on storage.objects;
create policy yapac_notice_files_upload on storage.objects for insert to authenticated
  with check (
    bucket_id = 'yapac-meeting-notices'
    and name ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}[.](pdf|docx)$'
    and (select exists(select 1 from public.yapac_officers where user_id = auth.uid()))
  );
drop policy if exists yapac_notice_files_cleanup on storage.objects;
create policy yapac_notice_files_cleanup on storage.objects for delete to authenticated
  using (
    bucket_id = 'yapac-meeting-notices'
    and (select exists(select 1 from public.yapac_officers where user_id = auth.uid()))
    and not exists (
      select 1 from public.yapac_announcements as notice where notice.attachment_path = storage.objects.name
    )
  );

drop policy if exists yapac_chat_read on public.yapac_chat_messages;
create policy yapac_chat_read on public.yapac_chat_messages for select to authenticated
  using (
    (select exists(select 1 from public.yapac_officers where user_id = auth.uid())) or
    (select exists(select 1 from public.yapac_applications where user_id = auth.uid() and status = 'approved'))
  );
drop policy if exists yapac_chat_send on public.yapac_chat_messages;
create policy yapac_chat_send on public.yapac_chat_messages for insert to authenticated
  with check (
    sender_id = (select auth.uid()) and (
      (select exists(select 1 from public.yapac_officers where user_id = auth.uid())) or
      (select exists(select 1 from public.yapac_applications where user_id = auth.uid() and status = 'approved'))
    )
  );

drop policy if exists yapac_own_subscription on public.yapac_push_subscriptions;
drop policy if exists yapac_read_subscription on public.yapac_push_subscriptions;
create policy yapac_read_subscription on public.yapac_push_subscriptions for select to authenticated
  using (user_id = (select auth.uid()));
drop policy if exists yapac_remove_subscription on public.yapac_push_subscriptions;
create policy yapac_remove_subscription on public.yapac_push_subscriptions for delete to authenticated
  using (user_id = (select auth.uid()));
drop policy if exists yapac_add_subscription on public.yapac_push_subscriptions;
create policy yapac_add_subscription on public.yapac_push_subscriptions for insert to authenticated
  with check (user_id = (select auth.uid()) and (
    (select exists(select 1 from public.yapac_officers where user_id = auth.uid())) or
    (select exists(select 1 from public.yapac_applications where user_id = auth.uid() and status = 'approved'))
  ));
drop policy if exists yapac_update_subscription on public.yapac_push_subscriptions;
create policy yapac_update_subscription on public.yapac_push_subscriptions for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()) and (
    (select exists(select 1 from public.yapac_officers where user_id = auth.uid())) or
    (select exists(select 1 from public.yapac_applications where user_id = auth.uid() and status = 'approved'))
  ));

-- Only Auth's user creation event consumes these user-supplied profile fields.
-- All requests start pending regardless of submitted metadata.
create or replace function yapac_private.record_account_request()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  profile jsonb := new.raw_user_meta_data;
  full_name text := btrim(profile ->> 'full_name');
  program text := coalesce(btrim(profile ->> 'program'), '');
  discipline text := nullif(profile ->> 'discipline', '');
  member_code text := nullif(btrim(profile ->> 'member_code'), '');
  committee text := coalesce(btrim(profile ->> 'committee'), '');
  requested_role text := coalesce(profile ->> 'requested_role', 'member');
  requested_position text := case when requested_role = 'org_officer'
    then nullif(btrim(profile ->> 'requested_position'), '') end;
begin
  if new.email is not null and profile ->> 'yapac_signup' = 'true'
    and char_length(full_name) between 1 and 100 and char_length(program) <= 100
    and char_length(committee) <= 80 and requested_role in ('member', 'org_officer')
    and (requested_role = 'member' or char_length(requested_position) between 1 and 80)
    and (discipline is null or discipline in ('dance', 'music', 'theater', 'culture'))
    and (member_code is null or char_length(member_code) between 1 and 40)
    and (member_code is not null or (program <> '' and discipline is not null)) then
    insert into public.yapac_applications (
      user_id, email, full_name, program, discipline, member_code, committee, requested_role, requested_position
    ) values (new.id, new.email, full_name, program, discipline, member_code, committee, requested_role, requested_position);
  end if;
  return new;
end;
$$;
revoke all on function yapac_private.record_account_request() from public, anon, authenticated;
drop trigger if exists yapac_auth_signup on auth.users;
create trigger yapac_auth_signup after insert on auth.users
  for each row execute function yapac_private.record_account_request();

create or replace function yapac_private.remove_inactive_push()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  affected_user uuid := old.user_id;
begin
  if not exists (select 1 from public.yapac_officers where user_id = affected_user)
    and not exists (
      select 1 from public.yapac_applications where user_id = affected_user and status = 'approved'
    ) then
    delete from public.yapac_push_subscriptions where user_id = affected_user;
  end if;
  return null;
end;
$$;
revoke all on function yapac_private.remove_inactive_push() from public, anon, authenticated;
drop trigger if exists yapac_application_push_access on public.yapac_applications;
create trigger yapac_application_push_access after update of status or delete on public.yapac_applications
  for each row execute function yapac_private.remove_inactive_push();
drop trigger if exists yapac_officer_push_access on public.yapac_officers;
create trigger yapac_officer_push_access after delete on public.yapac_officers
  for each row execute function yapac_private.remove_inactive_push();

create or replace function yapac_private.set_chat_sender()
returns trigger language plpgsql set search_path = '' as $$
begin
  new.sender_id := auth.uid();
  select coalesce(
    (select display_name from public.yapac_officers where user_id = new.sender_id),
    (select full_name from public.yapac_applications where user_id = new.sender_id and status = 'approved')
  ) into new.sender_name;
  new.body := btrim(new.body);
  if new.sender_name is null then
    raise exception 'An approved membership or officer account is required.' using errcode = '42501';
  end if;
  return new;
end;
$$;
revoke all on function yapac_private.set_chat_sender() from public, anon, authenticated;
drop trigger if exists yapac_chat_identity on public.yapac_chat_messages;
create trigger yapac_chat_identity before insert on public.yapac_chat_messages
  for each row execute function yapac_private.set_chat_sender();

create or replace function yapac_private.stamp_event()
returns trigger language plpgsql set search_path = '' as $$
begin
  new.updated_at := clock_timestamp();
  return new;
end;
$$;

create or replace function yapac_private.stamp_announcement()
returns trigger language plpgsql set search_path = '' as $$
begin
  new.updated_at := clock_timestamp();
  if new.is_published and new.published_at is null then
    new.published_at := now();
  end if;
  return new;
end;
$$;

revoke all on function yapac_private.stamp_event() from public, anon, authenticated;
revoke all on function yapac_private.stamp_announcement() from public, anon, authenticated;
drop trigger if exists yapac_event_stamp on public.yapac_events;
create trigger yapac_event_stamp before insert or update on public.yapac_events
  for each row execute function yapac_private.stamp_event();
drop trigger if exists yapac_announcement_stamp on public.yapac_announcements;
create trigger yapac_announcement_stamp before insert or update on public.yapac_announcements
  for each row execute function yapac_private.stamp_announcement();

create or replace function yapac_private.enqueue_announcement()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  publish_id uuid := gen_random_uuid();
begin
  if not new.is_published then
    if tg_op = 'UPDATE' and old.is_published then
      delete from yapac_private.push_deliveries where announcement_id = new.id;
    end if;
    return new;
  end if;
  if tg_op = 'UPDATE' and old.published_at is not null then
    if new.kind not in ('meeting', 'minutes') or (old.is_published and (
      new.attachment_path is null or new.attachment_path is not distinct from old.attachment_path
    )) then
      return new;
    end if;
  end if;
  insert into yapac_private.push_deliveries (announcement_id, endpoint, dispatch_id)
  select new.id, subscription.endpoint, publish_id from public.yapac_push_subscriptions as subscription
  where new.audience = 'all' or exists (
    select 1 from public.yapac_notice_recipients as recipient
    where recipient.notice_id = new.id and recipient.user_id = subscription.user_id
  );
  return new;
end;
$$;
revoke all on function yapac_private.enqueue_announcement() from public, anon, authenticated;
drop trigger if exists yapac_announcement_push on public.yapac_announcements;
create trigger yapac_announcement_push after insert or update of is_published, attachment_path on public.yapac_announcements
  for each row execute function yapac_private.enqueue_announcement();

-- Shared by the officer-only notice picker and attendance directory.
create or replace function public.yapac_active_people()
returns table (user_id uuid, full_name text, email text, program text, member_role text)
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.yapac_officers where yapac_officers.user_id = auth.uid()) then
    raise exception 'Officer access is required.' using errcode = '42501';
  end if;
  return query
  select account.id, coalesce(officer.display_name, application.full_name), account.email::text,
    coalesce(nullif(application.committee, ''), nullif(application.program, '')),
    case when officer.user_id is not null then 'Admin'
      when application.member_role = 'org_officer' then application.member_position
      when application.member_role = 'performer' then 'Performer' else 'Member' end
  from auth.users as account
  left join public.yapac_officers as officer on officer.user_id = account.id
  left join public.yapac_applications as application on application.user_id = account.id
  where account.email_confirmed_at is not null and account.email is not null
    and (officer.user_id is not null or application.status = 'approved')
  order by coalesce(officer.display_name, application.full_name), account.id;
end;
$$;
revoke all on function public.yapac_active_people() from public, anon, authenticated;
grant execute on function public.yapac_active_people() to authenticated;

-- Update the notice, recipient list, and queued notifications in one transaction.
create or replace function public.yapac_save_notice(
  target_id uuid, expected_update timestamptz, notice jsonb, people uuid[]
)
returns public.yapac_announcements language plpgsql security definer set search_path = '' as $$
declare
  old_notice public.yapac_announcements%rowtype;
  saved public.yapac_announcements%rowtype;
  audience_choice text := coalesce(notice ->> 'audience', 'all');
  selected_ids uuid[] := coalesce(people, '{}'::uuid[]);
  previous_ids uuid[];
  was_published boolean;
  next_attachment text := nullif(notice ->> 'attachment_path', '');
  extra_dispatch uuid := gen_random_uuid();
begin
  if not exists (select 1 from public.yapac_officers where user_id = auth.uid()) then
    raise exception 'Only YAPAC officers can save announcements.' using errcode = '42501';
  end if;
  if audience_choice not in ('all', 'selected')
    or (audience_choice = 'selected' and notice ->> 'kind' is distinct from 'meeting') then
    raise exception 'Choose a valid audience for the notice.' using errcode = '22023';
  end if;
  if audience_choice = 'selected' then
    if cardinality(selected_ids) = 0 or not (
      selected_ids <@ (select coalesce(array_agg(person.user_id), '{}'::uuid[]) from public.yapac_active_people() as person)
    ) then
      raise exception 'Select at least one confirmed, approved recipient.' using errcode = '22023';
    end if;
  else
    selected_ids := '{}'::uuid[];
  end if;
  if next_attachment is not null and not exists (
    select 1 from storage.objects where bucket_id = 'yapac-meeting-notices' and name = next_attachment
  ) then
    raise exception 'Upload the PDF or DOCX attachment again.' using errcode = '22023';
  end if;

  if target_id is null then
    insert into public.yapac_announcements (title, kind, body)
    values (btrim(notice ->> 'title'), notice ->> 'kind', btrim(notice ->> 'body'))
    returning * into old_notice;
  else
    select * into old_notice from public.yapac_announcements where id = target_id for update;
    if not found or old_notice.updated_at is distinct from expected_update then
      raise exception 'This notice changed. Refresh the list and open it again.' using errcode = '40001';
    end if;
  end if;
  was_published := old_notice.is_published;
  select coalesce(array_agg(user_id), '{}'::uuid[]) into previous_ids
  from public.yapac_notice_recipients where notice_id = old_notice.id;

  delete from public.yapac_notice_recipients
  where notice_id = old_notice.id and not (user_id = any(selected_ids));
  insert into public.yapac_notice_recipients (notice_id, user_id)
  select old_notice.id, selected.user_id from unnest(selected_ids) as selected(user_id)
  on conflict do nothing;

  -- Remove pending pushes for people excluded by this edit.
  if audience_choice = 'selected' then
    delete from yapac_private.push_deliveries as job
    using public.yapac_push_subscriptions as subscription
    where job.announcement_id = old_notice.id and job.endpoint = subscription.endpoint
      and not (subscription.user_id = any(selected_ids));
  end if;
  update public.yapac_announcements
  set title = btrim(notice ->> 'title'), kind = notice ->> 'kind', body = btrim(notice ->> 'body'),
    notice_no = nullif(btrim(notice ->> 'notice_no'), ''), venue = nullif(btrim(notice ->> 'venue'), ''),
    meeting_at = nullif(notice ->> 'meeting_at', '')::timestamptz,
    is_published = coalesce((notice ->> 'is_published')::boolean, false),
    attachment_path = next_attachment, audience = audience_choice
  where id = old_notice.id returning * into saved;

  -- The publication trigger handles new publications and attachment replacements.
  -- For an audience-only edit, notify the people who were just added.
  if was_published and saved.is_published and old_notice.audience = 'selected'
    and not (saved.kind in ('meeting', 'minutes') and saved.attachment_path is not null
      and saved.attachment_path is distinct from old_notice.attachment_path) then
    insert into yapac_private.push_deliveries (announcement_id, endpoint, dispatch_id)
    select saved.id, subscription.endpoint, extra_dispatch from public.yapac_push_subscriptions as subscription
    where not (subscription.user_id = any(previous_ids))
      and (audience_choice = 'all' or subscription.user_id = any(selected_ids));
  end if;
  return saved;
end;
$$;
revoke all on function public.yapac_save_notice(uuid, timestamptz, jsonb, uuid[]) from public, anon, authenticated;
grant execute on function public.yapac_save_notice(uuid, timestamptz, jsonb, uuid[]) to authenticated;

-- Only the server-side CLI can assign the first admin role.
create or replace function public.yapac_bootstrap_first_admin(requested_email text, requested_name text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  account_id uuid;
  current_admin uuid;
begin
  if requested_name is null or char_length(btrim(requested_name)) not between 1 and 100 then
    raise exception 'Enter the first admin display name.' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('yapac-first-admin', 0));
  select id into account_id from auth.users
    where lower(email) = lower(btrim(requested_email)) and email_confirmed_at is not null
    order by id limit 1;
  select user_id into current_admin from public.yapac_officers order by user_id limit 1;
  if current_admin is not null and current_admin is distinct from account_id then
    raise exception 'This YAPAC project already has an admin.' using errcode = '23505';
  end if;
  if account_id is null then
    return null;
  end if;
  insert into public.yapac_officers (user_id, display_name)
  values (account_id, btrim(requested_name)) on conflict (user_id) do nothing;
  return account_id;
end;
$$;
revoke all on function public.yapac_bootstrap_first_admin(text, text) from public, anon, authenticated;
grant execute on function public.yapac_bootstrap_first_admin(text, text) to service_role;

-- The whole attendance upload, including its push deliveries, commits together.
create or replace function public.yapac_upload_attendance(
  request_id uuid, session_title text, session_date date, entries jsonb
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  officer uuid := auth.uid();
  clean_title text := btrim(session_title);
  prior yapac_private.attendance_uploads%rowtype;
  input_hash text;
  matched_entries jsonb;
  unknown_address text;
  chosen_session uuid;
  entry_count int;
begin
  if officer is null or not exists (select 1 from public.yapac_officers where user_id = officer) then
    raise exception 'Only YAPAC officers can upload attendance.' using errcode = '42501';
  end if;
  if request_id is null or session_date is null or not isfinite(session_date)
    or clean_title is null or char_length(clean_title) not between 1 and 120
    or jsonb_typeof(entries) is distinct from 'array' then
    raise exception 'Enter a meeting title, date, and attendance CSV.' using errcode = '22023';
  end if;
  entry_count := jsonb_array_length(entries);
  if entry_count not between 1 and 250 or octet_length(entries::text) > 180000 then
    raise exception 'Upload between 1 and 250 attendance rows.' using errcode = '22023';
  end if;
  if exists (select 1 from jsonb_array_elements(entries) as entry where jsonb_typeof(entry) <> 'object') then
    raise exception 'Use one email and status per attendance row.' using errcode = '22023';
  end if;
  if exists (
    select 1 from jsonb_to_recordset(entries) as row(email text, status text, remarks text)
    where row.email is null or char_length(btrim(row.email)) not between 3 and 254
      or row.status is null or lower(btrim(row.status)) not in ('present', 'late', 'absent', 'excused')
      or char_length(coalesce(row.remarks, '')) > 200
  ) then
    raise exception 'Check the email, status, and remarks in each attendance row.' using errcode = '22023';
  end if;
  if (
    select count(distinct lower(btrim(row.email))) from jsonb_to_recordset(entries) as row(email text)
  ) <> entry_count then
    raise exception 'Use each email only once per attendance upload.' using errcode = '22023';
  end if;

  input_hash := md5(jsonb_build_array(clean_title, session_date, entries)::text);
  perform pg_advisory_xact_lock(hashtextextended(request_id::text, 0));
  select * into prior from yapac_private.attendance_uploads where id = request_id;
  if found then
    if prior.officer_id <> officer or prior.input_hash <> input_hash then
      raise exception 'Start a new upload when the attendance file or meeting changes.' using errcode = '22023';
    end if;
    return jsonb_build_object('session_id', prior.session_id, 'record_count', prior.record_count);
  end if;

  with matched as (
    select lower(btrim(row.email)) as email, lower(btrim(row.status)) as status,
      btrim(coalesce(row.remarks, '')) as remarks, (
        select account.id from auth.users as account
        where lower(account.email) = lower(btrim(row.email)) and account.email_confirmed_at is not null
          and (
            exists (select 1 from public.yapac_officers where user_id = account.id) or
            exists (select 1 from public.yapac_applications where user_id = account.id and status = 'approved')
          )
        order by account.id limit 1
      ) as user_id
    from jsonb_to_recordset(entries) as row(email text, status text, remarks text)
  )
  select jsonb_agg(to_jsonb(matched)), min(email) filter (where user_id is null)
    into matched_entries, unknown_address from matched;
  if unknown_address is not null then
    raise exception 'No approved account found for %.', unknown_address using errcode = '22023';
  end if;

  insert into public.yapac_attendance_sessions (title, attendance_date)
  values (clean_title, session_date)
  on conflict (attendance_date, title) do update set title = excluded.title
  returning id into chosen_session;

  with recorded as (
    insert into public.yapac_attendance_records (session_id, user_id, status, remarks)
    select chosen_session, row.user_id, row.status, row.remarks
    from jsonb_to_recordset(matched_entries) as row(user_id uuid, status text, remarks text)
    on conflict (session_id, user_id) do update set status = excluded.status,
      remarks = excluded.remarks, recorded_at = now()
    returning id, user_id
  )
  insert into yapac_private.push_deliveries (attendance_id, endpoint, dispatch_id)
  select recorded.id, subscription.endpoint, request_id
  from recorded join public.yapac_push_subscriptions as subscription on subscription.user_id = recorded.user_id;

  insert into yapac_private.attendance_uploads (id, officer_id, session_id, record_count, input_hash)
  values (request_id, officer, chosen_session, entry_count, input_hash);
  return jsonb_build_object('session_id', chosen_session, 'record_count', entry_count);
end;
$$;
revoke all on function public.yapac_upload_attendance(uuid, text, date, jsonb) from public, anon, authenticated;
grant execute on function public.yapac_upload_attendance(uuid, text, date, jsonb) to authenticated;

-- Only the Edge Function service role can claim and finish deliveries.
drop function if exists public.yapac_claim_push_jobs();
create function public.yapac_claim_push_jobs()
returns table (
  delivery_id bigint, claim_id uuid, announcement_id uuid, title text,
  endpoint text, p256dh text, auth_secret text, dispatch_id uuid, notification_type text
)
language plpgsql set search_path = '' as $$
begin
  delete from yapac_private.push_deliveries as job
  where job.created_at <= now() - interval '1 day'
    or (job.attempts >= 5 and job.available_at <= now());

  return query
  with due as (
    select job.id
    from yapac_private.push_deliveries as job
    left join public.yapac_announcements as announcement on announcement.id = job.announcement_id
    where (announcement.is_published or job.attendance_id is not null)
      and job.available_at <= now() and job.attempts < 5
    order by job.available_at, job.id
    limit 40
    for update of job skip locked
  ), claimed as (
    update yapac_private.push_deliveries as job
    set attempts = job.attempts + 1,
      available_at = now() + interval '5 minutes',
      lease_id = gen_random_uuid()
    from due where job.id = due.id
    returning job.*
  )
  select job.id, job.lease_id, announcement.id,
    case when job.attendance_id is not null then 'Attendance posted' else announcement.title end,
    subscription.endpoint, subscription.p256dh, subscription.auth_secret, job.dispatch_id,
    case when job.attendance_id is not null then 'attendance' else 'announcement' end
  from claimed as job
  left join public.yapac_announcements as announcement on announcement.id = job.announcement_id
  join public.yapac_push_subscriptions as subscription on subscription.endpoint = job.endpoint;
end;
$$;

create or replace function public.yapac_finish_push_job(
  target_id bigint, target_claim uuid, outcome text
)
returns void language plpgsql set search_path = '' as $$
declare
  job yapac_private.push_deliveries%rowtype;
begin
  select * into job from yapac_private.push_deliveries
  where id = target_id and lease_id = target_claim;
  if not found then
    return;
  end if;
  if outcome = 'gone' then
    -- Deleting the expired subscription cascades to all its pending deliveries.
    delete from public.yapac_push_subscriptions
    where endpoint = job.endpoint and exists (
      select 1 from yapac_private.push_deliveries where id = target_id and lease_id = target_claim
    );
  elsif outcome = 'retry' and job.attempts < 5 then
    update yapac_private.push_deliveries
    set available_at = now() + job.attempts * interval '2 minutes', lease_id = null
    where id = target_id and lease_id = target_claim;
  else
    delete from yapac_private.push_deliveries where id = target_id and lease_id = target_claim;
  end if;
end;
$$;
revoke all on function public.yapac_claim_push_jobs() from public, anon, authenticated;
revoke all on function public.yapac_finish_push_job(bigint, uuid, text) from public, anon, authenticated;
grant execute on function public.yapac_claim_push_jobs() to service_role;
grant execute on function public.yapac_finish_push_job(bigint, uuid, text) to service_role;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public' and tablename = 'yapac_chat_messages'
  ) then
    alter publication supabase_realtime add table public.yapac_chat_messages;
  end if;
end;
$$;

commit;
