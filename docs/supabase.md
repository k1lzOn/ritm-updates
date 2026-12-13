# RITM Supabase backend (Android + Web + Admin)

Используется уже подключённый проект `android-app-backend`; новый проект не создавался.

- Project ref: `twwrachsgaurexzlfnwa`
- Project URL: `https://twwrachsgaurexzlfnwa.supabase.co`
- Проверено: PostgreSQL, Auth, Storage и REST API — `ACTIVE_HEALTHY`.
- Существующие данные не удалялись. Таблица `app_releases` сохранена и расширена вместо создания дубликата таблицы версий.

## Таблицы

В `public` сейчас 13 таблиц. Исходная запись релиза `3.9.10` сохранена; в тот же каталог добавлен проверенный GitHub-релиз `3.9.53` (versionCode `74`) как текущий Android latest.

- `profiles` — профиль, Auth UUID, username/display name/email/avatar path, регистрация, вход, активность, статус и provider;
- `user_sessions` — Auth session, платформа, версия приложения, начало/последняя активность/завершение;
- `user_settings` — общие настройки Android/Web;
- `user_activity` — события входа, выхода и активности;
- `user_devices` — случайный UUID установки и платформа;
- `notifications` — персональные уведомления и отметка прочтения;
- `announcements` + `announcement_reads` — объявления и отметка «прочитано»;
- `news_posts` — новости, релизные заметки и отложенная публикация;
- `remote_config` — публичные JSON-флаги/тексты/maintenance config;
- `user_roles` — серверные роли `admin`, `editor`, `moderator`, `support`;
- `push_tokens` — FCM токены, закрытые от прямого клиентского чтения;
- `app_releases` — исходный каталог версий, дополнен платформой, минимально разрешённым versionCode, статусом, latest/mandatory и generic download URL.

Внешние ключи связывают таблицы с `profiles` и Auth; удаление Auth-профиля каскадно удаляет его пользовательские данные. Добавлены индексы и автоматические `updated_at` триггеры. Существующая запись `app_releases` сохранена.

## Auth / профиль / сессии

Email/password регистрация включена; подтверждение email обязательно (`mailer_autoconfirm=false`). Supabase Auth уже поддерживает sign-up, sign-in, sign-out и password recovery endpoint. DB-триггеры автоматически создают профиль и настройки по UUID из `auth.users`, синхронизируют email/provider/last sign-in. В Auth нет зарегистрированных пользователей; создание тестовой учётной записи не выполнялось.

Клиенты Android и Web должны использовать **один Project URL** и только publishable/anon key. После входа клиент должен вызывать RPC с пользовательским access token:

- `POST /rest/v1/rpc/register_current_session_v2` с `p_device_id` (случайный UUID установки), `p_platform` (`android` или `web`), `p_app_version`, `p_device_name`;
- `POST /rest/v1/rpc/touch_user_activity` при значимой активности (лог в журнал не чаще одного раза за 5 минут);
- перед `signOut()` — `POST /rest/v1/rpc/close_current_session`;
- при FCM-регистрации/отписке — `register_fcm_token` / `unregister_fcm_token`.

RPC проверяют текущего пользователя по JWT; клиент не передаёт произвольный owner ID. Разные платформы смогут читать один профиль и настройки после подключения клиентского кода.

## Объявления, новости и Remote Config

- Активные объявления отдаются через `announcements`; расписание учитывает `start_at`/`end_at`. Пользователь отмечает чтение своей строкой в `announcement_reads`.
- Типы объявления: `news`, `upcoming_update`, `release`, `maintenance`, `important`, `event`.
- `news_posts` и `app_releases` поддерживают `draft/scheduled/published/archived`. Запланированная запись становится видна автоматически по `published_at`, без cron job.
- `remote_config` содержит начальные публичные значения: maintenance mode/message, флаги новостей/объявлений и minimum version codes. Конфигурация читается без входа; хранить в ней секреты нельзя.
- Для Android/Web audience/platform значения являются метаданными отображения: клиенты фильтруют публичный контент по `target_audience`/`platform`. Они не используются как граница безопасности.

## Администрирование и безопасность

`has_ritm_role('admin')` проверяет активную роль в `user_roles`, а не значение, присланное клиентом. RLS позволяет админам управлять объявлениями, новостями, remote config и версиями, просматривать агрегаты/пользователей/сессии и назначать роли через защищённый `ritm_set_user_role`. Статус аккаунта меняется через Edge Function `ritm-admin-user-management`: она проверяет JWT и admin role, затем через server-side service key синхронизирует `profiles.account_status` с Auth ban/unban. Отдельная миграция убирает у `authenticated` прямое право менять этот столбец и оставляет его только `service_role`. Service key не попадает в браузер. Для начального админа есть `ritm_bootstrap_first_admin(email)`, доступная только `service_role`/доверенному SQL оператору; роль не может выдать себе клиент. Последнего активного администратора нельзя деактивировать.

RLS настроен на всех пользовательских/content таблицах. Пользователь читает только свои профили, настройки, сессии, устройства, активность, уведомления и прочитанное; публичный контент доступен только в активном/опубликованном окне; запись контента — только администратору. Анонимное чтение защищённых профилей проверено: PostgreSQL отклоняет запрос. Проверены также отсутствие видимых профилей без JWT и права RPC (аноним не может регистрировать сессии/активность).

Аватары хранятся в приватном bucket `ritm-avatars` (JPEG/PNG/WebP, до 5 MiB) по пути `{user UUID}/...`; Storage RLS ограничивает файлы владельцем. `push_tokens` напрямую закрыта от клиентов; отправка FCM пока не включена — для неё потребуются Firebase credentials как Edge Function secret и серверная Edge Function.

## RITM ADMIN

В `admin-panel/` находится отдельная веб-панель: экран входа через Supabase Auth, серверная проверка роли admin, статистика, пользователи/статусы, роли, объявления, новости, remote config, версии и уведомления. Она принимает только publishable/anon key (никогда `service_role`). Сборка проверена (`npm run build`), панель не развёрнута на публичном хостинге. Для запуска локально: `cd admin-panel && npm install && npm run dev`.

Панель не сможет войти, пока владелец не зарегистрирует и не подтвердит Auth-пользователя и не назначит ему первую роль admin через доверенную серверную операцию/SQL Editor. После подтверждения email первую роль можно выдать в Supabase SQL Editor командой `select public.ritm_bootstrap_first_admin('owner@example.com');` (заменить адрес на email аккаунта). Функция недоступна anon/authenticated и не может быть вызвана из клиентского приложения. В базе сейчас 0 пользователей и 0 администраторов; начальный email не был предоставлен.

## Что осталось настроить

1. В Supabase Auth заменить `site_url=http://localhost:3000` на реальный Web URL и добавить Web redirect URI + Android deep link. Сейчас allow-list пуст.
2. Создать/подтвердить Auth-пользователя владельца и назначить первую роль admin. Это не делалось, чтобы не выдумывать email/учётную запись.
3. Подключить исходные Android и Web клиенты к Auth/таблицам/RPC/Storage. В этом GitHub репозитории исходников нет, поэтому APK не менялся и клиентская синхронизация пока не работает.
4. При необходимости включить custom access token hook для RITM platform claims; пока audience/platform — публичный фильтр на стороне клиента.
5. Для Push отправки добавить Firebase service account только как Edge Function secret и развернуть функцию отправки. Сам FCM SDK/учёт токена ещё не встроен в приложение.

Интеграционные тесты реальной регистрации, входа/выхода, роли администратора и Android↔Web синхронизации не выполнялись: Auth connector не предоставляет sign-up/sign-in пользовательский поток, зарегистрированных аккаунтов/клиентского кода нет. Секретные ключи не извлекались и в файлы/клиенты не добавлялись.
