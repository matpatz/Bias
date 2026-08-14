-- API keys for the Bias Web API (prep — UI is non-functional until enforced server-side)
create table public.api_keys (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  name text not null default 'default',
  key_hash text not null,   -- sha256 hex of the raw key; never store the raw key
  key_prefix text not null, -- display prefix, e.g. "bias_a1b2c3…"
  created_at timestamptz not null default now(),
  last_used_at timestamptz,
  revoked boolean not null default false
);

alter table public.api_keys enable row level security;

create policy "api_keys_select_own" on public.api_keys
  for select using (auth.uid() = user_id);
create policy "api_keys_insert_own" on public.api_keys
  for insert with check (auth.uid() = user_id);
create policy "api_keys_update_own" on public.api_keys
  for update using (auth.uid() = user_id);

grant usage on schema public to anon, authenticated;
grant select, insert, update on public.api_keys to authenticated;
