-- Top-up token prices changed: the free tier is now $0.80 per token (basic and
-- plus stay at $0.30 / $0.15). buy_topup derives the price server-side, so it
-- has to be replaced to keep the client-displayed price (PLANS in the edge
-- function) and the recorded charge in sync.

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
    when 'free' then 80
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
