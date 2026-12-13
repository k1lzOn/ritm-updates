-- Audience/platform selection is display metadata, not an access boundary: the content is public.
-- Return public rows to clients; Android/Web clients filter target_audience/platform locally.
drop policy if exists ritm_announcements_public_read on public.announcements;
create policy ritm_announcements_public_read on public.announcements
for select to anon, authenticated using (
  is_active and start_at <= now() and (end_at is null or end_at > now())
  and ((select auth.uid()) is null or public.ritm_account_is_active())
);

drop policy if exists ritm_news_public_read on public.news_posts;
create policy ritm_news_public_read on public.news_posts
for select to anon, authenticated using (
  publication_status in ('published', 'scheduled') and published_at <= now()
  and ((select auth.uid()) is null or public.ritm_account_is_active())
);

drop policy if exists ritm_remote_config_public_read on public.remote_config;
create policy ritm_remote_config_public_read on public.remote_config
for select to anon, authenticated using (
  enabled and ((select auth.uid()) is null or public.ritm_account_is_active())
);
