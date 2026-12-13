-- Public, read-only release feed for the Ritm Android app.
create table if not exists public.app_releases (
  id uuid primary key default gen_random_uuid(),
  version text not null unique check (length(version) <= 32),
  version_code integer not null unique check (version_code > 0),
  apk_url text not null,
  sha256 text not null check (sha256 ~ '^[0-9a-f]{64}$'),
  release_notes text[] not null default '{}',
  published_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

comment on table public.app_releases is 'Published Ritm Android app releases; readable publicly, writable only by trusted operators.';

alter table public.app_releases enable row level security;

grant select on public.app_releases to anon, authenticated;
create policy "Anyone can read app releases"
  on public.app_releases
  for select
  to anon, authenticated
  using (true);

-- Keep writes restricted to trusted server-side/admin access. Never expose a service-role key in an app.
revoke insert, update, delete, truncate, references, trigger on public.app_releases from anon, authenticated;

insert into public.app_releases (
  version,
  version_code,
  apk_url,
  sha256,
  release_notes,
  published_at
) values (
  '3.9.10',
  31,
  'https://raw.githubusercontent.com/k1lzOn/ritm-updates/main/releases/3.9.10/Ritm.apk',
  'b8a58a67431cd4ad1d24cff633aede25717c92b8fa9d98c51393922f2ef44bbb',
  array[
    'Нижняя навигация оформлена в стиле капсулы.',
    'Убран светящийся внешний контур у нижней панели.',
    'Обновлены номер версии и информация о сборке до 3.9.10.'
  ],
  '2026-12-13T00:00:00Z'
)
on conflict (version) do nothing;
