-- Security hardening: clients must not be able to mutate plan/limits/usage.
-- The server (edge function / security-definer RPCs / admin) is the only writer.

-- 1) Authenticated users can no longer UPDATE their own profiles/usage
--    (this blocked editing plan, extra_obfuscations, and request_count).
revoke update on public.profiles from authenticated;
revoke update on public.usage from authenticated;

drop policy if exists "profiles_update_own" on public.profiles;
drop policy if exists "usage_update_own" on public.usage;

-- 2) buy_topup no longer trusts client price_cents — it derives the token
--    price from the caller's plan server-side. The client only sends tokens.
drop function if exists public.buy_topup(int, int);

create or replace function public.buy_topup(tokens int)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  user_plan text;
  token_price int;
begin
  if tokens <= 0 or tokens > 100 then
    raise exception 'Invalid token amount';
  end if;
  select plan into user_plan from public.profiles where user_id = auth.uid();
  token_price := case user_plan
    when 'free' then 60
    when 'basic' then 30
    when 'plus' then 15
    else 0 -- admin / unknown
  end;
  insert into public.topups (user_id, tokens, price_cents)
  values (auth.uid(), tokens, tokens * token_price);
  update public.profiles
    set extra_obfuscations = extra_obfuscations + tokens
    where user_id = auth.uid();
end;
$$;

grant execute on function public.buy_topup(int) to authenticated;
