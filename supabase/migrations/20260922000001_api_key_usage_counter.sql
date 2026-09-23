-- Per-key usage counter, shown in the dashboard next to "last used" so you can
-- tell how much each key is actually used. It is public (client-readable) data:
-- the owner already selects their own keys, so no RLS change is needed, and the
-- counter is only ever written by the service-role edge function.

alter table public.api_keys
  add column if not exists request_count integer not null default 0;

alter table public.api_keys drop constraint if exists api_keys_request_count_nonnegative;
alter table public.api_keys
  add constraint api_keys_request_count_nonnegative check (request_count >= 0);

-- Key authentication used to PATCH last_used_at on its own. Folding the counter
-- into a single security-definer RPC keeps the two in step and makes the bump
-- atomic, so two concurrent requests can no longer lose an increment.
create or replace function public.touch_api_key(p_key_id uuid)
returns void
language sql
security definer
set search_path = public
as $func$
  update public.api_keys
     set last_used_at = now(),
         request_count = request_count + 1
   where id = p_key_id;
$func$;

revoke execute on function public.touch_api_key(uuid) from public, anon, authenticated;
grant execute on function public.touch_api_key(uuid) to service_role;

-- The counter is server-owned: narrow the client's UPDATE grant to the single
-- column it is allowed to write (revokeApiKey sets revoked = true). Without this
-- a user could rewrite their own request_count through PostgREST.
revoke update on public.api_keys from authenticated;
grant update (revoked) on public.api_keys to authenticated;
