-- The CMS operator role — deliberately separate from portal_operators.
--
-- portal_operators gates the claims and facility-verification queues (surfaces
-- that administer facility managers). cms_operators gates the CMS and SEO
-- surfaces (which publish the public website). They were one role; splitting
-- them is the point of the 2026-07-26 CMS operator isolation spec. A portal
-- operator must NOT be able to publish, and a CMS operator must NOT be able to
-- review claims.

create table if not exists public.cms_operators (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

alter table public.cms_operators enable row level security;

drop policy if exists "cms operators read own row" on public.cms_operators;
create policy "cms operators read own row" on public.cms_operators
  for select to authenticated using (user_id = auth.uid());

grant select on public.cms_operators to authenticated;
grant all on public.cms_operators to service_role;

create or replace function public.is_cms_operator()
returns boolean
language sql
stable
security definer
set search_path to ''
as $function$
  select exists (
    select 1 from public.cms_operators co
    where co.user_id = auth.uid()
  );
$function$;

revoke execute on function public.is_cms_operator() from public;
grant execute on function public.is_cms_operator() to anon, authenticated, service_role;;
