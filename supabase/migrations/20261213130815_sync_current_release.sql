-- Sync verified current GitHub release metadata without deleting older releases.
update public.app_releases
set is_latest = false
where platform = 'android' and is_latest;

insert into public.app_releases (
  version, version_code, platform, apk_url, download_url, sha256,
  release_notes, published_at, minimum_supported_version_code,
  is_mandatory, is_latest, publication_status
) values (
  '3.9.53',
  74,
  'android',
  'https://github.com/k1lzOn/ritm-updates/releases/download/v3.9.53/ritm.apk',
  'https://github.com/k1lzOn/ritm-updates/releases/download/v3.9.53/ritm.apk',
  'ea4e6d5b73baac1400e4f93e60221e07475a626068e18cdc67a26ad18e4a0ba8',
  array[
    'Добавлена погода в Павлодаре.',
    'Улучшены персонажи и часы.',
    'Улучшена работа с фотографиями в Ritm AI.',
    'Обновлены расписание и время звонков.',
    'Улучшена плавность работы.'
  ],
  '2026-12-07T14:56:08Z',
  0,
  false,
  true,
  'published'
)
on conflict (version) do update set
  version_code = excluded.version_code,
  platform = excluded.platform,
  apk_url = excluded.apk_url,
  download_url = excluded.download_url,
  sha256 = excluded.sha256,
  release_notes = excluded.release_notes,
  published_at = excluded.published_at,
  minimum_supported_version_code = excluded.minimum_supported_version_code,
  is_mandatory = excluded.is_mandatory,
  is_latest = excluded.is_latest,
  publication_status = excluded.publication_status;
