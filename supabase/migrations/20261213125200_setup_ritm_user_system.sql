-- RITM shared Android/Web user system.
-- Adds tables only; leaves app_releases and existing Auth/Storage data intact.

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text,
  display_name text,
  email text,
  avatar_path text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  last_sign_in_at timestamptz,
  last_active_at timestamptz,
  account_status text not null default 'active'
    check (account_status in ('active', 'suspended', 'disabled')),
  auth_method text not null default 'email'
);

create unique index if not exists profiles_username_lower_uidx
  on public.profiles (lower(username)) where username is not null;
create index if not exists profiles_email_lower_idx
  on public.profiles (lower(email)) where email is not null;

create table if not exists public.user_settings (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  settings jsonb not null default '{}'::jsonb check (jsonb_typeof(settings) = 'object'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.user_devices (
  user_id uuid not null references public.profiles(id) on delete cascade,
  device_id uuid not null,
  platform text not null check (platform in ('android', 'web', 'ios', 'unknown')),
  device_name text check (device_name is null or length(device_name) <= 120),
  first_seen_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, device_id)
);
create index if not exists user_devices_user_last_seen_idx
  on public.user_devices (user_id, last_seen_at desc);

create table if not exists public.user_sessions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  auth_session_id uuid not null,
  device_id uuid,
  platform text not null check (platform in ('android', 'web', 'ios', 'unknown')),
  started_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  ended_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, auth_session_id),
  foreign key (user_id, device_id)
    references public.user_devices(user_id, device_id) on delete cascade,
  check (ended_at is null or ended_at >= started_at)
);
create index if not exists user_sessions_user_started_idx
  on public.user_sessions (user_id, started_at desc);
create index if not exists user_sessions_active_idx
  on public.user_sessions (user_id, last_seen_at desc) where ended_at is null;

create table if not exists public.user_activity (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  session_id uuid references public.user_sessions(id) on delete set null,
  activity_type text not null check (
    activity_type in ('login', 'logout', 'activity', 'device_registered', 'profile_updated')
  ),
  metadata jsonb not null default '{}'::jsonb check (jsonb_typeof(metadata) = 'object'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists user_activity_user_created_idx
  on public.user_activity (user_id, created_at desc);

create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  title text not null check (length(title) between 1 and 200),
  body text not null default '' check (length(body) <= 10000),
  data jsonb not null default '{}'::jsonb check (jsonb_typeof(data) = 'object'),
  read_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists notifications_user_unread_idx
  on public.notifications (user_id, created_at desc) where read_at is null;

create or replace function public.ritm_set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  new.updated_at := now();
  return new;
end;
$function$;
revoke all on function public.ritm_set_updated_at() from public, anon, authenticated;

do $block$
declare
  t text;
begin
  foreach t in array array['profiles', 'user_settings', 'user_devices', 'user_sessions', 'user_activity', 'notifications'] loop
    execute format('drop trigger if exists ritm_set_updated_at on public.%I', t);
    execute format('create trigger ritm_set_updated_at before update on public.%I for each row execute function public.ritm_set_updated_at()', t);
  end loop;
end;
$block$;

-- Create one profile when Auth creates a user. The user UUID is the Auth UUID,
-- so repeated sign-ins cannot create duplicate profiles.
create or replace function public.ritm_handle_auth_user_insert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  insert into public.profiles (
    id, username, display_name, email, created_at, last_sign_in_at,
    last_active_at, auth_method
  ) values (
    new.id,
    nullif(left(coalesce(new.raw_user_meta_data->>'username', ''), 64), ''),
    nullif(left(coalesce(new.raw_user_meta_data->>'display_name', new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'name', ''), 120), ''),
    new.email,
    coalesce(new.created_at, now()),
    new.last_sign_in_at,
    case when new.last_sign_in_at is not null then now() else null end,
    coalesce(nullif(new.raw_app_meta_data->>'provider', ''), new.raw_app_meta_data->'providers'->>0, 'email')
  ) on conflict (id) do nothing;
  return new;
end;
$function$;
revoke all on function public.ritm_handle_auth_user_insert() from public, anon, authenticated;

drop trigger if exists ritm_auth_user_created on auth.users;
create trigger ritm_auth_user_created
after insert on auth.users
for each row execute function public.ritm_handle_auth_user_insert();

-- Keep email/provider and login timestamps in sync with Supabase Auth.
create or replace function public.ritm_handle_auth_user_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  update public.profiles p
  set email = new.email,
      display_name = coalesce(p.display_name, nullif(left(coalesce(new.raw_user_meta_data->>'display_name', new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'name', ''), 120), '')),
      username = coalesce(p.username, nullif(left(coalesce(new.raw_user_meta_data->>'username', ''), 64), '')),
      auth_method = coalesce(nullif(new.raw_app_meta_data->>'provider', ''), new.raw_app_meta_data->'providers'->>0, 'email'),
      last_sign_in_at = coalesce(new.last_sign_in_at, p.last_sign_in_at),
      last_active_at = case
        when new.last_sign_in_at is distinct from old.last_sign_in_at then now()
        else p.last_active_at
      end
  where p.id = new.id;
  return new;
end;
$function$;
revoke all on function public.ritm_handle_auth_user_update() from public, anon, authenticated;

drop trigger if exists ritm_auth_user_updated on auth.users;
create trigger ritm_auth_user_updated
after update of email, last_sign_in_at, raw_user_meta_data, raw_app_meta_data on auth.users
for each row execute function public.ritm_handle_auth_user_update();

-- Backfill existing Auth users without overwriting any existing profile data.
insert into public.profiles (id, username, display_name, email, created_at, last_sign_in_at, last_active_at, auth_method)
select
  u.id,
  nullif(left(coalesce(u.raw_user_meta_data->>'username', ''), 64), ''),
  nullif(left(coalesce(u.raw_user_meta_data->>'display_name', u.raw_user_meta_data->>'full_name', u.raw_user_meta_data->>'name', ''), 120), ''),
  u.email,
  coalesce(u.created_at, now()),
  u.last_sign_in_at,
  u.last_sign_in_at,
  coalesce(nullif(u.raw_app_meta_data->>'provider', ''), u.raw_app_meta_data->'providers'->>0, 'email')
from auth.users u
on conflict (id) do nothing;

-- Default settings are provisioned with each new/backfilled profile.
create or replace function public.ritm_create_default_settings()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  insert into public.user_settings (user_id) values (new.id) on conflict (user_id) do nothing;
  return new;
end;
$function$;
revoke all on function public.ritm_create_default_settings() from public, anon, authenticated;

drop trigger if exists ritm_profile_create_settings on public.profiles;
create trigger ritm_profile_create_settings
after insert on public.profiles
for each row execute function public.ritm_create_default_settings();

insert into public.user_settings (user_id)
select id from public.profiles
on conflict (user_id) do nothing;

-- Session rows are only written through authenticated RPCs.
create or replace function public.ritm_log_session_start()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  insert into public.user_activity (user_id, session_id, activity_type, metadata)
  values (new.user_id, new.id, 'login', jsonb_build_object('platform', new.platform));
  update public.profiles set last_active_at = now() where id = new.user_id;
  return new;
end;
$function$;
revoke all on function public.ritm_log_session_start() from public, anon, authenticated;

drop trigger if exists ritm_session_started on public.user_sessions;
create trigger ritm_session_started
after insert on public.user_sessions
for each row execute function public.ritm_log_session_start();

create or replace function public.register_current_session(
  p_device_id uuid,
  p_platform text,
  p_device_name text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_auth_session_id uuid := nullif(auth.jwt()->>'session_id', '')::uuid;
  v_session_row_id uuid;
  v_device_name text := nullif(left(btrim(coalesce(p_device_name, '')), 120), '');
begin
  if v_user_id is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  if v_auth_session_id is null then
    raise exception 'Auth session claim is missing' using errcode = '22023';
  end if;
  if p_device_id is null then
    raise exception 'A client-generated device UUID is required' using errcode = '22023';
  end if;
  if p_platform is null or p_platform not in ('android', 'web', 'ios', 'unknown') then
    raise exception 'Unsupported platform' using errcode = '22023';
  end if;

  insert into public.user_devices (user_id, device_id, platform, device_name)
  values (v_user_id, p_device_id, p_platform, v_device_name)
  on conflict (user_id, device_id) do update
    set platform = excluded.platform,
        device_name = coalesce(excluded.device_name, user_devices.device_name),
        last_seen_at = now();

  insert into public.user_sessions (user_id, auth_session_id, device_id, platform)
  values (v_user_id, v_auth_session_id, p_device_id, p_platform)
  on conflict (user_id, auth_session_id) do update
    set device_id = excluded.device_id,
        platform = excluded.platform,
        last_seen_at = now(),
        ended_at = null
  returning id into v_session_row_id;

  update public.profiles set last_active_at = now() where id = v_user_id;
  return v_session_row_id;
end;
$function$;
revoke all on function public.register_current_session(uuid, text, text) from public, anon;
grant execute on function public.register_current_session(uuid, text, text) to authenticated;

create or replace function public.touch_user_activity()
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_auth_session_id uuid := nullif(auth.jwt()->>'session_id', '')::uuid;
  v_now timestamptz := now();
begin
  if v_user_id is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;

  update public.profiles set last_active_at = v_now where id = v_user_id;
  if v_auth_session_id is not null then
    update public.user_sessions
      set last_seen_at = v_now
      where user_id = v_user_id and auth_session_id = v_auth_session_id and ended_at is null;
  end if;

  if not exists (
    select 1 from public.user_activity a
    where a.user_id = v_user_id
      and a.activity_type = 'activity'
      and a.created_at > v_now - interval '5 minutes'
  ) then
    insert into public.user_activity (user_id, session_id, activity_type)
    select v_user_id, s.id, 'activity'
    from public.user_sessions s
    where s.user_id = v_user_id and s.auth_session_id = v_auth_session_id
    limit 1;
    if not found then
      insert into public.user_activity (user_id, activity_type) values (v_user_id, 'activity');
    end if;
  end if;
  return v_now;
end;
$function$;
revoke all on function public.touch_user_activity() from public, anon;
grant execute on function public.touch_user_activity() to authenticated;

create or replace function public.close_current_session()
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_auth_session_id uuid := nullif(auth.jwt()->>'session_id', '')::uuid;
  v_session_row_id uuid;
begin
  if v_user_id is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  if v_auth_session_id is null then
    return false;
  end if;

  update public.user_sessions
    set ended_at = now(), last_seen_at = now()
    where user_id = v_user_id and auth_session_id = v_auth_session_id and ended_at is null
    returning id into v_session_row_id;

  if v_session_row_id is null then
    return false;
  end if;
  insert into public.user_activity (user_id, session_id, activity_type)
  values (v_user_id, v_session_row_id, 'logout');
  update public.profiles set last_active_at = now() where id = v_user_id;
  return true;
end;
$function$;
revoke all on function public.close_current_session() from public, anon;
grant execute on function public.close_current_session() to authenticated;

-- Private avatar storage; each user's files live under {auth.uid()}/.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('ritm-avatars', 'ritm-avatars', false, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

drop policy if exists ritm_avatars_select_own on storage.objects;
create policy ritm_avatars_select_own on storage.objects
for select to authenticated
using (bucket_id = 'ritm-avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);

drop policy if exists ritm_avatars_insert_own on storage.objects;
create policy ritm_avatars_insert_own on storage.objects
for insert to authenticated
with check (bucket_id = 'ritm-avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);

drop policy if exists ritm_avatars_update_own on storage.objects;
create policy ritm_avatars_update_own on storage.objects
for update to authenticated
using (bucket_id = 'ritm-avatars' and (storage.foldername(name))[1] = (select auth.uid())::text)
with check (bucket_id = 'ritm-avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);

drop policy if exists ritm_avatars_delete_own on storage.objects;
create policy ritm_avatars_delete_own on storage.objects
for delete to authenticated
using (bucket_id = 'ritm-avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);

-- RLS and least-privilege client grants.
alter table public.profiles enable row level security;
alter table public.user_sessions enable row level security;
alter table public.user_settings enable row level security;
alter table public.user_activity enable row level security;
alter table public.notifications enable row level security;
alter table public.user_devices enable row level security;

revoke all on public.profiles, public.user_sessions, public.user_settings,
  public.user_activity, public.notifications, public.user_devices from anon, authenticated;

grant select on public.profiles to authenticated;
grant update (username, display_name, avatar_path) on public.profiles to authenticated;
grant select on public.user_sessions to authenticated;
grant select, insert, update, delete on public.user_settings to authenticated;
grant select on public.user_activity to authenticated;
grant select, update (read_at) on public.notifications to authenticated;
grant select on public.user_devices to authenticated;

drop policy if exists ritm_profiles_select_own on public.profiles;
create policy ritm_profiles_select_own on public.profiles
for select to authenticated using (id = (select auth.uid()));
drop policy if exists ritm_profiles_update_own on public.profiles;
create policy ritm_profiles_update_own on public.profiles
for update to authenticated using (id = (select auth.uid())) with check (id = (select auth.uid()));

drop policy if exists ritm_sessions_select_own on public.user_sessions;
create policy ritm_sessions_select_own on public.user_sessions
for select to authenticated using (user_id = (select auth.uid()));

drop policy if exists ritm_settings_select_own on public.user_settings;
create policy ritm_settings_select_own on public.user_settings
for select to authenticated using (user_id = (select auth.uid()));
drop policy if exists ritm_settings_insert_own on public.user_settings;
create policy ritm_settings_insert_own on public.user_settings
for insert to authenticated with check (user_id = (select auth.uid()));
drop policy if exists ritm_settings_update_own on public.user_settings;
create policy ritm_settings_update_own on public.user_settings
for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
drop policy if exists ritm_settings_delete_own on public.user_settings;
create policy ritm_settings_delete_own on public.user_settings
for delete to authenticated using (user_id = (select auth.uid()));

drop policy if exists ritm_activity_select_own on public.user_activity;
create policy ritm_activity_select_own on public.user_activity
for select to authenticated using (user_id = (select auth.uid()));

drop policy if exists ritm_notifications_select_own on public.notifications;
create policy ritm_notifications_select_own on public.notifications
for select to authenticated using (user_id = (select auth.uid()));
drop policy if exists ritm_notifications_update_own on public.notifications;
create policy ritm_notifications_update_own on public.notifications
for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

drop policy if exists ritm_devices_select_own on public.user_devices;
create policy ritm_devices_select_own on public.user_devices
for select to authenticated using (user_id = (select auth.uid()));

-- Grant no anonymous access. RPCs own the writes that require server mediation.
