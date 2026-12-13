# Supabase для каталога релизов Ritm

В этом репозитории нет исходников Android-приложения — здесь хранится APK. Поэтому интеграция подготовлена на стороне backend: схема таблицы, публичное чтение каталога и документация REST API. Она не встраивает ключи или клиентский код в APK.

## Проект

Используется существующий Supabase-проект `android-app-backend`.

- Project ref: `twwrachsgaurexzlfnwa`
- Project URL: `https://twwrachsgaurexzlfnwa.supabase.co`
- REST endpoint: `https://twwrachsgaurexzlfnwa.supabase.co/rest/v1/app_releases`

В Android-клиенте нужен только publishable/anon key. Получайте его в Supabase Dashboard и храните в настройках сборки, а не в Git. **Не используйте `service_role`/secret key в клиентском приложении**: он обходит Row Level Security.

## Схема и права

Миграция [`../supabase/migrations/20261213122519_create_app_releases.sql`](../supabase/migrations/20261213122519_create_app_releases.sql) создаёт таблицу `public.app_releases` с версией, versionCode, URL APK, SHA-256, заметками и датой публикации. RLS включён; роль `anon` и авторизованные клиенты могут только читать записи. Публичная запись запрещена. Новый релиз добавляйте доверенным операторским инструментом с административным доступом.

Текущий каталог содержит релиз `3.9.10` (versionCode `31`). APK по-прежнему скачивается из GitHub Releases/raw, Supabase хранит только метаданные.

## Запросить последний релиз

Отправьте GET-запрос:

```text
https://twwrachsgaurexzlfnwa.supabase.co/rest/v1/app_releases?select=version,version_code,apk_url,sha256,release_notes,published_at&order=published_at.desc&limit=1
```

Заголовки:

```text
apikey: <SUPABASE_PUBLISHABLE_KEY>
Authorization: Bearer <SUPABASE_PUBLISHABLE_KEY>
```

Ответ — JSON-массив с одной записью, например:

```json
[
  {
    "version": "3.9.10",
    "version_code": 31,
    "apk_url": "https://raw.githubusercontent.com/k1lzOn/ritm-updates/main/releases/3.9.10/Ritm.apk",
    "sha256": "b8a58a67431cd4ad1d24cff633aede25717c92b8fa9d98c51393922f2ef44bbb",
    "release_notes": ["Нижняя навигация оформлена в стиле капсулы."],
    "published_at": "2026-12-13T00:00:00+00:00"
  }
]
```

Проверяйте SHA-256 скачанного APK перед установкой. Если приложение будет подключено напрямую через `supabase-kt`, используйте publishable/anon key и сохраняйте чтение под RLS; добавлять secret key в Android нельзя.

## Применение миграции

Для локальной разработки установите Supabase CLI и выполните `supabase link --project-ref twwrachsgaurexzlfnwa`, затем `supabase db push`. Миграция также была применена к подключённому Supabase-проекту при настройке этой интеграции.
