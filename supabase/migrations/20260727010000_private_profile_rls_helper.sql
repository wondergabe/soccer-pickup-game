-- Keep profile safety filtering usable without exposing its authorization
-- helper through the public PostgREST RPC schema.
--
-- The deployed policy called public.may_view_safety_profile(), whose EXECUTE
-- privilege was intentionally revoked from authenticated users. PostgreSQL
-- checks that privilege while evaluating the policy, so authenticated profile
-- reads failed before row-level filtering could run.

create schema if not exists app_private;

revoke all on schema app_private from public;
grant usage on schema app_private to authenticated;

create or replace function app_private.may_view_safety_profile(
    p_profile_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select auth.uid() is not null
       and p_profile_id is not null
       and (
           auth.uid() = p_profile_id
           or (
               not exists (
                   select 1
                     from public.user_blocks b
                    where b.active is true
                      and (
                          (b.blocker_id = auth.uid() and b.blocked_id = p_profile_id)
                          or
                          (b.blocker_id = p_profile_id and b.blocked_id = auth.uid())
                      )
               )
               and not exists (
                   select 1
                     from public.moderation_actions a
                    where a.subject_user_id in (auth.uid(), p_profile_id)
                      and a.status = 'active'
                      and a.starts_at <= now()
                      and (a.ends_at is null or a.ends_at > now())
                      and (
                          a.scope in ('social', 'account')
                          or a.action_type in (
                              'social_restriction',
                              'temporary_suspension',
                              'permanent_ban'
                          )
                      )
               )
           )
           or exists (
               select 1
                 from public.matches m
                 join public.slots s on s.id = m.slot_id
                 join public.reservations r on r.match_id = m.id
                where m.host_id = auth.uid()
                  and r.player_id = p_profile_id
                  and m.status <> 'cancelled'
                  and s.end_time >= now() - interval '24 hours'
           )
       );
$$;

revoke all on function app_private.may_view_safety_profile(uuid)
    from public, anon, authenticated;
grant execute on function app_private.may_view_safety_profile(uuid)
    to authenticated;

comment on schema app_private is
    'Internal database helpers; not part of the exposed PostgREST API schemas.';
comment on function app_private.may_view_safety_profile(uuid) is
    'Evaluates profile visibility for auth.uid() while enforcing safety boundaries.';

-- Keep the original public helper non-callable. It remains in place only for
-- compatibility with existing verification scripts and deployed history.
revoke all on function public.may_view_safety_profile(uuid, uuid)
    from public, anon, authenticated;

drop policy if exists safety_profile_block_boundaries on public.profiles;
create policy safety_profile_block_boundaries
on public.profiles
as restrictive
for select
to authenticated
using (app_private.may_view_safety_profile(id));
