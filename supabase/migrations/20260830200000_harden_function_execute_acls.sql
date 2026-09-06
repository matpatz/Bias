-- Security hardening: lock down EXECUTE on SECURITY DEFINER functions so they
-- are not callable via /rest/v1/rpc by roles that shouldn't use them.

-- buy_topup is an intentional client-facing RPC, but only for signed-in users.
-- Revoke the default PUBLIC grant (which covered anon) and keep authenticated.
revoke execute on function public.buy_topup(int) from public, anon;
grant execute on function public.buy_topup(int) to authenticated;

-- handle_new_user is a trigger function on auth.users (on_auth_user_created).
-- Triggers fire regardless of EXECUTE grants; no direct callers need it.
revoke execute on function public.handle_new_user() from public, anon, authenticated;

-- rls_auto_enable backs the ensure_rls event trigger (ddl_command_end) which
-- auto-enables RLS on new public tables. Event triggers fire without EXECUTE
-- grants, so revoke direct callability while keeping the function.
revoke execute on function public.rls_auto_enable() from public, anon, authenticated;
