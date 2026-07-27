-- Reporting, blocking, moderation, appeals, and safety controls.
--
-- Security invariants:
--   * raw reports, evidence, reporter identity, internal rationale, and audit
--     records have no player-facing table grants or RLS policies;
--   * requester APIs return only report id, public case number, status, and time;
--   * subjects cannot enumerate blocks or reports;
--   * moderation writes require a server-checked safety/admin role;
--   * account restrictions are enforced by database triggers, expire by time,
--     and never delete an existing reservation;
--   * any affected paid future booking creates a durable operations review task.

create table if not exists public.safety_reports (
    id                      uuid primary key default gen_random_uuid(),
    support_case_id         uuid not null unique
                                references public.support_cases(id) on delete restrict,
    reporter_id             uuid references auth.users(id) on delete set null,
    reporter_reference      text,
    client_idempotency_key  uuid not null,
    subject_type            text not null check (subject_type in (
                                'user', 'host', 'game', 'facility', 'content'
                            )),
    subject_id              uuid not null,
    subject_user_id         uuid references auth.users(id) on delete set null,
    facility_id             uuid references public.facilities(id) on delete set null,
    match_id                uuid references public.matches(id) on delete set null,
    category                text not null,
    normalized_category     text,
    description             text not null check (length(description) between 20 and 4000),
    immediate_danger        boolean not null default false,
    occurred_at             timestamptz,
    source                  text not null check (source in (
                                'safety_center', 'player_profile', 'roster',
                                'host_profile', 'game_detail', 'facility_detail',
                                'post_game'
                            )),
    status                  text not null default 'submitted' check (status in (
                                'submitted', 'auto_screened', 'triage', 'investigating',
                                'waiting_reporter', 'waiting_information', 'actioned',
                                'no_action', 'closed', 'appealed', 'reopened'
                            )),
    severity                text not null check (severity in ('s0', 's1', 's2', 's3')),
    assigned_moderator_id   uuid references auth.users(id) on delete set null,
    legal_hold              boolean not null default false,
    retention_until         timestamptz,
    created_at              timestamptz not null default now(),
    updated_at              timestamptz not null default now(),
    resolved_at             timestamptz
);

create unique index if not exists safety_reports_reporter_idempotency_idx
    on public.safety_reports(reporter_id, client_idempotency_key)
    where reporter_id is not null;
create index if not exists safety_reports_queue_idx
    on public.safety_reports(severity, created_at)
    where status not in ('closed', 'no_action');
create index if not exists safety_reports_subject_pattern_idx
    on public.safety_reports(subject_type, subject_id, created_at desc);
create index if not exists safety_reports_reporter_rate_idx
    on public.safety_reports(reporter_id, created_at desc);

insert into public.support_settings (key, integer_value)
values
    ('safety_report_hourly_limit', 5),
    ('safety_report_daily_limit', 20),
    ('moderation_appeal_window_hours', 336),
    ('safety_record_retention_days', 730)
on conflict (key) do nothing;

create table if not exists public.user_blocks (
    blocker_id      uuid not null references auth.users(id) on delete cascade,
    blocked_id      uuid not null references auth.users(id) on delete cascade,
    source          text not null check (source in ('direct', 'report_flow', 'moderation')),
    active          boolean not null default true,
    created_at      timestamptz not null default now(),
    updated_at      timestamptz not null default now(),
    deactivated_at  timestamptz,
    primary key (blocker_id, blocked_id),
    check (blocker_id <> blocked_id)
);

create index if not exists user_blocks_active_blocked_idx
    on public.user_blocks(blocked_id)
    where active is true;

create table if not exists public.moderation_actions (
    id                   uuid primary key default gen_random_uuid(),
    report_id            uuid references public.safety_reports(id) on delete set null,
    subject_user_id      uuid references auth.users(id) on delete restrict,
    facility_id          uuid references public.facilities(id) on delete restrict,
    action_type          text not null check (action_type in (
                             'educational_message', 'warning', 'content_removal',
                             'hosting_hold', 'join_hold', 'social_restriction',
                             'temporary_suspension', 'permanent_ban',
                             'facility_restriction', 'no_action'
                         )),
    scope                text not null check (scope in (
                             'hosting', 'joining', 'social', 'content', 'account', 'facility'
                         )),
    is_interim           boolean not null default false,
    starts_at            timestamptz not null default now(),
    ends_at              timestamptz,
    review_at            timestamptz,
    appeal_deadline      timestamptz,
    reason_code          text not null check (length(reason_code) between 2 and 100),
    internal_rationale   text not null check (length(internal_rationale) between 20 and 10000),
    user_visible_reason  text check (
                             user_visible_reason is null or length(user_visible_reason) <= 1000
                         ),
    created_by           uuid not null references auth.users(id) on delete restrict,
    status               text not null default 'active' check (status in (
                             'active', 'expired', 'reversed'
                         )),
    reversed_by          uuid references auth.users(id) on delete set null,
    reversed_reason      text,
    reversed_at          timestamptz,
    created_at           timestamptz not null default now(),
    updated_at           timestamptz not null default now(),
    check (subject_user_id is not null or facility_id is not null or action_type = 'no_action'),
    check (not is_interim or ends_at is not null or review_at is not null),
    check (not (action_type = 'permanent_ban' and is_interim)),
    check (ends_at is null or ends_at > starts_at),
    check (review_at is null or review_at > starts_at)
);

create index if not exists moderation_actions_active_user_idx
    on public.moderation_actions(subject_user_id, scope, ends_at)
    where status = 'active' and subject_user_id is not null;
create index if not exists moderation_actions_review_idx
    on public.moderation_actions(review_at)
    where status = 'active' and review_at is not null;

create table if not exists public.moderation_appeals (
    id                       uuid primary key default gen_random_uuid(),
    action_id                uuid not null references public.moderation_actions(id) on delete restrict,
    appellant_id             uuid references auth.users(id) on delete set null,
    appellant_reference      text,
    client_idempotency_key   uuid not null,
    statement                text not null check (length(statement) between 20 and 4000),
    status                   text not null default 'submitted' check (status in (
                                 'submitted', 'reviewing', 'upheld', 'modified',
                                 'reversed', 'closed'
                             )),
    reviewer_id              uuid references auth.users(id) on delete set null,
    decision                 text,
    internal_rationale       text,
    user_visible_decision    text,
    submitted_at             timestamptz not null default now(),
    decision_at              timestamptz,
    unique (appellant_id, action_id),
    unique (appellant_id, client_idempotency_key)
);

create table if not exists public.moderation_audit_events (
    id              bigint generated by default as identity primary key,
    report_id       uuid references public.safety_reports(id) on delete set null,
    action_id       uuid references public.moderation_actions(id) on delete set null,
    appeal_id       uuid references public.moderation_appeals(id) on delete set null,
    event_type      text not null,
    actor_id        uuid references auth.users(id) on delete set null,
    actor_role      text not null,
    reason          text,
    old_value       jsonb,
    new_value       jsonb,
    correlation_id  uuid not null default gen_random_uuid(),
    created_at      timestamptz not null default now()
);

create index if not exists moderation_audit_report_idx
    on public.moderation_audit_events(report_id, created_at);
create index if not exists moderation_audit_action_idx
    on public.moderation_audit_events(action_id, created_at);

create table if not exists public.moderation_evidence (
    id                  uuid primary key default gen_random_uuid(),
    report_id           uuid not null references public.safety_reports(id) on delete restrict,
    case_attachment_id  uuid references public.case_attachments(id) on delete restrict,
    evidence_type       text not null check (evidence_type in (
                            'reporter_attachment', 'host_note', 'platform_record',
                            'moderator_note', 'external_reference'
                        )),
    submitted_by_role   text not null,
    access_class        text not null default 'safety_restricted' check (access_class in (
                            'safety_restricted', 'legal_restricted'
                        )),
    legal_hold          boolean not null default false,
    retention_until     timestamptz,
    created_at          timestamptz not null default now()
);

create table if not exists public.safety_booking_reviews (
    id                    uuid primary key default gen_random_uuid(),
    moderation_action_id  uuid not null references public.moderation_actions(id) on delete restrict,
    subject_user_id       uuid not null references auth.users(id) on delete restrict,
    match_id              uuid not null references public.matches(id) on delete restrict,
    payment_id            uuid references public.payments(id) on delete restrict,
    task_type             text not null default 'separate_transfer_or_refund' check (task_type in (
                              'separate_transfer_or_refund', 'host_replacement_or_refund'
                          )),
    status                text not null default 'pending' check (status in (
                              'pending', 'contacting_user', 'transfer_offered',
                              'transfer_accepted', 'refund_requested', 'resolved'
                          )),
    resolution            text,
    assigned_to           uuid references auth.users(id) on delete set null,
    created_at            timestamptz not null default now(),
    resolved_at           timestamptz
);

create unique index if not exists safety_booking_reviews_action_match_payment_idx
    on public.safety_booking_reviews(
        moderation_action_id, match_id, coalesce(payment_id, '00000000-0000-0000-0000-000000000000'::uuid)
    );
create index if not exists safety_booking_reviews_pending_idx
    on public.safety_booking_reviews(created_at)
    where status <> 'resolved';

-- Aggregate-friendly events contain dimensions only. They intentionally exclude
-- narrative, evidence paths, reporter/subject pairings, and internal rationale.
create table if not exists public.safety_analytics_events (
    id             bigint generated by default as identity primary key,
    event_name     text not null check (event_name in (
                       'safety_report_submitted', 'user_blocked', 'user_unblocked',
                       'moderation_action_applied', 'moderation_action_reversed',
                       'moderation_appeal_submitted', 'moderation_appeal_decided',
                       'shared_game_block_conflict'
                   )),
    subject_type   text,
    category       text,
    severity       text,
    action_type    text,
    match_id       uuid references public.matches(id) on delete set null,
    facility_id    uuid references public.facilities(id) on delete set null,
    created_at     timestamptz not null default now()
);

alter table public.safety_reports enable row level security;
alter table public.user_blocks enable row level security;
alter table public.moderation_actions enable row level security;
alter table public.moderation_appeals enable row level security;
alter table public.moderation_audit_events enable row level security;
alter table public.moderation_evidence enable row level security;
alter table public.safety_booking_reviews enable row level security;
alter table public.safety_analytics_events enable row level security;

revoke all on table public.safety_reports from public, anon, authenticated;
revoke all on table public.user_blocks from public, anon, authenticated;
revoke all on table public.moderation_actions from public, anon, authenticated;
revoke all on table public.moderation_appeals from public, anon, authenticated;
revoke all on table public.moderation_audit_events from public, anon, authenticated;
revoke all on table public.moderation_evidence from public, anon, authenticated;
revoke all on table public.safety_booking_reviews from public, anon, authenticated;
revoke all on table public.safety_analytics_events from public, anon, authenticated;

-- Extend the durable push outbox with neutral safety event classes. Bodies are
-- fixed server text and never contain allegations, category, reporter, or action.
alter table public.push_notification_outbox
    drop constraint if exists push_notification_outbox_event_type_check;
alter table public.push_notification_outbox
    add constraint push_notification_outbox_event_type_check check (event_type in (
        'waitlist_offer', 'waitlist_offer_expired', 'spot_confirmed',
        'game_locked_in', 'game_cancelled', 'refund_completed', 'refund_failed',
        'game_reminder_24h', 'game_reminder_2h',
        'safety_report_update', 'safety_account_update'
    ));

create or replace function public.can_moderate_safety()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(
        public.support_role_for_user(auth.uid()) in ('safety_moderator', 'administrator'),
        false
    );
$$;

revoke all on function public.can_moderate_safety() from public, anon;
grant execute on function public.can_moderate_safety() to authenticated;

create or replace function public.safety_role_required()
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    v_role text := public.support_role_for_user(auth.uid());
begin
    if v_role not in ('safety_moderator', 'administrator') then
        raise exception 'Safety moderation role required' using errcode = '42501';
    end if;
    return v_role;
end;
$$;

revoke all on function public.safety_role_required() from public, anon, authenticated;

create or replace function public.reject_moderation_audit_mutation()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    raise exception 'Moderation audit events are append-only';
end;
$$;

drop trigger if exists moderation_audit_append_only on public.moderation_audit_events;
create trigger moderation_audit_append_only
before update or delete on public.moderation_audit_events
for each row execute function public.reject_moderation_audit_mutation();

revoke all on function public.reject_moderation_audit_mutation()
    from public, anon, authenticated;

create or replace function public.safety_report_receipt_json(p_report public.safety_reports)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'id', p_report.id,
        'case_number', sc.case_number,
        'status', p_report.status,
        'created_at', p_report.created_at
    )
    from public.support_cases sc
    where sc.id = p_report.support_case_id;
$$;

create or replace function public.moderation_action_json(p_action public.moderation_actions)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'id', p_action.id,
        'report_id', p_action.report_id,
        'subject_user_id', p_action.subject_user_id,
        'facility_id', p_action.facility_id,
        'action_type', p_action.action_type,
        'scope', p_action.scope,
        'starts_at', p_action.starts_at,
        'ends_at', p_action.ends_at,
        'review_at', p_action.review_at,
        'user_visible_reason', p_action.user_visible_reason,
        'status', case
            when p_action.status = 'active'
             and p_action.ends_at is not null
             and p_action.ends_at <= now() then 'expired'
            else p_action.status
        end,
        'appeal_deadline', p_action.appeal_deadline
    );
$$;

revoke all on function public.safety_report_receipt_json(public.safety_reports)
    from public, anon, authenticated;
revoke all on function public.moderation_action_json(public.moderation_actions)
    from public, anon, authenticated;

create or replace function public.set_user_block(
    p_blocked_user_id uuid,
    p_source text default 'direct'
)
returns setof jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_user_id uuid := auth.uid();
    v_block public.user_blocks;
    v_profile public.profiles;
begin
    if v_user_id is null then raise exception 'Not signed in'; end if;
    if p_blocked_user_id is null or p_blocked_user_id = v_user_id then
        raise exception 'Invalid block target';
    end if;
    if p_source not in ('direct', 'report_flow', 'moderation') then
        raise exception 'Invalid block source';
    end if;
    if p_source = 'moderation' and not public.can_moderate_safety() then
        raise exception 'Safety moderation role required' using errcode = '42501';
    end if;

    select * into v_profile from public.profiles where id = p_blocked_user_id;
    if not found then raise exception 'Player not available'; end if;

    insert into public.user_blocks (
        blocker_id, blocked_id, source, active, deactivated_at
    )
    values (v_user_id, p_blocked_user_id, p_source, true, null)
    on conflict (blocker_id, blocked_id) do update
       set source = excluded.source,
           active = true,
           updated_at = now(),
           deactivated_at = null
    returning * into v_block;

    insert into public.safety_analytics_events(event_name, subject_type)
    values ('user_blocked', 'user');

    if exists (
        select 1
          from public.reservations mine
          join public.reservations theirs on theirs.match_id = mine.match_id
          join public.matches m on m.id = mine.match_id
          join public.slots s on s.id = m.slot_id
         where mine.player_id = v_user_id
           and theirs.player_id = p_blocked_user_id
           and mine.status in ('confirmed', 'pending_payment')
           and theirs.status in ('confirmed', 'pending_payment')
           and s.start_time > now()
    ) then
        insert into public.safety_analytics_events(event_name, subject_type)
        values ('shared_game_block_conflict', 'user');
    end if;

    return next jsonb_build_object(
        'blocked_user_id', v_block.blocked_id,
        'display_name', v_profile.display_name,
        'avatar_preset', null,
        'created_at', v_block.created_at
    );
end;
$$;

revoke all on function public.set_user_block(uuid, text) from public, anon;
grant execute on function public.set_user_block(uuid, text) to authenticated;

create or replace function public.remove_user_block(p_blocked_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if auth.uid() is null then raise exception 'Not signed in'; end if;

    update public.user_blocks
       set active = false,
           updated_at = now(),
           deactivated_at = now()
     where blocker_id = auth.uid()
       and blocked_id = p_blocked_user_id
       and active is true;

    if found then
        insert into public.safety_analytics_events(event_name, subject_type)
        values ('user_unblocked', 'user');
    end if;
end;
$$;

revoke all on function public.remove_user_block(uuid) from public, anon;
grant execute on function public.remove_user_block(uuid) to authenticated;

create or replace function public.get_my_user_blocks()
returns setof jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'blocked_user_id', b.blocked_id,
        'display_name', p.display_name,
        'avatar_preset', null,
        'created_at', b.created_at
    )
    from public.user_blocks b
    left join public.profiles p on p.id = b.blocked_id
    where b.blocker_id = auth.uid()
      and b.active is true
    order by b.created_at desc;
$$;

revoke all on function public.get_my_user_blocks() from public, anon;
grant execute on function public.get_my_user_blocks() to authenticated;

-- Internal future-feature contract. Invitation/chat/group endpoints call this
-- helper server-side and return a generic unavailable response; clients cannot
-- call it to learn whether another user blocked them.
create or replace function public.users_may_interact(p_user_a uuid, p_user_b uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select p_user_a is not null
       and p_user_b is not null
       and p_user_a <> p_user_b
       and not exists (
           select 1 from public.user_blocks b
            where b.active is true
              and (
                  (b.blocker_id = p_user_a and b.blocked_id = p_user_b)
                  or
                  (b.blocker_id = p_user_b and b.blocked_id = p_user_a)
              )
       )
       and not exists (
           select 1
             from public.moderation_actions a
            where a.subject_user_id in (p_user_a, p_user_b)
              and a.status = 'active'
              and a.starts_at <= now()
              and (a.ends_at is null or a.ends_at > now())
              and (
                  a.scope in ('social', 'account')
                  or a.action_type in ('social_restriction', 'temporary_suspension', 'permanent_ban')
              )
       );
$$;

revoke all on function public.users_may_interact(uuid, uuid)
    from public, anon, authenticated;

-- Raw profile reads must honor blocks too; hiding only in Swift would leave an
-- IDOR through PostgREST. This helper is deliberately not executable by clients.
-- The sole exception is an active game's host, who may retain the minimum roster
-- identity needed to run that game.
create or replace function public.may_view_safety_profile(
    p_viewer_id uuid,
    p_profile_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select p_viewer_id is not null
       and p_profile_id is not null
       and (
           p_viewer_id = p_profile_id
           or (
               not exists (
                   select 1
                     from public.user_blocks b
                    where b.active is true
                      and (
                          (b.blocker_id = p_viewer_id and b.blocked_id = p_profile_id)
                          or
                          (b.blocker_id = p_profile_id and b.blocked_id = p_viewer_id)
                      )
               )
               and not exists (
                   select 1
                     from public.moderation_actions a
                    where a.subject_user_id in (p_viewer_id, p_profile_id)
                      and a.status = 'active'
                      and a.starts_at <= now()
                      and (a.ends_at is null or a.ends_at > now())
                      and (
                          a.scope in ('social', 'account')
                          or a.action_type in (
                              'social_restriction', 'temporary_suspension', 'permanent_ban'
                          )
                      )
               )
           )
           or exists (
               select 1
                 from public.matches m
                 join public.slots s on s.id = m.slot_id
                 join public.reservations r on r.match_id = m.id
                where m.host_id = p_viewer_id
                  and r.player_id = p_profile_id
                  and m.status <> 'cancelled'
                  and s.end_time >= now() - interval '24 hours'
           )
       );
$$;

revoke all on function public.may_view_safety_profile(uuid, uuid)
    from public, anon, authenticated;

alter table public.profiles enable row level security;
drop policy if exists safety_profile_block_boundaries on public.profiles;
create policy safety_profile_block_boundaries
on public.profiles
as restrictive
for select
to authenticated
using (public.may_view_safety_profile(auth.uid(), id));

create or replace function public.get_my_reportable_safety_subjects()
returns setof jsonb
language sql
stable
security definer
set search_path = ''
as $$
    with my_matches as (
        select distinct m.id, m.host_id, s.facility_id, s.start_time, f.name as facility_name
          from public.matches m
          join public.slots s on s.id = m.slot_id
          join public.facilities f on f.id = s.facility_id
          left join public.reservations mine
            on mine.match_id = m.id and mine.player_id = auth.uid()
         where (mine.player_id is not null or m.host_id = auth.uid())
           and s.start_time > now() - interval '180 days'
    ),
    subjects as (
        select 'game'::text as subject_type, mm.id as subject_id,
               mm.facility_name as display_name,
               to_char(mm.start_time, 'Mon DD, YYYY') as subtitle,
               mm.id as match_id, mm.start_time
          from my_matches mm
        union all
        select 'facility', mm.facility_id, mm.facility_name,
               'Facility from your game', mm.id, mm.start_time
          from my_matches mm
        union all
        select case when r.player_id = mm.host_id then 'host' else 'user' end,
               r.player_id,
               coalesce(p.display_name, 'Player'),
               case when r.player_id = mm.host_id then 'Host from your game'
                    else 'Player from your game' end,
               mm.id, mm.start_time
          from my_matches mm
          join public.reservations r on r.match_id = mm.id
          left join public.profiles p on p.id = r.player_id
         where r.player_id <> auth.uid()
        union all
        select 'host', mm.host_id, coalesce(p.display_name, 'Host'),
               'Host from your game', mm.id, mm.start_time
          from my_matches mm
          left join public.profiles p on p.id = mm.host_id
         where mm.host_id is not null and mm.host_id <> auth.uid()
    ),
    deduped as (
        select distinct on (subject_type, subject_id, match_id)
               subject_type, subject_id, display_name, subtitle, match_id, start_time
          from subjects
         order by subject_type, subject_id, match_id, start_time desc
    )
    select jsonb_build_object(
        'subject_type', subject_type,
        'subject_id', subject_id,
        'display_name', display_name,
        'subtitle', subtitle,
        'match_id', match_id
    )
    from deduped
    order by start_time desc
    limit 200;
$$;

revoke all on function public.get_my_reportable_safety_subjects()
    from public, anon;
grant execute on function public.get_my_reportable_safety_subjects()
    to authenticated;

create or replace function public.submit_safety_report(
    p_idempotency_key uuid,
    p_subject_type text,
    p_subject_id uuid,
    p_match_id uuid,
    p_category text,
    p_description text,
    p_immediate_danger boolean default false,
    p_occurred_at timestamptz default null,
    p_block_subject boolean default false,
    p_source text default 'safety_center'
)
returns setof jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_user_id uuid := auth.uid();
    v_existing public.safety_reports;
    v_duplicate public.safety_reports;
    v_report public.safety_reports;
    v_case_json jsonb;
    v_case_id uuid;
    v_case_number text;
    v_case_category text;
    v_case_source text;
    v_severity text;
    v_subject_user_id uuid;
    v_facility_id uuid;
    v_description text := trim(coalesce(p_description, ''));
    v_hourly_limit integer;
    v_daily_limit integer;
    v_retention_days integer;
begin
    if v_user_id is null then raise exception 'Not signed in'; end if;
    if p_idempotency_key is null then raise exception 'Idempotency key required'; end if;

    select * into v_existing
      from public.safety_reports
     where reporter_id = v_user_id
       and client_idempotency_key = p_idempotency_key;
    if found then
        return next public.safety_report_receipt_json(v_existing);
        return;
    end if;

    if p_subject_type not in ('user', 'host', 'game', 'facility', 'content') then
        raise exception 'Invalid report subject';
    end if;
    if p_subject_id is null then raise exception 'Report subject required'; end if;
    if length(v_description) not between 20 and 4000 then
        raise exception 'Description must be 20 to 4000 characters';
    end if;
    if p_occurred_at > now() + interval '10 minutes' then
        raise exception 'Incident time cannot be in the future';
    end if;
    if p_source not in (
        'safety_center', 'player_profile', 'roster', 'host_profile',
        'game_detail', 'facility_detail', 'post_game'
    ) then raise exception 'Invalid report source'; end if;
    if p_category not in (
        'harassment', 'discrimination', 'threat_or_violence',
        'dangerous_play', 'sexual_misconduct', 'stalking',
        'fraud_or_impersonation', 'suspected_underage',
        'weapons_or_drugs', 'private_information', 'retaliation',
        'repeated_no_show', 'misleading_information',
        'unsafe_organization', 'host_absent', 'overcapacity',
        'prohibited_behavior', 'unsafe_field_condition',
        'facility_inaccessible', 'facility_staff_harassment',
        'incorrect_access_information', 'manipulated_rating', 'other'
    ) then raise exception 'Invalid report category'; end if;

    select integer_value into v_hourly_limit
      from public.support_settings where key = 'safety_report_hourly_limit';
    select integer_value into v_daily_limit
      from public.support_settings where key = 'safety_report_daily_limit';
    select integer_value into v_retention_days
      from public.support_settings where key = 'safety_record_retention_days';
    v_hourly_limit := coalesce(v_hourly_limit, 5);
    v_daily_limit := coalesce(v_daily_limit, 20);
    v_retention_days := coalesce(v_retention_days, 730);

    if (select count(*) from public.safety_reports
         where reporter_id = v_user_id
           and created_at > now() - interval '1 hour') >= v_hourly_limit
       or
       (select count(*) from public.safety_reports
         where reporter_id = v_user_id
           and created_at > now() - interval '1 day') >= v_daily_limit then
        raise exception 'Safety report rate limit reached' using errcode = 'P0001';
    end if;

    if p_subject_type in ('user', 'host') then
        if p_subject_id = v_user_id or not exists (
            select 1 from public.profiles where id = p_subject_id
        ) then raise exception 'Player not available'; end if;
        v_subject_user_id := p_subject_id;
    elsif p_subject_type = 'game' then
        select m.host_id into v_subject_user_id
          from public.matches m
         where m.id = p_subject_id;
        if not found then raise exception 'Game not available'; end if;
        p_match_id := coalesce(p_match_id, p_subject_id);
    elsif p_subject_type = 'facility' then
        if not exists (select 1 from public.facilities where id = p_subject_id) then
            raise exception 'Facility not available';
        end if;
        v_facility_id := p_subject_id;
    elsif p_subject_type = 'content' then
        -- Launch content reports originate from a displayed player/host profile.
        -- Future content tables must resolve their owner here before exposing a
        -- new content report route.
        if not exists (select 1 from public.profiles where id = p_subject_id) then
            raise exception 'Content not available';
        end if;
        v_subject_user_id := p_subject_id;
    end if;

    if p_match_id is not null then
        select s.facility_id into v_facility_id
          from public.matches m
          join public.slots s on s.id = m.slot_id
         where m.id = p_match_id;
        if v_facility_id is null then raise exception 'Game not available'; end if;
    end if;

    select * into v_duplicate
      from public.safety_reports
     where reporter_id = v_user_id
       and subject_type = p_subject_type
       and subject_id = p_subject_id
       and category = p_category
       and match_id is not distinct from p_match_id
       and created_at > now() - interval '24 hours'
     order by created_at desc
     limit 1;
    if found then
        return next public.safety_report_receipt_json(v_duplicate);
        return;
    end if;

    v_case_category := case p_category
        when 'harassment' then 'harassment_or_bullying'
        when 'discrimination' then 'discrimination_or_hate'
        when 'dangerous_play' then 'dangerous_or_reckless_play'
        when 'stalking' then 'stalking_or_unwanted_contact'
        when 'suspected_underage' then 'suspected_underage_participant'
        when 'unsafe_field_condition' then 'unsafe_facility_condition'
        when 'weapons_or_drugs' then 'weapons_drugs_or_prohibited_conduct'
        when 'threat_or_violence' then 'threat_or_violence'
        when 'sexual_misconduct' then 'sexual_misconduct'
        when 'fraud_or_impersonation' then 'fraud_or_impersonation'
        else 'other_safety'
    end;

    v_case_source := case p_source
        when 'game_detail' then 'game_detail'
        when 'post_game' then 'post_game'
        when 'roster' then 'game_detail'
        when 'host_profile' then 'game_detail'
        when 'facility_detail' then 'game_detail'
        else 'profile'
    end;

    v_case_json := public.create_support_case(
        p_idempotency_key,
        v_case_category,
        left('Safety report: ' || replace(p_category, '_', ' '), 160),
        v_description,
        coalesce(p_immediate_danger, false),
        p_occurred_at,
        null,
        p_match_id,
        v_facility_id,
        null,
        null,
        v_case_source,
        'ios'
    );
    v_case_id := (v_case_json->>'id')::uuid;
    v_case_number := v_case_json->>'case_number';

    select case severity when 's0' then 's0' when 's1' then 's1' else 's2' end
      into v_severity
      from public.support_cases where id = v_case_id;

    insert into public.safety_reports (
        support_case_id, reporter_id, client_idempotency_key,
        subject_type, subject_id, subject_user_id, facility_id, match_id,
        category, description, immediate_danger, occurred_at, source,
        status, severity, legal_hold, retention_until
    )
    values (
        v_case_id, v_user_id, p_idempotency_key,
        p_subject_type, p_subject_id, v_subject_user_id, v_facility_id, p_match_id,
        p_category, v_description, coalesce(p_immediate_danger, false),
        p_occurred_at, p_source, 'submitted', v_severity,
        coalesce(p_immediate_danger, false), now() + make_interval(days => v_retention_days)
    )
    returning * into v_report;

    update public.support_escalation_outbox
       set status = 'linked',
           moderation_report_id = v_report.id,
           linked_at = now()
     where case_id = v_case_id;

    insert into public.case_events (
        case_id, event_type, visibility, actor_id, actor_role, message, metadata
    )
    values (
        v_case_id, 'moderation_escalated', 'internal', null, 'system',
        'Safety report linked to moderation.',
        jsonb_build_object('moderation_report_id', v_report.id)
    );

    insert into public.moderation_audit_events (
        report_id, event_type, actor_id, actor_role, reason, new_value,
        correlation_id
    )
    values (
        v_report.id, 'report_submitted', v_user_id, 'requester',
        'Private player safety report',
        jsonb_build_object(
            'subject_type', p_subject_type,
            'category', p_category,
            'severity', v_severity,
            'immediate_danger', coalesce(p_immediate_danger, false)
        ),
        p_idempotency_key
    );

    insert into public.safety_analytics_events (
        event_name, subject_type, category, severity, match_id, facility_id
    )
    values (
        'safety_report_submitted', p_subject_type, p_category, v_severity,
        p_match_id, v_facility_id
    );

    if coalesce(p_block_subject, false) and v_subject_user_id is not null then
        perform * from public.set_user_block(v_subject_user_id, 'report_flow');
    end if;

    return next jsonb_build_object(
        'id', v_report.id,
        'case_number', v_case_number,
        'status', v_report.status,
        'created_at', v_report.created_at
    );
end;
$$;

revoke all on function public.submit_safety_report(
    uuid, text, uuid, uuid, text, text, boolean, timestamptz, boolean, text
) from public, anon;
grant execute on function public.submit_safety_report(
    uuid, text, uuid, uuid, text, text, boolean, timestamptz, boolean, text
) to authenticated;

create or replace function public.get_my_safety_report_receipts()
returns setof jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select public.safety_report_receipt_json(r)
      from public.safety_reports r
     where r.reporter_id = auth.uid()
     order by r.created_at desc
     limit 100;
$$;

revoke all on function public.get_my_safety_report_receipts()
    from public, anon;
grant execute on function public.get_my_safety_report_receipts()
    to authenticated;

create or replace function public.get_safety_moderation_queue()
returns setof jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    perform public.safety_role_required();

    return query
        select jsonb_build_object(
            'id', r.id,
            'case_number', sc.case_number,
            'subject_type', r.subject_type,
            'subject_id', r.subject_id,
            'match_id', r.match_id,
            'category', r.category,
            'normalized_category', r.normalized_category,
            'description', r.description,
            'immediate_danger', r.immediate_danger,
            'status', r.status,
            'severity', r.severity,
            'created_at', r.created_at,
            'assigned_moderator_id', r.assigned_moderator_id,
            -- These counts are abuse signals for human review, never automatic
            -- enforcement scores and never exposed to players.
            'reporter_reports_30d', (
                select count(*) from public.safety_reports rr
                 where rr.reporter_id = r.reporter_id
                   and rr.created_at > now() - interval '30 days'
            ),
            'subject_reports_180d', (
                select count(*) from public.safety_reports sr
                 where sr.subject_type = r.subject_type
                   and sr.subject_id = r.subject_id
                   and sr.created_at > now() - interval '180 days'
            ),
            'prior_substantiated_actions', (
                select count(*) from public.moderation_actions ma
                 where ma.status in ('active', 'expired')
                   and (
                       ma.subject_user_id = r.subject_user_id
                       or ma.facility_id = r.facility_id
                   )
                   and ma.action_type not in ('no_action', 'educational_message')
            )
        )
          from public.safety_reports r
          join public.support_cases sc on sc.id = r.support_case_id
         where r.status not in ('closed', 'no_action')
         order by
             case r.severity when 's0' then 0 when 's1' then 1
                             when 's2' then 2 else 3 end,
             r.created_at
         limit 250;
end;
$$;

revoke all on function public.get_safety_moderation_queue()
    from public, anon;
grant execute on function public.get_safety_moderation_queue()
    to authenticated;

create or replace function public.claim_safety_report(p_report_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_actor uuid := auth.uid();
    v_role text := public.safety_role_required();
    v_report public.safety_reports;
begin
    select * into v_report
      from public.safety_reports
     where id = p_report_id
     for update;
    if not found then raise exception 'Report not found'; end if;
    if v_report.status in ('closed', 'no_action') then
        raise exception 'Report is already closed';
    end if;
    if v_report.assigned_moderator_id is not null
       and v_report.assigned_moderator_id <> v_actor
       and not public.is_admin() then
        raise exception 'Report is assigned to another moderator'
            using errcode = '42501';
    end if;
    if v_report.assigned_moderator_id = v_actor then return; end if;

    update public.safety_reports
       set assigned_moderator_id = v_actor,
           status = case when status in ('submitted', 'auto_screened')
                         then 'triage' else status end,
           updated_at = now()
     where id = v_report.id;

    insert into public.moderation_audit_events (
        report_id, event_type, actor_id, actor_role, reason, new_value
    )
    values (
        v_report.id, 'moderation_report_claimed', v_actor, v_role,
        'Moderator accepted report ownership.',
        jsonb_build_object('assigned_moderator_id', v_actor)
    );

    insert into public.case_events (
        case_id, event_type, visibility, actor_id, actor_role, message
    )
    values (
        v_report.support_case_id, 'assignment_changed', 'internal', v_actor, v_role,
        'Safety report assigned for review.'
    );
end;
$$;

revoke all on function public.claim_safety_report(uuid)
    from public, anon;
grant execute on function public.claim_safety_report(uuid)
    to authenticated;

create or replace function public.has_active_moderation_scope(
    p_user_id uuid,
    p_scope text
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (
        select 1
          from public.moderation_actions a
         where a.subject_user_id = p_user_id
           and a.status = 'active'
           and a.starts_at <= now()
           and (a.ends_at is null or a.ends_at > now())
           and (
               a.scope = p_scope
               or a.scope = 'account'
               or a.action_type in ('temporary_suspension', 'permanent_ban')
           )
    );
$$;

revoke all on function public.has_active_moderation_scope(uuid, text)
    from public, anon, authenticated;

create or replace function public.enforce_reservation_safety_restrictions()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if (
        tg_op = 'INSERT'
        or new.player_id is distinct from old.player_id
        or new.status is distinct from old.status
    ) and public.has_active_moderation_scope(new.player_id, 'joining') then
        raise exception 'Account is not eligible to join new games'
            using errcode = '42501';
    end if;
    return new;
end;
$$;

drop trigger if exists reservations_safety_eligibility on public.reservations;
create trigger reservations_safety_eligibility
before insert or update of player_id, status on public.reservations
for each row execute function public.enforce_reservation_safety_restrictions();

create or replace function public.enforce_host_safety_restrictions()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.host_id is not null
       and (tg_op = 'INSERT' or new.host_id is distinct from old.host_id)
       and public.has_active_moderation_scope(new.host_id, 'hosting') then
        raise exception 'Account is not eligible to host games'
            using errcode = '42501';
    end if;
    return new;
end;
$$;

drop trigger if exists matches_safety_host_eligibility on public.matches;
create trigger matches_safety_host_eligibility
before insert or update of host_id on public.matches
for each row execute function public.enforce_host_safety_restrictions();

revoke all on function public.enforce_reservation_safety_restrictions()
    from public, anon, authenticated;
revoke all on function public.enforce_host_safety_restrictions()
    from public, anon, authenticated;

create or replace function public.apply_moderation_action(
    p_report_id uuid,
    p_action_type text,
    p_scope text,
    p_reason_code text,
    p_internal_rationale text,
    p_user_visible_reason text default null,
    p_is_interim boolean default false,
    p_ends_at timestamptz default null,
    p_review_at timestamptz default null
)
returns setof jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_actor uuid := auth.uid();
    v_role text := public.safety_role_required();
    v_report public.safety_reports;
    v_action public.moderation_actions;
    v_subject_user uuid;
    v_facility uuid;
    v_report_status text;
    v_appeal_window_hours integer;
begin
    select * into v_report
      from public.safety_reports
     where id = p_report_id
     for update;
    if not found then raise exception 'Report not found'; end if;

    if p_action_type not in (
        'educational_message', 'warning', 'content_removal', 'hosting_hold',
        'join_hold', 'social_restriction', 'temporary_suspension',
        'permanent_ban', 'facility_restriction', 'no_action'
    ) then raise exception 'Invalid moderation action'; end if;
    if p_scope not in ('hosting', 'joining', 'social', 'content', 'account', 'facility') then
        raise exception 'Invalid moderation scope';
    end if;
    if length(trim(coalesce(p_reason_code, ''))) not between 2 and 100 then
        raise exception 'Structured reason required';
    end if;
    if length(trim(coalesce(p_internal_rationale, ''))) not between 20 and 10000 then
        raise exception 'Internal rationale must be 20 to 10000 characters';
    end if;
    if coalesce(p_is_interim, false) and p_ends_at is null and p_review_at is null then
        raise exception 'Interim actions require expiration or review';
    end if;
    if p_ends_at is not null and p_ends_at <= now() then
        raise exception 'Expiration must be in the future';
    end if;
    if p_review_at is not null and p_review_at <= now() then
        raise exception 'Review time must be in the future';
    end if;
    if p_action_type = 'permanent_ban' and coalesce(p_is_interim, false) then
        raise exception 'Permanent bans cannot be interim';
    end if;
    if (p_action_type = 'hosting_hold' and p_scope <> 'hosting')
       or (p_action_type = 'join_hold' and p_scope <> 'joining')
       or (p_action_type = 'social_restriction' and p_scope <> 'social')
       or (p_action_type = 'content_removal' and p_scope <> 'content')
       or (p_action_type in ('temporary_suspension', 'permanent_ban') and p_scope <> 'account')
       or (p_action_type = 'facility_restriction' and p_scope <> 'facility') then
        raise exception 'Action type and capability scope do not match';
    end if;

    v_subject_user := v_report.subject_user_id;
    v_facility := v_report.facility_id;
    select integer_value into v_appeal_window_hours
      from public.support_settings where key = 'moderation_appeal_window_hours';
    v_appeal_window_hours := coalesce(v_appeal_window_hours, 336);

    if p_action_type in (
        'educational_message', 'warning', 'hosting_hold', 'join_hold',
        'social_restriction', 'temporary_suspension', 'permanent_ban'
    ) and v_subject_user is null then
        raise exception 'This action requires a reported user';
    end if;
    if p_action_type = 'facility_restriction' and v_facility is null then
        raise exception 'This action requires a reported facility';
    end if;

    insert into public.moderation_actions (
        report_id, subject_user_id, facility_id, action_type, scope,
        is_interim, ends_at, review_at, appeal_deadline,
        reason_code, internal_rationale, user_visible_reason,
        created_by
    )
    values (
        v_report.id, v_subject_user, v_facility, p_action_type, p_scope,
        coalesce(p_is_interim, false), p_ends_at, p_review_at,
        case when p_action_type in (
            'hosting_hold', 'join_hold', 'temporary_suspension',
            'permanent_ban', 'facility_restriction'
        ) then now() + make_interval(hours => v_appeal_window_hours) else null end,
        trim(p_reason_code), trim(p_internal_rationale),
        nullif(trim(coalesce(p_user_visible_reason, '')), ''),
        v_actor
    )
    returning * into v_action;

    v_report_status := case when p_action_type = 'no_action' then 'no_action' else 'actioned' end;
    update public.safety_reports
       set status = v_report_status,
           updated_at = now(),
           resolved_at = case when p_is_interim then null else now() end
     where id = v_report.id;

    insert into public.moderation_audit_events (
        report_id, action_id, event_type, actor_id, actor_role,
        reason, new_value
    )
    values (
        v_report.id, v_action.id, 'moderation_action_applied', v_actor, v_role,
        trim(p_internal_rationale),
        jsonb_build_object(
            'action_type', p_action_type,
            'scope', p_scope,
            'is_interim', coalesce(p_is_interim, false),
            'starts_at', v_action.starts_at,
            'ends_at', p_ends_at,
            'review_at', p_review_at,
            'reason_code', trim(p_reason_code)
        )
    );

    insert into public.case_events (
        case_id, event_type, visibility, actor_id, actor_role, message, metadata
    )
    values (
        v_report.support_case_id, 'status_changed', 'internal', v_actor, v_role,
        'Safety moderation review updated.',
        jsonb_build_object('report_status', v_report_status, 'action_id', v_action.id)
    );

    insert into public.case_events (
        case_id, event_type, visibility, actor_id, actor_role, message
    )
    values (
        v_report.support_case_id,
        case when p_action_type = 'no_action' then 'resolution' else 'user_visible_message' end,
        'requester', null, 'system',
        case when p_action_type = 'no_action'
             then 'The safety review is complete.'
             else 'The safety team reviewed your report and took an appropriate account or platform action.'
        end
    );

    if v_report.reporter_id is not null then
        perform public.enqueue_push_notification(
            v_report.reporter_id,
            'safety_report_update',
            v_report.match_id,
            'Safety report update',
            'There is an update to your kickr safety report.',
            'safety_report_update:' || v_report.id::text || ':' || v_action.id::text,
            now(),
            now() + interval '7 days'
        );
    end if;

    if v_subject_user is not null and p_action_type not in ('no_action') then
        perform public.enqueue_push_notification(
            v_subject_user,
            'safety_account_update',
            null,
            'kickr account update',
            'There is an update to your kickr account.',
            'safety_account_update:' || v_action.id::text,
            now(),
            now() + interval '7 days'
        );
    end if;

    -- Existing bookings survive. Material capability changes create explicit
    -- transfer/refund tasks for every paid future game.
    if v_subject_user is not null and p_action_type in (
        'hosting_hold', 'join_hold', 'temporary_suspension', 'permanent_ban'
    ) then
        insert into public.safety_booking_reviews (
            moderation_action_id, subject_user_id, match_id, payment_id, task_type
        )
        select distinct
            v_action.id,
            v_subject_user,
            r.match_id,
            p.id,
            case when p_action_type = 'hosting_hold'
                 then 'host_replacement_or_refund'
                 else 'separate_transfer_or_refund'
            end
          from public.reservations r
          join public.matches m on m.id = r.match_id
          join public.slots s on s.id = m.slot_id
          left join public.payments p
            on p.match_id = r.match_id
           and p.player_id = r.player_id
           and p.status = 'succeeded'
         where r.player_id = v_subject_user
           and r.status in ('confirmed', 'pending_payment')
           and s.start_time > now()
           and p.id is not null
        on conflict do nothing;
    end if;

    -- A host restriction can disrupt every paid player in that host's future
    -- games, not merely the host's own complimentary reservation.
    if v_subject_user is not null and p_action_type in (
        'hosting_hold', 'temporary_suspension', 'permanent_ban'
    ) then
        insert into public.safety_booking_reviews (
            moderation_action_id, subject_user_id, match_id, payment_id, task_type
        )
        select distinct
            v_action.id,
            v_subject_user,
            m.id,
            p.id,
            'host_replacement_or_refund'
          from public.matches m
          join public.slots s on s.id = m.slot_id
          join public.payments p
            on p.match_id = m.id
           and p.status = 'succeeded'
         where m.host_id = v_subject_user
           and s.start_time > now()
        on conflict do nothing;
    end if;

    insert into public.safety_analytics_events (
        event_name, subject_type, category, severity, action_type,
        match_id, facility_id
    )
    values (
        'moderation_action_applied', v_report.subject_type, v_report.category,
        v_report.severity, p_action_type, v_report.match_id, v_report.facility_id
    );

    return next public.moderation_action_json(v_action);
end;
$$;

revoke all on function public.apply_moderation_action(
    uuid, text, text, text, text, text, boolean, timestamptz, timestamptz
) from public, anon;
grant execute on function public.apply_moderation_action(
    uuid, text, text, text, text, text, boolean, timestamptz, timestamptz
) to authenticated;

create or replace function public.reverse_moderation_action(
    p_action_id uuid,
    p_reason text
)
returns setof jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_actor uuid := auth.uid();
    v_role text := public.safety_role_required();
    v_action public.moderation_actions;
begin
    if length(trim(coalesce(p_reason, ''))) < 10 then
        raise exception 'Reversal reason required';
    end if;

    select * into v_action
      from public.moderation_actions
     where id = p_action_id
     for update;
    if not found then raise exception 'Action not found'; end if;
    if v_action.status <> 'active' then
        raise exception 'Only active actions can be reversed';
    end if;

    update public.moderation_actions
       set status = 'reversed',
           reversed_by = v_actor,
           reversed_reason = trim(p_reason),
           reversed_at = now(),
           updated_at = now()
     where id = p_action_id
     returning * into v_action;

    insert into public.moderation_audit_events (
        report_id, action_id, event_type, actor_id, actor_role,
        reason, old_value, new_value
    )
    values (
        v_action.report_id, v_action.id, 'moderation_action_reversed',
        v_actor, v_role, trim(p_reason),
        jsonb_build_object('status', 'active'),
        jsonb_build_object('status', 'reversed')
    );

    insert into public.safety_analytics_events(event_name, action_type)
    values ('moderation_action_reversed', v_action.action_type);

    if v_action.subject_user_id is not null then
        perform public.enqueue_push_notification(
            v_action.subject_user_id,
            'safety_account_update',
            null,
            'kickr account update',
            'There is an update to your kickr account.',
            'safety_action_reversed:' || v_action.id::text,
            now(),
            now() + interval '7 days'
        );
    end if;

    return next public.moderation_action_json(v_action);
end;
$$;

revoke all on function public.reverse_moderation_action(uuid, text)
    from public, anon;
grant execute on function public.reverse_moderation_action(uuid, text)
    to authenticated;

-- Time bounds are authoritative in eligibility checks even before this cleanup
-- job runs. The job records explicit expiration audit events for operations.
create or replace function public.expire_moderation_actions()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_action public.moderation_actions;
    v_count integer := 0;
begin
    if auth.role() <> 'service_role' and not public.can_moderate_safety() then
        raise exception 'Safety moderation role required' using errcode = '42501';
    end if;

    for v_action in
        update public.moderation_actions
           set status = 'expired', updated_at = now()
         where status = 'active'
           and ends_at is not null
           and ends_at <= now()
        returning *
    loop
        v_count := v_count + 1;
        insert into public.moderation_audit_events (
            report_id, action_id, event_type, actor_id, actor_role,
            reason, old_value, new_value
        )
        values (
            v_action.report_id, v_action.id, 'moderation_action_expired',
            auth.uid(), case when auth.role() = 'service_role' then 'system' else 'safety_moderator' end,
            'Configured action end time reached',
            jsonb_build_object('status', 'active'),
            jsonb_build_object('status', 'expired')
        );
    end loop;
    return v_count;
end;
$$;

revoke all on function public.expire_moderation_actions()
    from public, anon, authenticated;
grant execute on function public.expire_moderation_actions()
    to service_role;

create or replace function public.get_my_appealable_actions()
returns setof jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select public.moderation_action_json(a)
      from public.moderation_actions a
     where a.subject_user_id = auth.uid()
       and a.action_type in (
           'hosting_hold', 'join_hold', 'temporary_suspension',
           'permanent_ban', 'facility_restriction'
       )
       and a.status = 'active'
       and a.appeal_deadline > now()
       and not exists (
           select 1 from public.moderation_appeals appeal
            where appeal.action_id = a.id
              and appeal.appellant_id = auth.uid()
       )
     order by a.starts_at desc;
$$;

revoke all on function public.get_my_appealable_actions()
    from public, anon;
grant execute on function public.get_my_appealable_actions()
    to authenticated;

create or replace function public.submit_moderation_appeal(
    p_action_id uuid,
    p_statement text,
    p_idempotency_key uuid
)
returns setof jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_user_id uuid := auth.uid();
    v_action public.moderation_actions;
    v_appeal public.moderation_appeals;
begin
    if v_user_id is null then raise exception 'Not signed in'; end if;
    if p_idempotency_key is null then raise exception 'Idempotency key required'; end if;
    if length(trim(coalesce(p_statement, ''))) not between 20 and 4000 then
        raise exception 'Appeal statement must be 20 to 4000 characters';
    end if;

    select * into v_appeal
      from public.moderation_appeals
     where appellant_id = v_user_id
       and client_idempotency_key = p_idempotency_key;
    if found then
        return next jsonb_build_object(
            'id', v_appeal.id,
            'action_id', v_appeal.action_id,
            'status', v_appeal.status,
            'submitted_at', v_appeal.submitted_at,
            'decision_at', v_appeal.decision_at,
            'user_visible_decision', v_appeal.user_visible_decision
        );
        return;
    end if;

    select * into v_action
      from public.moderation_actions
     where id = p_action_id
       and subject_user_id = v_user_id;
    if not found then raise exception 'Action not available'; end if;
    if v_action.action_type not in (
        'hosting_hold', 'join_hold', 'temporary_suspension',
        'permanent_ban', 'facility_restriction'
    ) or v_action.appeal_deadline is null or v_action.appeal_deadline <= now() then
        raise exception 'This action is not appealable';
    end if;

    insert into public.moderation_appeals (
        action_id, appellant_id, client_idempotency_key, statement
    )
    values (
        v_action.id, v_user_id, p_idempotency_key, trim(p_statement)
    )
    on conflict (appellant_id, action_id) do update
       set statement = excluded.statement
    returning * into v_appeal;

    if v_action.report_id is not null then
        update public.safety_reports
           set status = 'appealed', updated_at = now()
         where id = v_action.report_id;
    end if;

    insert into public.moderation_audit_events (
        report_id, action_id, appeal_id, event_type, actor_id, actor_role,
        reason, correlation_id
    )
    values (
        v_action.report_id, v_action.id, v_appeal.id,
        'moderation_appeal_submitted', v_user_id, 'appellant',
        'Material action appealed', p_idempotency_key
    );

    insert into public.safety_analytics_events(event_name, action_type)
    values ('moderation_appeal_submitted', v_action.action_type);

    return next jsonb_build_object(
        'id', v_appeal.id,
        'action_id', v_appeal.action_id,
        'status', v_appeal.status,
        'submitted_at', v_appeal.submitted_at,
        'decision_at', v_appeal.decision_at,
        'user_visible_decision', v_appeal.user_visible_decision
    );
end;
$$;

revoke all on function public.submit_moderation_appeal(uuid, text, uuid)
    from public, anon;
grant execute on function public.submit_moderation_appeal(uuid, text, uuid)
    to authenticated;

create or replace function public.review_moderation_appeal(
    p_appeal_id uuid,
    p_decision text,
    p_internal_rationale text,
    p_user_visible_decision text,
    p_reverse_action boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_actor uuid := auth.uid();
    v_role text := public.safety_role_required();
    v_appeal public.moderation_appeals;
    v_action public.moderation_actions;
begin
    if p_decision not in ('upheld', 'modified', 'reversed', 'closed') then
        raise exception 'Invalid appeal decision';
    end if;
    if length(trim(coalesce(p_internal_rationale, ''))) < 20
       or length(trim(coalesce(p_user_visible_decision, ''))) < 10 then
        raise exception 'Appeal rationale and user explanation required';
    end if;

    select * into v_appeal
      from public.moderation_appeals
     where id = p_appeal_id
     for update;
    if not found then raise exception 'Appeal not found'; end if;
    select * into v_action
      from public.moderation_actions
     where id = v_appeal.action_id;

    -- Keep reviewer separation when another moderator is available, but never
    -- deadlock the owner-operated app. An administrator may decide an appeal
    -- they originally handled; the rationale and audit event remain mandatory.
    if v_action.created_by = v_actor and not public.is_admin() then
        raise exception 'Appeal requires a different reviewer' using errcode = '42501';
    end if;

    update public.moderation_appeals
       set status = p_decision,
           reviewer_id = v_actor,
           decision = p_decision,
           internal_rationale = trim(p_internal_rationale),
           user_visible_decision = trim(p_user_visible_decision),
           decision_at = now()
     where id = v_appeal.id
     returning * into v_appeal;

    insert into public.moderation_audit_events (
        report_id, action_id, appeal_id, event_type, actor_id, actor_role,
        reason, new_value
    )
    values (
        v_action.report_id, v_action.id, v_appeal.id,
        'moderation_appeal_decided', v_actor, v_role,
        trim(p_internal_rationale),
        jsonb_build_object('decision', p_decision)
    );

    insert into public.safety_analytics_events(event_name, action_type)
    values ('moderation_appeal_decided', v_action.action_type);

    if coalesce(p_reverse_action, false) or p_decision = 'reversed' then
        perform * from public.reverse_moderation_action(
            v_action.id,
            'Appeal decision: ' || trim(p_internal_rationale)
        );
    end if;

    if v_appeal.appellant_id is not null then
        perform public.enqueue_push_notification(
            v_appeal.appellant_id,
            'safety_account_update',
            null,
            'kickr account update',
            'There is an update to your kickr account.',
            'safety_appeal_decided:' || v_appeal.id::text,
            now(),
            now() + interval '7 days'
        );
    end if;

    return jsonb_build_object(
        'id', v_appeal.id,
        'action_id', v_appeal.action_id,
        'status', v_appeal.status,
        'submitted_at', v_appeal.submitted_at,
        'decision_at', v_appeal.decision_at,
        'user_visible_decision', v_appeal.user_visible_decision
    );
end;
$$;

revoke all on function public.review_moderation_appeal(
    uuid, text, text, text, boolean
) from public, anon;
grant execute on function public.review_moderation_appeal(
    uuid, text, text, text, boolean
) to authenticated;

-- Registers an already-uploaded private case attachment as safety evidence.
-- The object path must be under the linked case id, the object must exist in the
-- private bucket, and the report must belong to the caller.
create or replace function public.register_safety_evidence(
    p_report_id uuid,
    p_storage_path text,
    p_original_file_name text,
    p_mime_type text,
    p_size_bytes bigint
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_report public.safety_reports;
    v_attachment_id uuid;
begin
    select * into v_report
      from public.safety_reports
     where id = p_report_id
       and reporter_id = auth.uid();
    if not found then raise exception 'Report not found'; end if;
    if p_mime_type not in ('image/jpeg', 'image/png', 'image/heic', 'application/pdf') then
        raise exception 'Unsupported evidence type';
    end if;
    if p_size_bytes not between 1 and 10485760 then
        raise exception 'Evidence file must be 10 MB or smaller';
    end if;
    if split_part(p_storage_path, '/', 1) <> v_report.support_case_id::text then
        raise exception 'Invalid evidence path';
    end if;
    if not exists (
        select 1 from storage.objects
         where bucket_id = 'case-attachments'
           and name = p_storage_path
           and owner_id = auth.uid()::text
    ) then raise exception 'Evidence upload not found'; end if;

    insert into public.case_attachments (
        case_id, uploader_id, storage_path, original_file_name,
        mime_type, size_bytes, access_class, retention_until
    )
    values (
        v_report.support_case_id, auth.uid(), p_storage_path,
        left(p_original_file_name, 255), p_mime_type, p_size_bytes,
        'safety_restricted', v_report.retention_until
    )
    returning id into v_attachment_id;

    insert into public.moderation_evidence (
        report_id, case_attachment_id, evidence_type, submitted_by_role,
        retention_until
    )
    values (
        v_report.id, v_attachment_id, 'reporter_attachment', 'reporter',
        v_report.retention_until
    );

    insert into public.case_events (
        case_id, event_type, visibility, actor_id, actor_role, message, metadata
    )
    values (
        v_report.support_case_id, 'attachment_added', 'internal',
        auth.uid(), 'requester', 'Private safety evidence added.',
        jsonb_build_object('attachment_id', v_attachment_id)
    );

    return v_attachment_id;
end;
$$;

revoke all on function public.register_safety_evidence(
    uuid, text, text, text, bigint
) from public, anon;
grant execute on function public.register_safety_evidence(
    uuid, text, text, text, bigint
) to authenticated;

-- A subject-facing endpoint exposes only active capability effects and approved
-- explanation. It never joins reports, evidence, reporter, or internal rationale.
create or replace function public.get_my_active_moderation_actions()
returns setof jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select public.moderation_action_json(a)
      from public.moderation_actions a
     where a.subject_user_id = auth.uid()
       and a.status = 'active'
       and (a.ends_at is null or a.ends_at > now())
       and a.action_type <> 'no_action'
     order by a.starts_at desc;
$$;

revoke all on function public.get_my_active_moderation_actions()
    from public, anon;
grant execute on function public.get_my_active_moderation_actions()
    to authenticated;
