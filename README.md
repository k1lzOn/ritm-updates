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

## Supabase

В подключённом Supabase-проекте настроены единая база пользователей Android/Web, объявления, новости, Remote Config, роли, статистика и приватный bucket аватаров. Есть отдельная заготовка панели [RITM Admin](admin-panel/). Включены Auth-триггеры, защищённые RPC и RLS.

Текущий APK не подключён к этой базе. В этом репозитории нет исходников Android/Web, поэтому клиентам ещё нужно добавить Auth/RPC вызовы; см. [инструкцию](docs/supabase.md). SQL-миграции лежат в [`supabase/migrations`](supabase/migrations).

Все релизы: https://github.com/k1lzOn/ritm-updates/releases
