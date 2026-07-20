-- Remote config / kill-switch.
--
-- A tiny key→value settings table. Seeds `payments_enabled = true`. When an admin
-- flips it false the client hides paid-join CTAs and shows "Payments temporarily
-- unavailable." Readable by everyone (no secrets); writable only by admins.
--
-- Apply with:  supabase db push   (or paste into the SQL editor)

create table if not exists public.app_settings (
    key        text primary key,
    bool_value boolean,
    updated_at timestamptz not null default now()
);

insert into public.app_settings (key, bool_value)
values ('payments_enabled', true)
on conflict (key) do nothing;

alter table public.app_settings enable row level security;

-- Public read so the client can honor the kill-switch (values are not sensitive).
drop policy if exists "app settings readable" on public.app_settings;
create policy "app settings readable"
    on public.app_settings for select
    using (true);

-- Admin-only writes.
drop policy if exists "admins write app settings" on public.app_settings;
create policy "admins write app settings"
    on public.app_settings for all to authenticated
    using (public.is_admin())
    with check (public.is_admin());
