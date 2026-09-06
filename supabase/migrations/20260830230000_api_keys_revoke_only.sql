-- API key updates are revocations ONLY. The client's only direct UPDATE path
-- is revokeApiKey (sets revoked = true); the old `api_keys_update_own` policy
-- had `using (auth.uid() = user_id)` but NO `with check`, so a user could set
-- revoked = false (un-revoke) or rewrite name/key_hash/key_prefix on their own
-- keys. Key rotation goes through the ownership-checked security-definer RPC
-- (reroll_api_key) and last_used_at via the service-role edge function — both
-- bypass RLS, so they are unaffected by this policy.
drop policy if exists "api_keys_update_own" on public.api_keys;

create policy "api_keys_update_own" on public.api_keys
  for update using (auth.uid() = user_id)
  with check (revoked = true);
