# Ritm Updates

Android-релизы Ritm. Репозиторий хранит APK и Supabase-схему публичного каталога релизов.

## Последний опубликованный релиз

- Версия: `3.9.53`
- versionCode: `74`
- Скачать: [ritm.apk](https://github.com/k1lzOn/ritm-updates/releases/download/v3.9.53/ritm.apk)
- Страница релиза: https://github.com/k1lzOn/ritm-updates/releases/tag/v3.9.53
- SHA-256: `ea4e6d5b73baac1400e4f93e60221e07475a626068e18cdc67a26ad18e4a0ba8`

### Что нового

- Добавлена погода в Павлодаре.
- Улучшены персонажи и часы.
- Улучшена работа с фотографиями в Ritm AI.
- Обновлены расписание и время звонков.
- Улучшена плавность работы.
- Подготовлена backend-база Supabase для каталога релизов: таблица `public.app_releases`, REST API для чтения и защита записей через RLS.

> Supabase-каталог подготовлен на сервере. Текущий APK пока не получает данные обновлений из Supabase.

## Supabase

Добавлена таблица `public.app_releases` для каталога Android-релизов. Она доступна клиентам только на чтение через Supabase REST API; запись разрешена только доверенным административным средствам. Начальная миграция содержит релиз `3.9.10`.

Настройка и пример запроса для Android-приложения описаны в [docs/supabase.md](docs/supabase.md). SQL-миграция находится в [`supabase/migrations`](supabase/migrations).

Все релизы: https://github.com/k1lzOn/ritm-updates/releases
