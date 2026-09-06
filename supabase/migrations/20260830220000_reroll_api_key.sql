-- Reroll (rotate) an API key's secret. The client generates the new raw
-- secret and sends only its SHA-256 hash + display prefix — the edge function
-- compares a Bearer token's SHA-256 against key_hash, so swapping key_hash
-- immediately invalidates the old secret (it can never be recovered).
--
-- Ownership is enforced inside the function (auth.uid() must match user_id)
-- and revoked keys cannot be resurrected. SECURITY DEFINER so the hash write
-- isn't gated on table grants; search_path is pinned to public.
create or replace function public.reroll_api_key(key_id uuid, new_key_hash text, new_key_prefix text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if new_key_hash is null or length(new_key_hash) < 32
     or new_key_prefix is null or length(new_key_prefix) = 0 then
    raise exception 'Invalid key material';
  end if;

  update public.api_keys
    set key_hash = new_key_hash,
        key_prefix = new_key_prefix
    where id = key_id
      and user_id = auth.uid()
      and revoked = false;

  if not found then
    raise exception 'API key not found or already revoked';
  end if;
end;
$$;

-- Client-facing RPC, but only for signed-in users (mirrors buy_topup).
revoke execute on function public.reroll_api_key(uuid, text, text) from public, anon;
grant execute on function public.reroll_api_key(uuid, text, text) to authenticated;
