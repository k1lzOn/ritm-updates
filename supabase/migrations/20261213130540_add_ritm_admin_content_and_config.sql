-- RITM announcements, news, remote config, admin roles, metrics and push-token registry.
-- Additive only: keep all existing data and policies; do not touch the APK.

create table if not exists public.user_roles (
  user_id uuid not null references public.profiles(id) on delete cascade,
  role text not null check (role in ('admin', 'editor', 'moderator', 'support')),
  is_active boolean not null default true,
  granted_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, role)
);
create index if not exists user_roles_role_active_idx
  on public.user_roles (role, user_id) where is_active;

create or replace function public.ritm_account_is_active()
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select exists (
    select 1 from public.profiles p
    where p.id = (select auth.uid()) and p.account_status = 'active'
  );
$function$;
revoke all on function public.ritm_account_is_active() from public;
grant execute on function public.ritm_account_is_active() to anon, authenticated;

create or replace function public.has_ritm_role(p_role text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select public.ritm_account_is_active() and exists (
    select 1 from public.user_roles r
    where r.user_id = (select auth.uid()) and r.role = p_role and r.is_active
  );
$function$;
revoke all on function public.has_ritm_role(text) from public, anon;
grant execute on function public.has_ritm_role(text) to authenticated;

create or replace function public.ritm_current_platform()
returns text
language sql
stable
set search_path = ''
as $function$
  select case
    when auth.jwt()->'app_metadata'->>'ritm_platform' in ('android', 'web')
      then auth.jwt()->'app_metadata'->>'ritm_platform'
    else 'unknown'
  end;
$function$;
revoke all on function public.ritm_current_platform() from public;
grant execute on function public.ritm_current_platform() to anon, authenticated;

create or replace function public.ritm_target_matches(p_targets text[])
returns boolean
language sql
stable
set search_path = ''
as $function$
  select coalesce(p_targets @> array['all']::text[], false)
    or (public.ritm_current_platform() <> 'unknown'
        and coalesce(p_targets @> array[public.ritm_current_platform()]::text[], false));
$function$;
revoke all on function public.ritm_target_matches(text[]) from public;
grant execute on function public.ritm_target_matches(text[]) to anon, authenticated;

create table if not exists public.announcements (
  id uuid primary key default gen_random_uuid(),
  title text not null check (length(title) between 1 and 200),
  message text not null check (length(message) <= 20000),
  type text not null check (type in (
    'news', 'upcoming_update', 'release', 'maintenance', 'important', 'event'
  )),
  image_url text,
  is_active boolean not null default true,
  target_audience text[] not null default array['all']::text[]
    check (cardinality(target_audience) > 0 and target_audience <@ array['all','android','web']::text[]),
  start_at timestamptz not null default now(),
  end_at timestamptz,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (end_at is null or end_at > start_at)
);
create index if not exists announcements_active_window_idx
  on public.announcements (start_at, end_at) where is_active;

create table if not exists public.announcement_reads (
  announcement_id uuid not null references public.announcements(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  read_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (announcement_id, user_id)
);
create index if not exists announcement_reads_user_read_idx
  on public.announcement_reads (user_id, read_at desc);

create table if not exists public.news_posts (
  id uuid primary key default gen_random_uuid(),
  title text not null check (length(title) between 1 and 200),
  description text not null check (length(description) <= 30000),
  image_url text,
  published_at timestamptz not null,
  publication_status text not null default 'draft'
    check (publication_status in ('draft', 'scheduled', 'published', 'archived')),
  version text,
  download_url text,
  target_audience text[] not null default array['all']::text[]
    check (cardinality(target_audience) > 0 and target_audience <@ array['all','android','web']::text[]),
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists news_posts_publication_idx
  on public.news_posts (published_at desc) where publication_status in ('published','scheduled');

create table if not exists public.remote_config (
  config_key text primary key check (config_key ~ '^[a-z][a-z0-9_.-]{1,99}$'),
  value jsonb not null default 'null'::jsonb,
  description text not null default '',
  platform text not null default 'all' check (platform in ('all', 'android', 'web')),
  enabled boolean not null default true,
  updated_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists remote_config_enabled_platform_idx
  on public.remote_config (enabled, platform);

insert into public.remote_config (config_key, value, description, platform, enabled)
values
  ('maintenance_mode', 'false'::jsonb, 'Enable a maintenance screen in supported clients.', 'all', true),
  ('maintenance_message', '"Технические работы. Попробуйте позже."'::jsonb, 'Public maintenance message.', 'all', true),
  ('feature_announcements', 'true'::jsonb, 'Show the announcements feed.', 'all', true),
  ('feature_news', 'true'::jsonb, 'Show published news and release notes.', 'all', true),
  ('minimum_android_version_code', '0'::jsonb, 'Minimum supported Android version code; zero means no forced minimum.', 'android', true),
  ('minimum_web_version_code', '0'::jsonb, 'Minimum supported Web build code; zero means no forced minimum.', 'web', true)
on conflict (config_key) do nothing;

-- Extend the existing release catalog instead of creating a duplicate versions table.
alter table public.app_releases
  add column if not exists platform text not null default 'android',
  add column if not exists minimum_supported_version_code integer not null default 0,
  add column if not exists is_mandatory boolean not null default false,
  add column if not exists is_latest boolean not null default false,
  add column if not exists publication_status text not null default 'published',
  add column if not exists download_url text,
  add column if not exists updated_at timestamptz not null default now(),
  add column if not exists created_by uuid references public.profiles(id) on delete set null;

do $block$
begin
  if not exists (select 1 from pg_constraint where conname = 'app_releases_platform_check') then
    alter table public.app_releases add constraint app_releases_platform_check check (platform in ('android', 'web'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'app_releases_min_supported_check') then
    alter table public.app_releases add constraint app_releases_min_supported_check check (minimum_supported_version_code >= 0);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'app_releases_min_supported_le_version_check') then
    alter table public.app_releases add constraint app_releases_min_supported_le_version_check
      check (minimum_supported_version_code <= version_code);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'app_releases_publication_status_check') then
    alter table public.app_releases add constraint app_releases_publication_status_check
      check (publication_status in ('draft', 'scheduled', 'published', 'archived'));
  end if;
end;
$block$;
create index if not exists app_releases_platform_published_idx
  on public.app_releases (platform, published_at desc)
  where publication_status in ('published','scheduled');
create unique index if not exists app_releases_one_latest_per_platform_idx
  on public.app_releases (platform) where is_latest and publication_status = 'published';

-- Session version telemetry is opt-in and stores only app version/platform, no device fingerprint.
alter table public.user_sessions add column if not exists app_version text;
create index if not exists user_sessions_platform_version_idx
  on public.user_sessions (platform, app_version, started_at desc);

create table if not exists public.push_tokens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  device_id uuid,
  platform text not null check (platform in ('android', 'web')),
  fcm_token text not null unique check (length(fcm_token) between 16 and 4096),
  last_seen_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  foreign key (user_id, device_id)
    references public.user_devices(user_id, device_id) on delete cascade
);
create index if not exists push_tokens_user_idx on public.push_tokens (user_id, platform);

-- Keep updated_at on all new mutable tables.
do $block$
declare t text;
begin
  foreach t in array array['user_roles', 'announcements', 'announcement_reads', 'news_posts', 'remote_config', 'app_releases', 'push_tokens'] loop
    execute format('drop trigger if exists ritm_set_updated_at on public.%I', t);
    execute format('create trigger ritm_set_updated_at before update on public.%I for each row execute function public.ritm_set_updated_at()', t);
  end loop;
end;
$block$;

-- Ensure admin authority comes only from server-managed role rows.
create or replace function public.ritm_set_user_role(p_user_id uuid, p_role text, p_is_active boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if not public.has_ritm_role('admin') then
    raise exception 'Administrator role required' using errcode = '42501';
  end if;
  if p_role not in ('admin', 'editor', 'moderator', 'support') then
    raise exception 'Unsupported role' using errcode = '22023';
  end if;
  if p_user_id is null then
    raise exception 'User ID is required' using errcode = '22023';
  end if;
  if p_role = 'admin' and not p_is_active
     and exists (select 1 from public.user_roles r where r.user_id = p_user_id and r.role = 'admin' and r.is_active)
     and (select count(*) from public.user_roles r where r.role = 'admin' and r.is_active) <= 1 then
    raise exception 'Cannot deactivate the last administrator' using errcode = '23514';
  end if;

  insert into public.user_roles (user_id, role, is_active, granted_by)
  values (p_user_id, p_role, p_is_active, auth.uid())
  on conflict (user_id, role) do update
    set is_active = excluded.is_active, granted_by = excluded.granted_by;
end;
$function$;
revoke all on function public.ritm_set_user_role(uuid, text, boolean) from public, anon;
grant execute on function public.ritm_set_user_role(uuid, text, boolean) to authenticated;

-- One-time bootstrap is intentionally callable only by service_role / trusted SQL operators.
-- It will work after the owner creates their Auth account; no account exists yet to seed now.
create or replace function public.ritm_bootstrap_first_admin(p_email text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare v_user_id uuid;
begin
  if exists (select 1 from public.user_roles r where r.role = 'admin' and r.is_active) then
    raise exception 'An active administrator already exists' using errcode = '23505';
  end if;
  select u.id into v_user_id from auth.users u
  where lower(u.email) = lower(trim(p_email)) and u.email_confirmed_at is not null
  order by u.created_at asc limit 1;
  if v_user_id is null then
    raise exception 'No Auth user matches that email' using errcode = 'P0002';
  end if;
  insert into public.user_roles (user_id, role, is_active)
  values (v_user_id, 'admin', true)
  on conflict (user_id, role) do update set is_active = true;
  return v_user_id;
end;
$function$;
revoke all on function public.ritm_bootstrap_first_admin(text) from public, anon, authenticated;
grant execute on function public.ritm_bootstrap_first_admin(text) to service_role;

create or replace function public.get_ritm_admin_stats()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $function$
begin
  if not public.has_ritm_role('admin') then
    raise exception 'Administrator role required' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'total_users', (select count(*) from public.profiles),
    'new_registrations_7d', (select count(*) from public.profiles where created_at >= now() - interval '7 days'),
    'active_users_30d', (select count(*) from public.profiles where last_active_at >= now() - interval '30 days'),
    'login_events_30d', (select count(*) from public.user_activity where activity_type = 'login' and created_at >= now() - interval '30 days'),
    'sessions_by_platform_30d', coalesce((
      select jsonb_object_agg(x.platform, x.n) from (
        select platform, count(*) as n from public.user_sessions
        where started_at >= now() - interval '30 days' group by platform
      ) x
    ), '{}'::jsonb),
    'app_versions_30d', coalesce((
      select jsonb_object_agg(x.app_version, x.n) from (
        select coalesce(app_version, 'unknown') as app_version, count(*) as n
        from public.user_sessions where started_at >= now() - interval '30 days'
        group by coalesce(app_version, 'unknown')
      ) x
    ), '{}'::jsonb),
    'activity_events_30d', (select count(*) from public.user_activity where created_at >= now() - interval '30 days')
  );
end;
$function$;
revoke all on function public.get_ritm_admin_stats() from public, anon;
grant execute on function public.get_ritm_admin_stats() to authenticated;

create or replace function public.admin_create_notification(p_user_id uuid, p_title text, p_body text default '', p_data jsonb default '{}'::jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare v_id uuid;
begin
  if not public.has_ritm_role('admin') then
    raise exception 'Administrator role required' using errcode = '42501';
  end if;
  insert into public.notifications (user_id, title, body, data)
  values (p_user_id, p_title, coalesce(p_body, ''), coalesce(p_data, '{}'::jsonb))
  returning id into v_id;
  return v_id;
end;
$function$;
revoke all on function public.admin_create_notification(uuid, text, text, jsonb) from public, anon;
grant execute on function public.admin_create_notification(uuid, text, text, jsonb) to authenticated;

-- Clients submit their own token through these RPCs; token reads are server-only.
create or replace function public.register_fcm_token(p_token text, p_platform text, p_device_id uuid default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare v_user_id uuid := auth.uid(); v_id uuid;
begin
  if v_user_id is null then raise exception 'Authentication required' using errcode = '42501'; end if;
  if not public.ritm_account_is_active() then raise exception 'Account is not active' using errcode = '42501'; end if;
  if p_platform is null or p_platform not in ('android', 'web') then raise exception 'Unsupported platform' using errcode = '22023'; end if;
  if p_token is null or length(p_token) < 16 or length(p_token) > 4096 then raise exception 'Invalid FCM token' using errcode = '22023'; end if;
  if p_device_id is not null and not exists (
    select 1 from public.user_devices d where d.user_id = v_user_id and d.device_id = p_device_id
  ) then raise exception 'Device does not belong to the current user' using errcode = '42501'; end if;
  insert into public.push_tokens (user_id, device_id, platform, fcm_token)
  values (v_user_id, p_device_id, p_platform, p_token)
  on conflict (fcm_token) do update
    set user_id = excluded.user_id, device_id = excluded.device_id,
        platform = excluded.platform, last_seen_at = now()
  returning id into v_id;
  return v_id;
end;
$function$;
revoke all on function public.register_fcm_token(text, text, uuid) from public, anon;
grant execute on function public.register_fcm_token(text, text, uuid) to authenticated;

create or replace function public.unregister_fcm_token(p_token text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare v_user_id uuid := auth.uid(); v_count integer;
begin
  if v_user_id is null then raise exception 'Authentication required' using errcode = '42501'; end if;
  delete from public.push_tokens where user_id = v_user_id and fcm_token = p_token;
  get diagnostics v_count = row_count;
  return v_count > 0;
end;
$function$;
revoke all on function public.unregister_fcm_token(text) from public, anon;
grant execute on function public.unregister_fcm_token(text) to authenticated;

-- Version-aware session registration is additive to the original RPC.
create or replace function public.register_current_session_v2(
  p_device_id uuid, p_platform text, p_app_version text, p_device_name text default null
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
  if v_user_id is null then raise exception 'Authentication required' using errcode = '42501'; end if;
  if not public.ritm_account_is_active() then raise exception 'Account is not active' using errcode = '42501'; end if;
  if v_auth_session_id is null then raise exception 'Auth session claim is missing' using errcode = '22023'; end if;
  if p_device_id is null then raise exception 'A client-generated device UUID is required' using errcode = '22023'; end if;
  if p_platform is null or p_platform not in ('android', 'web') then raise exception 'Unsupported platform' using errcode = '22023'; end if;
  if p_app_version is not null and length(p_app_version) > 32 then raise exception 'Invalid app version' using errcode = '22023'; end if;

  insert into public.user_devices (user_id, device_id, platform, device_name)
  values (v_user_id, p_device_id, p_platform, v_device_name)
  on conflict (user_id, device_id) do update
    set platform = excluded.platform,
        device_name = coalesce(excluded.device_name, user_devices.device_name),
        last_seen_at = now();

  insert into public.user_sessions (user_id, auth_session_id, device_id, platform, app_version)
  values (v_user_id, v_auth_session_id, p_device_id, p_platform, p_app_version)
  on conflict (user_id, auth_session_id) do update
    set device_id = excluded.device_id,
        platform = excluded.platform,
        app_version = excluded.app_version,
        last_seen_at = now(),
        ended_at = null
  returning id into v_session_row_id;
  update public.profiles set last_active_at = now() where id = v_user_id;
  return v_session_row_id;
end;
$function$;
revoke all on function public.register_current_session_v2(uuid, text, text, text) from public, anon;
grant execute on function public.register_current_session_v2(uuid, text, text, text) to authenticated;

-- Apply admin/active-account policies to existing user-owned tables.
drop policy if exists ritm_profiles_select_own on public.profiles;
create policy ritm_profiles_select_own on public.profiles
for select to authenticated using (id = (select auth.uid()) and public.ritm_account_is_active());
drop policy if exists ritm_profiles_update_own on public.profiles;
create policy ritm_profiles_update_own on public.profiles
for update to authenticated using (id = (select auth.uid()) and public.ritm_account_is_active())
with check (id = (select auth.uid()) and public.ritm_account_is_active());
drop policy if exists ritm_profiles_admin_select on public.profiles;
create policy ritm_profiles_admin_select on public.profiles
for select to authenticated using (public.has_ritm_role('admin'));
drop policy if exists ritm_profiles_admin_update_status on public.profiles;
create policy ritm_profiles_admin_update_status on public.profiles
for update to authenticated using (public.has_ritm_role('admin')) with check (public.has_ritm_role('admin'));
grant update (account_status) on public.profiles to authenticated;

create or replace function public.ritm_prevent_last_admin_suspension()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if old.account_status = 'active' and new.account_status <> 'active'
     and exists (select 1 from public.user_roles r where r.user_id = old.id and r.role = 'admin' and r.is_active)
     and (
       select count(*)
       from public.user_roles r
       join public.profiles p on p.id = r.user_id
       where r.role = 'admin' and r.is_active and p.account_status = 'active'
     ) <= 1 then
    raise exception 'Cannot suspend the last active administrator' using errcode = '23514';
  end if;
  return new;
end;
$function$;
revoke all on function public.ritm_prevent_last_admin_suspension() from public, anon, authenticated;
drop trigger if exists ritm_prevent_last_admin_suspension on public.profiles;
create trigger ritm_prevent_last_admin_suspension
before update of account_status on public.profiles
for each row execute function public.ritm_prevent_last_admin_suspension();

drop policy if exists ritm_sessions_select_own on public.user_sessions;
create policy ritm_sessions_select_own on public.user_sessions
for select to authenticated using (user_id = (select auth.uid()) and public.ritm_account_is_active());
drop policy if exists ritm_sessions_admin_select on public.user_sessions;
create policy ritm_sessions_admin_select on public.user_sessions
for select to authenticated using (public.has_ritm_role('admin'));

drop policy if exists ritm_settings_select_own on public.user_settings;
create policy ritm_settings_select_own on public.user_settings
for select to authenticated using (user_id = (select auth.uid()) and public.ritm_account_is_active());
drop policy if exists ritm_settings_insert_own on public.user_settings;
create policy ritm_settings_insert_own on public.user_settings
for insert to authenticated with check (user_id = (select auth.uid()) and public.ritm_account_is_active());
drop policy if exists ritm_settings_update_own on public.user_settings;
create policy ritm_settings_update_own on public.user_settings
for update to authenticated using (user_id = (select auth.uid()) and public.ritm_account_is_active())
with check (user_id = (select auth.uid()) and public.ritm_account_is_active());
drop policy if exists ritm_settings_delete_own on public.user_settings;
create policy ritm_settings_delete_own on public.user_settings
for delete to authenticated using (user_id = (select auth.uid()) and public.ritm_account_is_active());
drop policy if exists ritm_settings_admin_select on public.user_settings;
create policy ritm_settings_admin_select on public.user_settings
for select to authenticated using (public.has_ritm_role('admin'));

drop policy if exists ritm_activity_select_own on public.user_activity;
create policy ritm_activity_select_own on public.user_activity
for select to authenticated using (user_id = (select auth.uid()) and public.ritm_account_is_active());
drop policy if exists ritm_activity_admin_select on public.user_activity;
create policy ritm_activity_admin_select on public.user_activity
for select to authenticated using (public.has_ritm_role('admin'));

drop policy if exists ritm_notifications_select_own on public.notifications;
create policy ritm_notifications_select_own on public.notifications
for select to authenticated using (user_id = (select auth.uid()) and public.ritm_account_is_active());
drop policy if exists ritm_notifications_update_own on public.notifications;
create policy ritm_notifications_update_own on public.notifications
for update to authenticated using (user_id = (select auth.uid()) and public.ritm_account_is_active())
with check (user_id = (select auth.uid()) and public.ritm_account_is_active());
drop policy if exists ritm_notifications_admin_select on public.notifications;
create policy ritm_notifications_admin_select on public.notifications
for select to authenticated using (public.has_ritm_role('admin'));

drop policy if exists ritm_devices_select_own on public.user_devices;
create policy ritm_devices_select_own on public.user_devices
for select to authenticated using (user_id = (select auth.uid()) and public.ritm_account_is_active());
drop policy if exists ritm_devices_admin_select on public.user_devices;
create policy ritm_devices_admin_select on public.user_devices
for select to authenticated using (public.has_ritm_role('admin'));

-- The original activity RPC also refuses suspended users.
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
  if v_user_id is null or not public.ritm_account_is_active() then
    raise exception 'Active authenticated account required' using errcode = '42501';
  end if;
  update public.profiles set last_active_at = v_now where id = v_user_id;
  if v_auth_session_id is not null then
    update public.user_sessions set last_seen_at = v_now
    where user_id = v_user_id and auth_session_id = v_auth_session_id and ended_at is null;
  end if;
  if not exists (
    select 1 from public.user_activity a
    where a.user_id = v_user_id and a.activity_type = 'activity'
      and a.created_at > v_now - interval '5 minutes'
  ) then
    insert into public.user_activity (user_id, session_id, activity_type)
    select v_user_id, s.id, 'activity' from public.user_sessions s
    where s.user_id = v_user_id and s.auth_session_id = v_auth_session_id limit 1;
    if not found then
      insert into public.user_activity (user_id, activity_type) values (v_user_id, 'activity');
    end if;
  end if;
  return v_now;
end;
$function$;
revoke all on function public.touch_user_activity() from public, anon;
grant execute on function public.touch_user_activity() to authenticated;

-- Authenticated readers see only active/current announcements. Admins can manage all.
alter table public.user_roles enable row level security;
alter table public.announcements enable row level security;
alter table public.announcement_reads enable row level security;
alter table public.news_posts enable row level security;
alter table public.remote_config enable row level security;
alter table public.app_releases enable row level security;
alter table public.push_tokens enable row level security;

revoke all on public.user_roles, public.announcements, public.announcement_reads,
  public.news_posts, public.remote_config, public.app_releases, public.push_tokens from anon, authenticated;

grant select on public.user_roles to authenticated;
grant select on public.announcements to anon, authenticated;
grant insert, update, delete on public.announcements to authenticated;
grant select, insert, update (read_at) on public.announcement_reads to authenticated;
grant select on public.news_posts, public.remote_config, public.app_releases to anon, authenticated;
grant insert, update, delete on public.news_posts, public.remote_config, public.app_releases to authenticated;

-- User role lookup; no client can write role rows directly.
drop policy if exists ritm_user_roles_read_self on public.user_roles;
create policy ritm_user_roles_read_self on public.user_roles
for select to authenticated using (user_id = (select auth.uid()));
drop policy if exists ritm_user_roles_admin_read on public.user_roles;
create policy ritm_user_roles_admin_read on public.user_roles
for select to authenticated using (public.has_ritm_role('admin'));

-- Anonymous/authenticated announcement feed; audience matching can use only signed app_metadata.
drop policy if exists ritm_announcements_public_read on public.announcements;
create policy ritm_announcements_public_read on public.announcements
for select to anon, authenticated using (
  is_active and start_at <= now() and (end_at is null or end_at > now())
  and public.ritm_target_matches(target_audience)
  and ((select auth.uid()) is null or public.ritm_account_is_active())
);
drop policy if exists ritm_announcements_admin_manage on public.announcements;
create policy ritm_announcements_admin_manage on public.announcements
for all to authenticated using (public.has_ritm_role('admin'))
with check (public.has_ritm_role('admin'));

drop policy if exists ritm_announcement_reads_own_select on public.announcement_reads;
create policy ritm_announcement_reads_own_select on public.announcement_reads
for select to authenticated using (user_id = (select auth.uid()) and public.ritm_account_is_active());
drop policy if exists ritm_announcement_reads_own_insert on public.announcement_reads;
create policy ritm_announcement_reads_own_insert on public.announcement_reads
for insert to authenticated with check (user_id = (select auth.uid()) and public.ritm_account_is_active());
drop policy if exists ritm_announcement_reads_own_update on public.announcement_reads;
create policy ritm_announcement_reads_own_update on public.announcement_reads
for update to authenticated using (user_id = (select auth.uid()) and public.ritm_account_is_active())
with check (user_id = (select auth.uid()) and public.ritm_account_is_active());

-- Scheduled items become visible at published_at without a cron job.
drop policy if exists ritm_news_public_read on public.news_posts;
create policy ritm_news_public_read on public.news_posts
for select to anon, authenticated using (
  publication_status in ('published', 'scheduled') and published_at <= now()
  and public.ritm_target_matches(target_audience)
  and ((select auth.uid()) is null or public.ritm_account_is_active())
);
drop policy if exists ritm_news_admin_manage on public.news_posts;
create policy ritm_news_admin_manage on public.news_posts
for all to authenticated using (public.has_ritm_role('admin'))
with check (public.has_ritm_role('admin'));

drop policy if exists ritm_remote_config_public_read on public.remote_config;
create policy ritm_remote_config_public_read on public.remote_config
for select to anon, authenticated using (
  enabled and (platform = 'all' or platform = public.ritm_current_platform())
  and ((select auth.uid()) is null or public.ritm_account_is_active())
);
drop policy if exists ritm_remote_config_admin_manage on public.remote_config;
create policy ritm_remote_config_admin_manage on public.remote_config
for all to authenticated using (public.has_ritm_role('admin'))
with check (public.has_ritm_role('admin'));

drop policy if exists "Anyone can read app releases" on public.app_releases;
create policy "Anyone can read app releases" on public.app_releases
for select to anon, authenticated using (
  publication_status in ('published','scheduled') and published_at <= now()
  and ((select auth.uid()) is null or public.ritm_account_is_active())
);
drop policy if exists ritm_app_releases_admin_manage on public.app_releases;
create policy ritm_app_releases_admin_manage on public.app_releases
for all to authenticated using (public.has_ritm_role('admin'))
with check (public.has_ritm_role('admin'));

-- Notifications can be read/marked read by each user; admin writes via RPC, not table grants.
grant execute on function public.admin_create_notification(uuid, text, text, jsonb) to authenticated;

create or replace function public.admin_update_notification(p_id uuid, p_title text, p_body text, p_data jsonb default '{}'::jsonb)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare v_count integer;
begin
  if not public.has_ritm_role('admin') then
    raise exception 'Administrator role required' using errcode = '42501';
  end if;
  update public.notifications
    set title = p_title, body = coalesce(p_body, ''), data = coalesce(p_data, '{}'::jsonb)
    where id = p_id;
  get diagnostics v_count = row_count;
  return v_count > 0;
end;
$function$;
revoke all on function public.admin_update_notification(uuid, text, text, jsonb) from public, anon;
grant execute on function public.admin_update_notification(uuid, text, text, jsonb) to authenticated;

create or replace function public.admin_delete_notification(p_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare v_count integer;
begin
  if not public.has_ritm_role('admin') then
    raise exception 'Administrator role required' using errcode = '42501';
  end if;
  delete from public.notifications where id = p_id;
  get diagnostics v_count = row_count;
  return v_count > 0;
end;
$function$;
revoke all on function public.admin_delete_notification(uuid) from public, anon;
grant execute on function public.admin_delete_notification(uuid) to authenticated;

-- Push tokens are never directly readable by a client; server functions/Edge Functions handle them.
revoke all on public.push_tokens from anon, authenticated;
grant select, insert, update, delete on public.push_tokens to service_role;

-- A suspended/disabled account cannot access its own RITM data or avatar objects.
drop policy if exists ritm_avatars_select_own on storage.objects;
create policy ritm_avatars_select_own on storage.objects
for select to authenticated using (
  bucket_id = 'ritm-avatars' and (storage.foldername(name))[1] = (select auth.uid())::text
  and public.ritm_account_is_active()
);
drop policy if exists ritm_avatars_insert_own on storage.objects;
create policy ritm_avatars_insert_own on storage.objects
for insert to authenticated with check (
  bucket_id = 'ritm-avatars' and (storage.foldername(name))[1] = (select auth.uid())::text
  and public.ritm_account_is_active()
);
drop policy if exists ritm_avatars_update_own on storage.objects;
create policy ritm_avatars_update_own on storage.objects
for update to authenticated using (
  bucket_id = 'ritm-avatars' and (storage.foldername(name))[1] = (select auth.uid())::text
  and public.ritm_account_is_active()
) with check (
  bucket_id = 'ritm-avatars' and (storage.foldername(name))[1] = (select auth.uid())::text
  and public.ritm_account_is_active()
);
drop policy if exists ritm_avatars_delete_own on storage.objects;
create policy ritm_avatars_delete_own on storage.objects
for delete to authenticated using (
  bucket_id = 'ritm-avatars' and (storage.foldername(name))[1] = (select auth.uid())::text
  and public.ritm_account_is_active()
);

-- Admin-only role bootstrap is deliberately not run: there are no registered Auth users yet.
