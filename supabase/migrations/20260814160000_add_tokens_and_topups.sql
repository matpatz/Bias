-- Top-up tokens: buy extra obfuscations for the current month.
alter table public.profiles
  add column extra_obfuscations integer not null default 0;

-- Audit log of top-up purchases.
create table public.topups (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  tokens integer not null check (tokens > 0),
  price_cents integer not null check (price_cents >= 0),
  created_at timestamptz not null default now()
);

alter table public.topups enable row level security;

create policy "topups_select_own" on public.topups
  for select using (auth.uid() = user_id);

grant usage on schema public to anon, authenticated;
grant select on public.topups to authenticated;

-- Server-controlled top-up purchase: records the purchase and atomically
-- credits the account. Clients can't bump extra_obfuscations directly.
create or replace function public.buy_topup(tokens int, price_cents int)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if tokens <= 0 or tokens > 1000 then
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

-- Free users are not allowed to create API keys (server-side enforcement).
drop policy if exists "api_keys_insert_own" on public.api_keys;
create policy "api_keys_insert_own" on public.api_keys
  for insert with check (
    auth.uid() = user_id
    and coalesce((select plan from public.profiles where user_id = auth.uid()), 'free') <> 'free'
  );
