-- Account status is an administrative control; clients must not self-edit it.
revoke update (account_status) on public.profiles from authenticated;
grant update (account_status) on public.profiles to service_role;

-- Keep server-only access explicit for token maintenance jobs.
grant select, insert, update, delete on public.push_tokens to service_role;
