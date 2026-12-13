import { createClient } from '@supabase/supabase-js';
import './style.css';

const PROJECT_URL = 'https://twwrachsgaurexzlfnwa.supabase.co';
const app = document.querySelector('#app');
let db = null;
let adminUser = null;
let activeTab = 'overview';
let recoverySession = false;

const esc = (value = '') => String(value).replace(/[&<>"']/g, (ch) => ({
  '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'
}[ch]));
const prettyDate = (value) => value ? new Date(value).toLocaleString('ru-RU') : '—';
const valueOf = (form, name) => new FormData(form).get(name)?.toString().trim() ?? '';
const panelRedirectUrl = () => new URL(import.meta.env.BASE_URL || '/', window.location.origin).toString();
const recoveryFlowRequested = () => new URLSearchParams(window.location.hash.replace(/^#/, '')).get('type') === 'recovery'
  || new URLSearchParams(window.location.search).get('type') === 'recovery';
const toast = (message, isError = false) => {
  const el = document.querySelector('#toast');
  if (!el) return;
  el.textContent = message;
  el.className = `toast visible${isError ? ' error' : ''}`;
  window.clearTimeout(toast.timer);
  toast.timer = window.setTimeout(() => el.classList.remove('visible'), 3500);
};

function isSecretKey(key) {
  if (key.startsWith('sb_secret_')) return true;
  try {
    const payload = JSON.parse(atob(key.split('.')[1].replace(/-/g, '+').replace(/_/g, '/')));
    return payload.role === 'service_role';
  } catch {
    return false;
  }
}

function renderLogin(message = '', mode = 'login') {
  const registering = mode === 'signup';
  app.innerHTML = `
    <main class="login-wrap">
      <section class="login-card">
        <div class="brand-mark">R</div>
        <p class="eyebrow">CONTROL CENTER</p>
        <h1>RITM <span>ADMIN</span></h1>
        <p class="muted">Единая панель управления Android и Web</p>
        ${message ? `<div class="notice">${esc(message)}</div>` : ''}
        <p class="hint">${registering ? 'Регистрация создаёт только обычную Auth-учётную запись. Роль admin выдаётся отдельно доверенной серверной процедурой.' : 'Подтверждённая Auth-учётная запись без активной роли admin в панель не войдёт.'}</p>
        <form id="login-form" class="stack">
          <label>Supabase Project URL
            <input name="url" type="url" value="${esc(sessionStorage.getItem('ritm_url') || PROJECT_URL)}" required />
          </label>
          <label>Publishable / anon key
            <input name="key" type="password" autocomplete="off" value="${esc(sessionStorage.getItem('ritm_key') || '')}" required />
          </label>
          <div class="hint">Используй только publishable/anon key. Secret/service_role key в браузере запрещён.</div>
          <label>Email
            <input name="email" type="email" autocomplete="email" required />
          </label>
          <label>Пароль
            <input name="password" type="password" autocomplete="${registering ? 'new-password' : 'current-password'}" minlength="${registering ? '8' : '1'}" required />
          </label>
          <button class="primary" type="submit">${registering ? 'Зарегистрироваться и подтвердить email' : 'Войти безопасно'}</button>
        </form>
        <button id="auth-mode-toggle" class="quiet" type="button">${registering ? 'Уже зарегистрированы? Войти' : 'Создать Auth-аккаунт'}</button>
        ${registering ? '' : '<button id="forgot-password" class="quiet" type="button">Забыли пароль?</button>'}
        <p class="login-foot">Вход проверяется по роли из Supabase DB. Регистрация не выдаёт роль. Для подтверждения email URL возврата должен быть в Supabase Redirect URLs.</p>
      </section>
    </main>
    <div id="toast" class="toast"></div>`;
  document.querySelector('#login-form').addEventListener('submit', registering ? registerAccount : login);
  document.querySelector('#auth-mode-toggle').addEventListener('click', () => renderLogin('', registering ? 'login' : 'signup'));
  document.querySelector('#forgot-password')?.addEventListener('click', () => renderPasswordReset());
}

function renderPasswordReset(message = '') {
  app.innerHTML = `<main class="login-wrap"><section class="login-card">
    <div class="brand-mark">R</div><p class="eyebrow">ACCOUNT RECOVERY</p><h1>Сброс пароля</h1>
    ${message ? `<div class="notice">${esc(message)}</div>` : ''}
    <form id="reset-request-form" class="stack">
      <label>Supabase Project URL<input name="url" type="url" value="${esc(sessionStorage.getItem('ritm_url') || PROJECT_URL)}" required /></label>
      <label>Publishable / anon key<input name="key" type="password" autocomplete="off" value="${esc(sessionStorage.getItem('ritm_key') || '')}" required /></label>
      <label>Email<input name="email" type="email" autocomplete="email" required /></label>
      <button class="primary" type="submit">Отправить ссылку сброса</button>
    </form>
    <button id="back-to-login" class="quiet" type="button">Вернуться ко входу</button>
    <p class="login-foot">Ссылка вернёт на production URL панели из Supabase Redirect allow-list.</p>
    </section></main><div id="toast" class="toast"></div>`;
  document.querySelector('#back-to-login').addEventListener('click', () => renderLogin());
  document.querySelector('#reset-request-form').addEventListener('submit', async (event) => {
    event.preventDefault();
    const form = event.currentTarget;
    const submit = form.querySelector('button[type="submit"]');
    submit.disabled = true;
    try {
      await createDb(valueOf(form, 'url'), valueOf(form, 'key'));
      const { error } = await db.auth.resetPasswordForEmail(valueOf(form, 'email'), { redirectTo: panelRedirectUrl() });
      if (error) throw error;
      renderLogin('Если email зарегистрирован, на него отправлена ссылка восстановления.');
    } catch (error) {
      renderPasswordReset(error.message || 'Не удалось отправить письмо восстановления.');
    }
  });
}

function renderPasswordChange() {
  app.innerHTML = `<main class="login-wrap"><section class="login-card">
    <div class="brand-mark">R</div><p class="eyebrow">ACCOUNT RECOVERY</p><h1>Новый пароль</h1>
    <p class="muted">Ссылка восстановления подтверждена Supabase Auth. Задайте новый пароль.</p>
    <form id="password-change-form" class="stack">
      <label>Новый пароль<input name="password" type="password" autocomplete="new-password" minlength="8" required /></label>
      <button class="primary" type="submit">Сохранить пароль</button>
    </form></section></main><div id="toast" class="toast"></div>`;
  document.querySelector('#password-change-form').addEventListener('submit', async (event) => {
    event.preventDefault();
    const password = valueOf(event.currentTarget, 'password');
    const { error } = await db.auth.updateUser({ password });
    if (error) return toast(error.message, true);
    await db.auth.signOut();
    window.history.replaceState({}, document.title, window.location.pathname);
    renderLogin('Пароль изменён. Теперь войдите с новым паролем.');
  });
}

async function createDb(url, key) {
  if (isSecretKey(key)) throw new Error('Введён secret/service_role key. Панель принимает только publishable/anon key.');
  db = createClient(url, key, { auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true } });
  recoverySession = false;
  db.auth.onAuthStateChange((event) => { if (event === 'PASSWORD_RECOVERY') recoverySession = true; });
  sessionStorage.setItem('ritm_url', url);
  sessionStorage.setItem('ritm_key', key);
}

async function isAdmin(user) {
  const { data, error } = await db.from('user_roles')
    .select('role,is_active')
    .eq('user_id', user.id)
    .eq('role', 'admin')
    .eq('is_active', true)
    .maybeSingle();
  if (error) throw error;
  return Boolean(data);
}

async function login(event) {
  event.preventDefault();
  const form = event.currentTarget;
  const url = valueOf(form, 'url');
  const key = valueOf(form, 'key');
  const email = valueOf(form, 'email');
  const password = valueOf(form, 'password');
  const submit = form.querySelector('button[type="submit"]');
  submit.disabled = true;
  submit.textContent = 'Подключение…';
  try {
    await createDb(url, key);
    const { data, error } = await db.auth.signInWithPassword({ email, password });
    if (error) throw error;
    if (!await isAdmin(data.user)) {
      await db.auth.signOut();
      throw new Error('У аккаунта нет активной роли admin. Нельзя повысить роль из браузера.');
    }
    adminUser = data.user;
    renderShell();
    await loadTab('overview');
  } catch (error) {
    renderLogin(error.message || 'Не удалось войти. Проверь URL, ключ и учётные данные.');
  }
}

async function registerAccount(event) {
  event.preventDefault();
  const form = event.currentTarget;
  const url = valueOf(form, 'url');
  const key = valueOf(form, 'key');
  const email = valueOf(form, 'email');
  const password = valueOf(form, 'password');
  const submit = form.querySelector('button[type="submit"]');
  submit.disabled = true;
  submit.textContent = 'Отправка…';
  try {
    await createDb(url, key);
    const { data, error } = await db.auth.signUp({
      email,
      password,
      options: { emailRedirectTo: panelRedirectUrl() },
    });
    if (error) throw error;
    if (data.session) await db.auth.signOut();
    renderLogin('Если адрес можно зарегистрировать, Supabase отправит письмо подтверждения. После подтверждения роль admin всё равно выдаётся отдельно доверенной серверной процедурой.', 'login');
  } catch (error) {
    renderLogin(error.message || 'Регистрация не удалась. Проверьте настройки проекта и Redirect URLs.', 'signup');
  }
}

function renderShell() {
  app.innerHTML = `
    <div class="admin-shell">
      <aside class="sidebar">
        <div class="side-brand"><div class="brand-mark small">R</div><div><b>RITM</b><small>ADMIN</small></div></div>
        <nav>
          <button data-tab="overview" class="nav-item active">Обзор</button>
          <button data-tab="announcements" class="nav-item">Объявления</button>
          <button data-tab="news" class="nav-item">Новости</button>
          <button data-tab="remote" class="nav-item">Remote Config</button>
          <button data-tab="versions" class="nav-item">Версии</button>
          <button data-tab="users" class="nav-item">Пользователи</button>
          <button data-tab="roles" class="nav-item">Роли</button>
          <button data-tab="notifications" class="nav-item">Уведомления</button>
        </nav>
        <div class="side-bottom">
          <div class="user-chip"><span class="online-dot"></span><span>${esc(adminUser?.email || '')}</span></div>
          <button id="signout" class="quiet">Выйти</button>
        </div>
      </aside>
      <main class="main-area">
        <header class="topbar"><div><p class="eyebrow">RITM PLATFORM</p><h2 id="page-title">Обзор</h2></div><span class="secure-badge">● ADMIN VERIFIED</span></header>
        <div id="content" class="content-area"><div class="loading">Загружаю панель…</div></div>
      </main>
    </div>
    <div id="toast" class="toast"></div>`;
  document.querySelectorAll('[data-tab]').forEach((button) => button.addEventListener('click', () => loadTab(button.dataset.tab)));
  document.querySelector('#signout').addEventListener('click', async () => {
    await db.auth.signOut();
    adminUser = null;
    renderLogin();
  });
}

const titles = {
  overview: 'Обзор', announcements: 'Объявления', news: 'Новости', remote: 'Remote Config',
  versions: 'Версии приложений', users: 'Пользователи', roles: 'Роли доступа', notifications: 'Уведомления'
};

async function loadTab(tab) {
  activeTab = tab;
  document.querySelectorAll('[data-tab]').forEach((button) => button.classList.toggle('active', button.dataset.tab === tab));
  document.querySelector('#page-title').textContent = titles[tab] || titles.overview;
  const content = document.querySelector('#content');
  content.innerHTML = '<div class="loading">Загружаю данные…</div>';
  try {
    const renderers = {
      overview: renderOverview, announcements: renderAnnouncements, news: renderNews,
      remote: renderRemoteConfig, versions: renderVersions, users: renderUsers,
      roles: renderRoles, notifications: renderNotifications
    };
    content.innerHTML = await renderers[tab]();
    bindTab(tab);
  } catch (error) {
    content.innerHTML = `<div class="notice error-box">${esc(error.message || 'Не удалось загрузить данные')}</div>`;
  }
}

function statsCard(label, value, note) {
  return `<article class="stat-card"><p>${esc(label)}</p><strong>${esc(value ?? 0)}</strong><small>${esc(note)}</small></article>`;
}

async function renderOverview() {
  const { data, error } = await db.rpc('get_ritm_admin_stats');
  if (error) throw error;
  const stats = data || {};
  const platforms = Object.entries(stats.sessions_by_platform_30d || {}).map(([k, v]) => `${k}: ${v}`).join(' · ') || 'Пока нет событий';
  const versions = Object.entries(stats.app_versions_30d || {}).map(([k, v]) => `${k}: ${v}`).join(' · ') || 'Нет данных о версиях';
  return `<section class="stats-grid">
    ${statsCard('Всего аккаунтов', stats.total_users, 'Профили Supabase Auth')}
    ${statsCard('Новые за 7 дней', stats.new_registrations_7d, 'Регистрации')}
    ${statsCard('Активные за 30 дней', stats.active_users_30d, 'По last_active_at')}
    ${statsCard('Входы за 30 дней', stats.login_events_30d, 'Записи пользовательской активности')}
  </section>
  <section class="panel-card"><div class="panel-heading"><div><p class="eyebrow">USAGE</p><h3>Платформы и версии</h3></div><button class="secondary" data-refresh>Обновить</button></div>
    <p class="muted">${esc(platforms)}</p><p class="muted">${esc(versions)}</p>
    <div class="notice">Статистика версий появится после подключения клиентов к RPC <code>register_current_session_v2</code>.</div>
  </section>`;
}

function table(headers, rows, empty = 'Записей пока нет') {
  if (!rows.length) return `<div class="empty-state">${esc(empty)}</div>`;
  return `<div class="table-wrap"><table><thead><tr>${headers.map((h) => `<th>${esc(h)}</th>`).join('')}</tr></thead><tbody>${rows.join('')}</tbody></table></div>`;
}

const editableContent = { announcements: new Map(), news_posts: new Map() };
const dateInputValue = (value) => value ? new Date(value).toISOString().slice(0, 16) : '';
const contentEditDialog = () => '<dialog id="content-edit-dialog"><form id="content-edit-form" class="stack"></form></dialog>';

function editContentForm(kind, item) {
  const audience = item.target_audience?.[0] || 'all';
  const audienceOptions = [['all', 'Android + Web'], ['android', 'Android'], ['web', 'Web']]
    .map(([value, label]) => `<option value="${value}" ${audience === value ? 'selected' : ''}>${label}</option>`).join('');
  const fields = kind === 'announcements'
    ? `<label>Сообщение<textarea name="message" rows="4" required>${esc(item.message)}</textarea></label>
       <label>Тип<select name="type">${['news','upcoming_update','release','maintenance','important','event'].map((value) => `<option ${item.type === value ? 'selected' : ''}>${value}</option>`).join('')}</select></label>
       <label>Начало показа<input name="start_at" type="datetime-local" value="${dateInputValue(item.start_at)}" required /></label>
       <label>Окончание показа<input name="end_at" type="datetime-local" value="${dateInputValue(item.end_at)}" /></label>
       <label class="check-label"><input name="is_active" type="checkbox" ${item.is_active ? 'checked' : ''} /> Показывать</label>`
    : `<label>Описание<textarea name="description" rows="5" required>${esc(item.description)}</textarea></label>
       <label>Версия<input name="version" value="${esc(item.version || '')}" /></label>
       <label>Ссылка на обновление<input name="download_url" type="url" value="${esc(item.download_url || '')}" /></label>
       <label>Дата публикации<input name="published_at" type="datetime-local" value="${dateInputValue(item.published_at)}" required /></label>
       <label>Статус<select name="publication_status">${['draft','scheduled','published'].map((value) => `<option ${item.publication_status === value ? 'selected' : ''}>${value}</option>`).join('')}</select></label>`;
  return `<input type="hidden" name="id" value="${esc(item.id)}" />
    <input type="hidden" name="kind" value="${kind}" />
    <h3>Редактировать ${kind === 'announcements' ? 'объявление' : 'новость'}</h3>
    <label>Заголовок<input name="title" maxlength="200" value="${esc(item.title)}" required /></label>
    ${fields}
    <label>URL изображения<input name="image_url" type="url" value="${esc(item.image_url || '')}" /></label>
    <label>Аудитория<select name="target_audience">${audienceOptions}</select></label>
    <div class="form-actions"><button class="secondary" type="button" data-close-edit>Отмена</button><button class="primary" type="submit">Сохранить изменения</button></div>`;
}

async function renderAnnouncements() {
  const { data, error } = await db.from('announcements').select('*').order('created_at', { ascending: false }).limit(100);
  if (error) throw error;
  editableContent.announcements = new Map((data || []).map((item) => [item.id, item]));
  const rows = (data || []).map((item) => `<tr><td><b>${esc(item.title)}</b><small>${esc(item.type)}</small></td><td>${esc(item.is_active ? 'Активно' : 'Выключено')}</td><td>${esc(item.target_audience.join(', '))}</td><td>${prettyDate(item.start_at)}</td><td><button class="secondary small-btn" data-edit-content="announcements" data-id="${esc(item.id)}">Изменить</button> <button class="danger small-btn" data-delete="announcements" data-id="${esc(item.id)}">Удалить</button></td></tr>`);
  return `<section class="panel-card"><div class="panel-heading"><div><p class="eyebrow">CONTENT</p><h3>Новое объявление</h3></div></div>
    <form id="announcement-form" class="form-grid">
      <label>Заголовок<input name="title" maxlength="200" required /></label>
      <label>Тип<select name="type"><option value="news">Новости</option><option value="upcoming_update">Скоро обновление</option><option value="release">Вышло обновление</option><option value="maintenance">Технические работы</option><option value="important">Важное объявление</option><option value="event">Акции и события</option></select></label>
      <label class="span-2">Сообщение<textarea name="message" rows="3" required></textarea></label>
      <label>URL изображения<input name="image_url" type="url" placeholder="https://…" /></label>
      <label>Для платформ<select name="target_audience"><option value="all">Android + Web</option><option value="android">Android</option><option value="web">Web</option></select></label>
      <label>Начало показа<input name="start_at" type="datetime-local" /></label>
      <label>Окончание показа<input name="end_at" type="datetime-local" /></label>
      <label class="check-label"><input name="is_active" type="checkbox" checked /> Показывать</label>
      <button class="primary" type="submit">Опубликовать объявление</button>
    </form></section>
    <section class="panel-card"><div class="panel-heading"><h3>Все объявления</h3></div>${table(['Объявление', 'Статус', 'Аудитория', 'Начало', ''], rows)}</section>${contentEditDialog()}`;
}

async function renderNews() {
  const { data, error } = await db.from('news_posts').select('*').order('created_at', { ascending: false }).limit(100);
  if (error) throw error;
  editableContent.news_posts = new Map((data || []).map((item) => [item.id, item]));
  const rows = (data || []).map((item) => `<tr><td><b>${esc(item.title)}</b><small>${esc(item.version || 'Без версии')}</small></td><td>${esc(item.publication_status)}</td><td>${prettyDate(item.published_at)}</td><td>${esc(item.target_audience.join(', '))}</td><td><button class="secondary small-btn" data-edit-content="news_posts" data-id="${esc(item.id)}">Изменить</button> <button class="danger small-btn" data-delete="news_posts" data-id="${esc(item.id)}">Удалить</button></td></tr>`);
  return `<section class="panel-card"><div class="panel-heading"><div><p class="eyebrow">PUBLISHING</p><h3>Новая публикация</h3></div></div>
    <form id="news-form" class="form-grid">
      <label>Заголовок<input name="title" maxlength="200" required /></label>
      <label>Статус<select name="publication_status"><option value="draft">Черновик</option><option value="scheduled">Запланировано</option><option value="published">Опубликовано</option></select></label>
      <label class="span-2">Описание<textarea name="description" rows="4" required></textarea></label>
      <label>Версия<input name="version" placeholder="3.9.54" /></label>
      <label>Ссылка на обновление<input name="download_url" type="url" placeholder="https://…" /></label>
      <label>Изображение URL<input name="image_url" type="url" placeholder="https://…" /></label>
      <label>Дата публикации<input name="published_at" type="datetime-local" required /></label>
      <label>Для платформ<select name="target_audience"><option value="all">Android + Web</option><option value="android">Android</option><option value="web">Web</option></select></label>
      <button class="primary" type="submit">Сохранить публикацию</button>
    </form></section>
    <section class="panel-card"><div class="panel-heading"><h3>Публикации</h3></div>${table(['Публикация', 'Статус', 'Дата', 'Аудитория', ''], rows)}</section>${contentEditDialog()}`;
}

async function renderRemoteConfig() {
  const { data, error } = await db.from('remote_config').select('*').order('config_key');
  if (error) throw error;
  const rows = (data || []).map((item) => `<tr><td><code>${esc(item.config_key)}</code><small>${esc(item.description)}</small></td><td><code>${esc(JSON.stringify(item.value))}</code></td><td>${esc(item.platform)}</td><td>${esc(item.enabled ? 'Включено' : 'Выключено')}</td><td><button class="secondary small-btn" data-toggle-config="${esc(item.config_key)}" data-enabled="${esc(item.enabled)}">Переключить</button> <button class="danger small-btn" data-delete="remote_config" data-column="config_key" data-id="${esc(item.config_key)}">Удалить</button></td></tr>`);
  return `<section class="panel-card"><div class="panel-heading"><div><p class="eyebrow">LIVE SETTINGS</p><h3>Добавить / обновить параметр</h3></div></div>
    <form id="config-form" class="form-grid">
      <label>Ключ<input name="config_key" pattern="[a-z][a-z0-9_.-]{1,99}" placeholder="feature.new_screen" required /></label>
      <label>Платформа<select name="platform"><option value="all">Все</option><option value="android">Android</option><option value="web">Web</option></select></label>
      <label class="span-2">JSON-значение<textarea name="value" rows="3" required>{"enabled": true}</textarea></label>
      <label class="span-2">Описание<input name="description" maxlength="500" /></label>
      <label class="check-label"><input name="enabled" type="checkbox" checked /> Активен</label>
      <button class="primary" type="submit">Сохранить параметр</button>
    </form></section>
    <section class="panel-card"><div class="panel-heading"><h3>Remote Config</h3></div>${table(['Ключ', 'Значение', 'Платформа', 'Состояние', ''], rows)}</section>`;
}

async function renderVersions() {
  const { data, error } = await db.from('app_releases').select('*').order('published_at', { ascending: false }).limit(100);
  if (error) throw error;
  const rows = (data || []).map((item) => `<tr><td><b>${esc(item.version)}</b><small>${esc(item.platform)} · code ${esc(item.version_code)}</small></td><td>${esc(item.publication_status)}${item.is_latest ? ' · latest' : ''}</td><td>${esc(item.minimum_supported_version_code)}</td><td>${prettyDate(item.published_at)}</td><td><button class="danger small-btn" data-delete="app_releases" data-id="${esc(item.id)}">Удалить</button></td></tr>`);
  return `<section class="panel-card"><div class="panel-heading"><div><p class="eyebrow">RELEASE MANAGEMENT</p><h3>Новая версия</h3></div></div>
    <form id="version-form" class="form-grid">
      <label>Платформа<select name="platform"><option value="android">Android</option><option value="web">Web</option></select></label>
      <label>Версия<input name="version" placeholder="3.9.54" required /></label>
      <label>versionCode / build<input name="version_code" type="number" min="0" required /></label>
      <label>Минимальный код версии<input name="minimum_supported_version_code" type="number" min="0" value="0" required /></label>
      <label class="span-2">Ссылка на APK / релиз<input name="download_url" type="url" required /></label>
      <label class="span-2">SHA-256 (64 lowercase hex)<input name="sha256" pattern="[a-f0-9]{64}" required /></label>
      <label class="span-2">Что нового — по одному пункту<textarea name="release_notes" rows="3"></textarea></label>
      <label>Публикация<input name="published_at" type="datetime-local" required /></label>
      <label>Статус<select name="publication_status"><option value="draft">Черновик</option><option value="scheduled">Запланировано</option><option value="published">Опубликовано</option></select></label>
      <label class="check-label"><input name="is_mandatory" type="checkbox" /> Обязательное обновление</label>
      <label class="check-label"><input name="is_latest" type="checkbox" /> Отметить latest</label>
      <button class="primary" type="submit">Сохранить версию</button>
    </form></section>
    <section class="panel-card"><div class="panel-heading"><h3>Версии</h3></div>${table(['Версия', 'Публикация', 'Минимум', 'Дата', ''], rows)}</section>`;
}

async function renderUsers() {
  const { data, error } = await db.from('profiles').select('id,email,username,display_name,account_status,created_at,last_active_at').order('created_at', { ascending: false }).limit(200);
  if (error) throw error;
  const rows = (data || []).map((user) => `<tr><td><b>${esc(user.display_name || user.username || 'Без имени')}</b><small>${esc(user.email || '')}</small></td><td><code>${esc(user.id)}</code></td><td><select data-status="${esc(user.id)}"><option value="active" ${user.account_status === 'active' ? 'selected' : ''}>active</option><option value="suspended" ${user.account_status === 'suspended' ? 'selected' : ''}>suspended</option><option value="disabled" ${user.account_status === 'disabled' ? 'selected' : ''}>disabled</option></select></td><td>${prettyDate(user.created_at)}</td><td>${prettyDate(user.last_active_at)}</td></tr>`);
  return `<section class="panel-card"><div class="panel-heading"><div><p class="eyebrow">ACCOUNT MANAGEMENT</p><h3>Пользователи</h3></div><span class="muted">Показано до 200 записей</span></div>${table(['Профиль', 'Auth UUID', 'Статус', 'Регистрация', 'Активность'], rows)}</section>`;
}

async function renderRoles() {
  const [{ data: users, error: userError }, { data: roles, error: roleError }] = await Promise.all([
    db.from('profiles').select('id,email,display_name,username').order('created_at', { ascending: false }).limit(500),
    db.from('user_roles').select('user_id,role,is_active,created_at').order('created_at', { ascending: false })
  ]);
  if (userError) throw userError;
  if (roleError) throw roleError;
  const options = (users || []).map((u) => `<option value="${esc(u.id)}">${esc(u.email || u.display_name || u.username || u.id)} · ${esc(u.id.slice(0, 8))}</option>`).join('');
  const userMap = new Map((users || []).map((u) => [u.id, u.email || u.display_name || u.username || u.id]));
  const rows = (roles || []).map((r) => `<tr><td>${esc(userMap.get(r.user_id) || r.user_id)}</td><td>${esc(r.role)}</td><td>${esc(r.is_active ? 'Активна' : 'Выключена')}</td><td>${prettyDate(r.created_at)}</td></tr>`);
  return `<section class="panel-card"><div class="panel-heading"><div><p class="eyebrow">AUTHORIZATION</p><h3>Назначение роли</h3></div></div>
    <div class="notice">Первого администратора нельзя назначить через эту панель. После подтверждённой регистрации владельца вызовите защищённую bootstrap-функцию с серверной стороны или назначьте роль в Supabase SQL Editor.</div>
    <form id="role-form" class="form-grid">
      <label class="span-2">Пользователь<select name="user_id" required><option value="">Выбрать пользователя…</option>${options}</select></label>
      <label>Роль<select name="role"><option>admin</option><option>editor</option><option>moderator</option><option>support</option></select></label>
      <label>Действие<select name="is_active"><option value="true">Активировать</option><option value="false">Деактивировать</option></select></label>
      <button class="primary" type="submit">Сохранить роль</button>
    </form></section>
    <section class="panel-card"><div class="panel-heading"><h3>Роли</h3></div>${table(['Пользователь', 'Роль', 'Статус', 'Создана'], rows)}</section>`;
}

async function renderNotifications() {
  const [{ data: users, error: userError }, { data: notices, error: noticesError }] = await Promise.all([
    db.from('profiles').select('id,email,display_name,username').order('created_at', { ascending: false }).limit(500),
    db.from('notifications').select('id,user_id,title,body,read_at,created_at').order('created_at', { ascending: false }).limit(100)
  ]);
  if (userError) throw userError;
  if (noticesError) throw noticesError;
  const userOptions = (users || []).map((u) => `<option value="${esc(u.id)}">${esc(u.email || u.display_name || u.username || u.id)} · ${esc(u.id.slice(0, 8))}</option>`).join('');
  const userMap = new Map((users || []).map((u) => [u.id, u.email || u.display_name || u.username || u.id]));
  const rows = (notices || []).map((n) => `<tr><td><b>${esc(n.title)}</b><small>${esc(userMap.get(n.user_id) || n.user_id)}</small></td><td>${esc(n.read_at ? 'Прочитано' : 'Новое')}</td><td>${prettyDate(n.created_at)}</td><td><button class="danger small-btn" data-delete-notice="${esc(n.id)}">Удалить</button></td></tr>`);
  return `<section class="panel-card"><div class="panel-heading"><div><p class="eyebrow">INBOX</p><h3>Новое уведомление</h3></div></div>
    <form id="notification-form" class="form-grid">
      <label class="span-2">Получатель<select name="user_id" required><option value="">Выбрать пользователя…</option>${userOptions}</select></label>
      <label>Заголовок<input name="title" maxlength="200" required /></label>
      <label>Сообщение<input name="body" maxlength="10000" /></label>
      <button class="primary" type="submit">Отправить в приложение</button>
    </form></section>
    <section class="panel-card"><div class="panel-heading"><h3>Последние уведомления</h3></div>${table(['Уведомление', 'Статус', 'Создано', ''], rows)}</section>`;
}

function toIso(value) { return value ? new Date(value).toISOString() : null; }
function readAudience(form) { return [valueOf(form, 'target_audience') || 'all']; }

function bindTab(tab) {
  document.querySelector('[data-refresh]')?.addEventListener('click', () => loadTab(activeTab));
  document.querySelector('#announcement-form')?.addEventListener('submit', async (event) => {
    event.preventDefault(); const form = event.currentTarget;
    const row = {
      title: valueOf(form, 'title'), message: valueOf(form, 'message'), type: valueOf(form, 'type'),
      image_url: valueOf(form, 'image_url') || null, is_active: form.elements.is_active.checked,
      target_audience: readAudience(form), start_at: toIso(valueOf(form, 'start_at')) || new Date().toISOString(),
      end_at: toIso(valueOf(form, 'end_at')), created_by: adminUser.id
    };
    const { error } = await db.from('announcements').insert(row);
    if (error) return toast(error.message, true);
    toast('Объявление сохранено'); loadTab(tab);
  });
  document.querySelector('#news-form')?.addEventListener('submit', async (event) => {
    event.preventDefault(); const form = event.currentTarget;
    const row = {
      title: valueOf(form, 'title'), description: valueOf(form, 'description'),
      publication_status: valueOf(form, 'publication_status'), published_at: toIso(valueOf(form, 'published_at')),
      version: valueOf(form, 'version') || null, download_url: valueOf(form, 'download_url') || null,
      image_url: valueOf(form, 'image_url') || null, target_audience: readAudience(form), created_by: adminUser.id
    };
    const { error } = await db.from('news_posts').insert(row);
    if (error) return toast(error.message, true);
    toast('Публикация сохранена'); loadTab(tab);
  });
  document.querySelector('#config-form')?.addEventListener('submit', async (event) => {
    event.preventDefault(); const form = event.currentTarget; let value;
    try { value = JSON.parse(valueOf(form, 'value')); } catch { return toast('Значение должно быть корректным JSON', true); }
    const row = { config_key: valueOf(form, 'config_key'), value, description: valueOf(form, 'description'), platform: valueOf(form, 'platform'), enabled: form.elements.enabled.checked, updated_by: adminUser.id };
    const { error } = await db.from('remote_config').upsert(row, { onConflict: 'config_key' });
    if (error) return toast(error.message, true);
    toast('Remote Config сохранён'); loadTab(tab);
  });
  document.querySelector('#version-form')?.addEventListener('submit', async (event) => {
    event.preventDefault(); const form = event.currentTarget;
    const platform = valueOf(form, 'platform');
    const latest = form.elements.is_latest.checked;
    const url = valueOf(form, 'download_url');
    if (latest) {
      const { error: clearError } = await db.from('app_releases').update({ is_latest: false }).eq('platform', platform);
      if (clearError) return toast(clearError.message, true);
    }
    const row = {
      platform, version: valueOf(form, 'version'), version_code: Number(valueOf(form, 'version_code')),
      minimum_supported_version_code: Number(valueOf(form, 'minimum_supported_version_code')),
      download_url: url, apk_url: url, sha256: valueOf(form, 'sha256'),
      release_notes: valueOf(form, 'release_notes').split('\n').map((x) => x.trim()).filter(Boolean),
      published_at: toIso(valueOf(form, 'published_at')), publication_status: valueOf(form, 'publication_status'),
      is_mandatory: form.elements.is_mandatory.checked, is_latest: latest, created_by: adminUser.id
    };
    const { error } = await db.from('app_releases').insert(row);
    if (error) return toast(error.message, true);
    toast('Версия сохранена'); loadTab(tab);
  });
  document.querySelectorAll('[data-delete]').forEach((button) => button.addEventListener('click', async () => {
    if (!confirm('Удалить запись?')) return;
    const { error } = await db.from(button.dataset.delete).delete().eq(button.dataset.column || 'id', button.dataset.id);
    if (error) return toast(error.message, true);
    toast('Запись удалена'); loadTab(tab);
  }));
  document.querySelectorAll('[data-edit-content]').forEach((button) => button.addEventListener('click', () => {
    const kind = button.dataset.editContent;
    const item = editableContent[kind]?.get(button.dataset.id);
    const dialog = document.querySelector('#content-edit-dialog');
    const form = document.querySelector('#content-edit-form');
    if (!item || !dialog || !form) return toast('Не удалось загрузить запись для редактирования', true);
    form.innerHTML = editContentForm(kind, item);
    dialog.showModal();
    form.querySelector('[data-close-edit]').addEventListener('click', () => dialog.close());
    form.addEventListener('submit', async (event) => {
      event.preventDefault();
      const edited = {
        title: valueOf(form, 'title'),
        image_url: valueOf(form, 'image_url') || null,
        target_audience: [valueOf(form, 'target_audience') || 'all'],
      };
      if (kind === 'announcements') Object.assign(edited, {
        message: valueOf(form, 'message'), type: valueOf(form, 'type'),
        is_active: form.elements.is_active.checked,
        start_at: toIso(valueOf(form, 'start_at')),
        end_at: toIso(valueOf(form, 'end_at')),
      });
      else Object.assign(edited, {
        description: valueOf(form, 'description'),
        version: valueOf(form, 'version') || null,
        download_url: valueOf(form, 'download_url') || null,
        published_at: toIso(valueOf(form, 'published_at')),
        publication_status: valueOf(form, 'publication_status'),
      });
      const { error } = await db.from(kind).update(edited).eq('id', valueOf(form, 'id'));
      if (error) return toast(error.message, true);
      dialog.close();
      toast('Изменения сохранены');
      loadTab(tab);
    });
  }));
  document.querySelectorAll('[data-toggle-config]').forEach((button) => button.addEventListener('click', async () => {
    const { error } = await db.from('remote_config').update({ enabled: button.dataset.enabled !== 'true', updated_by: adminUser.id }).eq('config_key', button.dataset.toggleConfig);
    if (error) return toast(error.message, true);
    toast('Параметр переключён'); loadTab(tab);
  }));
  document.querySelectorAll('[data-status]').forEach((select) => select.addEventListener('change', async () => {
    const { error } = await db.functions.invoke('ritm-admin-user-management', {
      body: { user_id: select.dataset.status, status: select.value }
    });
    if (error) { toast(error.message, true); loadTab(tab); return; }
    toast('Статус аккаунта и Auth изменён');
  }));
  document.querySelector('#role-form')?.addEventListener('submit', async (event) => {
    event.preventDefault(); const form = event.currentTarget;
    const { error } = await db.rpc('ritm_set_user_role', {
      p_user_id: valueOf(form, 'user_id'), p_role: valueOf(form, 'role'), p_is_active: valueOf(form, 'is_active') === 'true'
    });
    if (error) return toast(error.message, true);
    toast('Роль сохранена'); loadTab(tab);
  });
  document.querySelector('#notification-form')?.addEventListener('submit', async (event) => {
    event.preventDefault(); const form = event.currentTarget;
    const { error } = await db.rpc('admin_create_notification', {
      p_user_id: valueOf(form, 'user_id'), p_title: valueOf(form, 'title'), p_body: valueOf(form, 'body'), p_data: {}
    });
    if (error) return toast(error.message, true);
    toast('Уведомление создано'); loadTab(tab);
  });
  document.querySelectorAll('[data-delete-notice]').forEach((button) => button.addEventListener('click', async () => {
    if (!confirm('Удалить уведомление?')) return;
    const { error } = await db.rpc('admin_delete_notification', { p_id: button.dataset.deleteNotice });
    if (error) return toast(error.message, true);
    toast('Уведомление удалено'); loadTab(tab);
  }));
}

function renderRecoveryConnect(message = '') {
  app.innerHTML = `<main class="login-wrap"><section class="login-card">
    <div class="brand-mark">R</div><p class="eyebrow">ACCOUNT RECOVERY</p><h1>Подключение проекта</h1>
    <p class="muted">Введите URL проекта и только publishable/anon key, чтобы завершить восстановление. Secret/service_role key не подходит.</p>
    ${message ? `<div class="notice">${esc(message)}</div>` : ''}
    <form id="recovery-connect-form" class="stack">
      <label>Supabase Project URL<input name="url" type="url" value="${esc(PROJECT_URL)}" required /></label>
      <label>Publishable / anon key<input name="key" type="password" autocomplete="off" required /></label>
      <button class="primary" type="submit">Продолжить восстановление</button>
    </form></section></main><div id="toast" class="toast"></div>`;
  document.querySelector('#recovery-connect-form').addEventListener('submit', async (event) => {
    event.preventDefault();
    const form = event.currentTarget;
    try {
      await createDb(valueOf(form, 'url'), valueOf(form, 'key'));
      const { data: { session }, error } = await db.auth.getSession();
      if (error || !session) throw error || new Error('Ссылка восстановления недействительна или истекла.');
      renderPasswordChange();
    } catch (error) {
      renderRecoveryConnect(error.message || 'Не удалось проверить ссылку восстановления.');
    }
  });
}

async function resumeSession() {
  const url = sessionStorage.getItem('ritm_url');
  const key = sessionStorage.getItem('ritm_key');
  const recoveryLink = recoveryFlowRequested();
  if (recoveryLink && (!url || !key || isSecretKey(key))) return renderRecoveryConnect();
  if (!url || !key || isSecretKey(key)) return renderLogin();
  try {
    await createDb(url, key);
    const { data: { session }, error } = await db.auth.getSession();
    if (recoveryLink || recoverySession) {
      if (error || !session) return renderLogin('Ссылка восстановления недействительна или истекла. Запросите новую.');
      return renderPasswordChange();
    }
    if (error || !session) return renderLogin();
    const { data: { user } } = await db.auth.getUser();
    if (!user || !await isAdmin(user)) {
      await db.auth.signOut();
      return renderLogin('У этой учётной записи больше нет активной роли администратора.');
    }
    adminUser = user;
    renderShell();
    await loadTab('overview');
  } catch {
    renderLogin('Сессия завершена. Войдите снова.');
  }
}

resumeSession();
