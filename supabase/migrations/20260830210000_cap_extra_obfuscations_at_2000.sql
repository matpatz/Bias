-- Hard cap: no user can ever hold more than 2,000 top-up tokens
-- (profiles.extra_obfuscations). Enforced at the column level so no writer
-- path (RPC, admin, future code) can push a balance above the ceiling.

-- 1) Column-level guarantee (defense-in-depth).
alter table public.profiles drop constraint if exists extra_obfuscations_at_most_2000;
alter table public.profiles
  add constraint extra_obfuscations_at_most_2000
  check (extra_obfuscations >= 0 and extra_obfuscations <= 2000);

-- 2) buy_topup refuses purchases that would exceed the cap with a friendly
--    error (full rollback) rather than overcharging for tokens that can't be
--    held.
create or replace function public.buy_topup(tokens int)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  user_plan text;
  current_balance int;
  token_price int;
begin
  if tokens <= 0 or tokens > 100 then
    raise exception 'Invalid token amount';
  end if;

  select plan, extra_obfuscations into user_plan, current_balance
  from public.profiles
  where user_id = auth.uid();

  if current_balance is null then
    raise exception 'Profile not found';
  end if;

  if current_balance + tokens > 2000 then
    raise exception 'Top-up limit reached: you can hold at most 2000 tokens (currently %, max add %).',
      current_balance, 2000 - current_balance;
  end if;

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
