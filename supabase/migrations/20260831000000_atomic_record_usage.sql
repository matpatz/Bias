-- Atomic usage recording to eliminate TOCTOU race conditions during concurrent requests.
create or replace function public.record_usage(p_user_id uuid, p_usage_date date default current_date)
returns void
language plpgsql
security definer
set search_path = public
as $func$
begin
  insert into public.usage (user_id, usage_date, request_count)
  values (p_user_id, coalesce(p_usage_date, current_date), 1)
  on conflict (user_id, usage_date)
  do update set request_count = public.usage.request_count + 1;
end;
$func$;

-- Only service_role (used by the edge function) should be able to invoke this RPC.
revoke execute on function public.record_usage(uuid, date) from public, anon, authenticated;
grant execute on function public.record_usage(uuid, date) to service_role;
