-- Bias is free while purchasing is disabled: every account starts on Basic,
-- which keeps real obfuscation quotas and character limits in place.
alter table public.profiles alter column plan set default 'basic';

-- Existing accounts migrate off the old default free tier.
update public.profiles set plan = 'basic' where plan = 'free';
