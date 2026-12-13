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

В `admin-panel/` находится отдельная веб-панель: регистрация Auth-пользователя с письмом подтверждения, вход через Supabase Auth, восстановление пароля, проверка активной роли admin, статистика, пользователи/статусы, роли, CRUD объявлений и новостей, remote config, версии и уведомления. Регистрация создаёт только обычную Auth-учётную запись; никакая роль не выдаётся из формы. Панель принимает только publishable/anon key (никогда `service_role`). Vite настроен для project Pages path `/ritm-updates/`; signup и password recovery формируют redirect из `import.meta.env.BASE_URL`.

Production URL: `https://k1lzon.github.io/ritm-updates/`. Сайт опубликован через GitHub Pages Actions; workflow загружает только `admin-panel/dist` (успешный deployment 2026-12-13). Supabase Auth Site URL и Redirect allow-list настроены на этот фактически используемый callback URL.

Панель не сможет войти, пока владелец не зарегистрирует и не подтвердит Auth-пользователя и не назначит ему первую роль admin через доверенную серверную операцию/SQL Editor. После подтверждения email первую роль можно выдать в Supabase SQL Editor командой `select public.ritm_bootstrap_first_admin('owner@example.com');` (заменить адрес на email аккаунта). Функция недоступна anon/authenticated и не может быть вызвана из клиентского приложения. В базе сейчас 0 пользователей и 0 администраторов; начальный email не был предоставлен.

## Redirect URLs и SMTP

В Supabase Auth установлено:

- Site URL: `https://k1lzon.github.io/ritm-updates/`;
- Redirect allow-list: только `https://k1lzon.github.io/ritm-updates/`.

Signup и password recovery используют `new URL(import.meta.env.BASE_URL, window.location.origin)`; production Vite base — `/ritm-updates/`. Отдельных callback routes/доменов в панели нет, лишние redirect patterns не добавлялись. Email confirmation остаётся обязательным (`mailer_autoconfirm=false`).

Custom SMTP не настроен (`smtp_host`, `smtp_port`, `smtp_user`, `smtp_pass`, `smtp_admin_email` пусты). Для подключения: выбрать провайдера и подтвердить sender domain; получить его SMTP host, port/encryption, username, password и sender address; в Supabase Dashboard открыть Authentication → SMTP Settings, включить custom SMTP и перенести значения провайдера в соответствующие поля. Использовать именно значения из кабинета выбранного провайдера; не помещать SMTP credentials в frontend, GitHub или переписку. Проверить SPF/DKIM/DMARC по инструкциям провайдера. Email отправки не выполнялись; текущий Auth email rate limit — 2 сообщения/час.

## Что осталось настроить

1. Подключить и проверить SMTP. Реальные письма не отправлялись без разрешения владельца.
2. После того как владелец самостоятельно зарегистрирует и подтвердит свой Auth email, назначить первую роль admin только доверенной серверной процедурой. Пользователь и email не выдумывать; роли через форму регистрации не назначаются.
3. Подключить исходные Android и Web клиенты к Auth/таблицам/RPC/Storage. В этом GitHub репозитории исходников нет, поэтому APK не менялся и клиентская синхронизация пока не работает.
4. При необходимости включить custom access token hook для RITM platform claims; пока audience/platform — публичный фильтр на стороне клиента.
5. Для Push отправки добавить Firebase service account только как Edge Function secret и развернуть функцию отправки. Сам FCM SDK/учёт токена ещё не встроен в приложение.

Проверка текущего состояния (2026-12-13): Auth signup включён, email provider включён, подтверждение обязательно; production Site URL и единственный используемый Redirect URL сверены с Vite base. SMTP не настроен. Проверены RLS на 13/13 public tables и привилегии административных RPC: anon не имеет прав записи/bootstrap/admin stats; `authenticated` без активной DB-роли не проходит `has_ritm_role('admin')`. Bootstrap доступен только `service_role`/доверенному SQL оператору. Auth/профили/user_roles сейчас пусты. Auth-пользователь и admin не создавались.

Сборка signup/recovery UI проходит; подтверждение регистрации и сброс пароля должны возвращаться в production base URL. Фактические email, signed-JWT login, реальный admin login и CRUD-запросы не проверялись: для этого нужны Auth-пользователь и разрешение владельца на отправку писем. Триггер `auth.users` только создаёт профиль; отдельный триггер создаёт default settings, ни один не выдаёт `user_roles`. Service/secret keys не добавлены во frontend или репозиторий. Android↔Web синхронизация не проверена, поскольку клиентских исходников нет.
