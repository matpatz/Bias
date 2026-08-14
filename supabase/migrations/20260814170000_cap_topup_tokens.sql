-- Cap top-up purchases at 100 tokens per transaction.
create or replace function public.buy_topup(tokens int, price_cents int)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if tokens <= 0 or tokens > 100 then
    raise exception 'Invalid token amount';
  end if;
  insert into public.topups (user_id, tokens, price_cents)
  values (auth.uid(), tokens, price_cents);
  update public.profiles
    set extra_obfuscations = extra_obfuscations + tokens
    where user_id = auth.uid();
end;
$$;

grant execute on function public.buy_topup(int, int) to authenticated;
