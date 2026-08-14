-- Add the secret internal "admin" plan to the allowed profile plans.
alter table public.profiles drop constraint if exists profiles_plan_check;
alter table public.profiles
  add constraint profiles_plan_check check (plan in ('free', 'basic', 'plus', 'admin'));
