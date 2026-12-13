# Ritm Updates

Android-релизы Ritm. Репозиторий хранит APK и Supabase-схему публичного каталога релизов.

## Последний опубликованный релиз

- Версия: `3.9.10`
- versionCode: `31`
- Скачать: [Ritm.apk](https://raw.githubusercontent.com/k1lzOn/ritm-updates/main/releases/3.9.10/Ritm.apk)
- Страница релиза: https://github.com/k1lzOn/ritm-updates/releases/tag/v3.9.10
- SHA-256: `b8a58a67431cd4ad1d24cff633aede25717c92b8fa9d98c51393922f2ef44bbb`

### Что нового

- Нижняя навигация оформлена в стиле капсулы.
- Убран светящийся внешний контур у нижней панели.
- Обновлены номер версии и информация о сборке до `3.9.10`.

## Supabase

Добавлена таблица `public.app_releases` для каталога Android-релизов. Она доступна клиентам только на чтение через Supabase REST API; запись разрешена только доверенным административным средствам. Уже опубликованный релиз `3.9.10` включён в начальную миграцию.

Настройка и пример запроса для Android-приложения описаны в [docs/supabase.md](docs/supabase.md). SQL-миграция находится в [`supabase/migrations`](supabase/migrations).

Все релизы: https://github.com/k1lzOn/ritm-updates/releases
