-- Customer support and game-day incident foundation.
--
-- Security model:
--   * players never select the base case/event/incident tables;
--   * requester RPCs return an explicit user-safe projection only;
--   * internal notes, severity, ownership, SLA clocks, and evidence metadata are
--     available only through role-checked operations RPCs;
--   * every consequential mutation creates an append-only case event;
--   * attachments live in a private bucket and have no requester read policy.

create sequence if not exists public.support_case_number_seq;

create table if not exists public.support_staff_roles (
    user_id       uuid primary key references auth.users(id) on delete cascade,
    role          text not null check (role in (
                      'support_agent', 'senior_support', 'safety_moderator',
                      'finance', 'administrator'
                  )),
    active        boolean not null default true,
    assigned_by  uuid references auth.users(id) on delete set null,
    assigned_at  timestamptz not null default now(),
    updated_at   timestamptz not null default now()
);

create table if not exists public.support_settings (
    key           text primary key,
    integer_value integer,
    text_value    text,
    updated_at    timestamptz not null default now(),
    updated_by    uuid references auth.users(id) on delete set null
);

insert into public.support_settings (key, integer_value)
values
    ('reopen_window_hours', 168),
    ('support_agent_credit_limit_cents', 2500),
    ('senior_support_credit_limit_cents', 10000)
on conflict (key) do nothing;

create table if not exists public.support_cases (
    id                             uuid primary key default gen_random_uuid(),
    case_number                    text not null unique,
    requester_id                   uuid references auth.users(id) on delete set null,
    requester_reference            text,
    client_idempotency_key         uuid not null,
    category                       text not null check (category in (
                                       'payment_failed',
                                       'duplicate_or_unrecognized_charge',
                                       'refund_missing',
                                       'game_cancelled',
                                       'facility_closed_or_inaccessible',
                                       'incorrect_location_or_field',
                                       'host_absent_or_late',
                                       'cannot_find_game',
                                       'roster_or_waitlist_error',
                                       'calendar_or_notification_issue',
                                       'account_access',
                                       'privacy_or_deletion',
                                       'app_defect',
                                       'other_service',
                                       'harassment_or_bullying',
                                       'discrimination_or_hate',
                                       'threat_or_violence',
                                       'dangerous_or_reckless_play',
                                       'sexual_misconduct',
                                       'stalking_or_unwanted_contact',
                                       'fraud_or_impersonation',
                                       'suspected_underage_participant',
                                       'unsafe_facility_condition',
                                       'injury_or_medical_event',
                                       'weapons_drugs_or_prohibited_conduct',
                                       'other_safety'
                                   )),
    severity                       text not null check (severity in ('s0', 's1', 's2', 's3', 's4')),
    status                         text not null default 'new' check (status in (
                                       'new', 'triaged', 'waiting_user', 'in_progress',
                                       'escalated', 'resolved', 'closed'
                                   )),
    match_id                       uuid references public.matches(id) on delete set null,
    facility_id                    uuid references public.facilities(id) on delete set null,
    payment_id                     uuid references public.payments(id) on delete set null,
    booking_status_snapshot        text,
    assigned_team                  text not null check (assigned_team in (
                                       'general_support', 'payments', 'game_day',
                                       'trust_safety', 'privacy', 'engineering'
                                   )),
    assigned_user_id               uuid references auth.users(id) on delete set null,
    escalation_level               integer not null default 0 check (escalation_level between 0 and 10),
    subject                        text not null check (length(subject) between 3 and 160),
    description                    text not null check (length(description) between 10 and 10000),
    source                         text not null default 'ios' check (source in (
                                       'ios', 'web', 'email_import', 'internal'
                                   )),
    source_surface                 text not null default 'profile' check (source_surface in (
                                       'profile', 'game_detail', 'my_games', 'payment_history',
                                       'post_game', 'refund_failure'
                                   )),
    immediate_danger               boolean not null default false,
    occurred_at                    timestamptz,
    emergency_services_contacted   boolean,
    first_response_due_at          timestamptz,
    first_responded_at             timestamptz,
    resolution_due_at              timestamptz,
    next_escalation_at             timestamptz,
    resolution_code                text,
    user_visible_resolution        text,
    legal_hold                     boolean not null default false,
    retention_until                timestamptz,
    created_at                     timestamptz not null default now(),
    updated_at                     timestamptz not null default now(),
    resolved_at                    timestamptz,
    closed_at                      timestamptz
);

create unique index if not exists support_cases_requester_idempotency_idx
    on public.support_cases(requester_id, client_idempotency_key)
    where requester_id is not null;
create index if not exists support_cases_requester_history_idx
    on public.support_cases(requester_id, created_at desc);
create index if not exists support_cases_active_queue_idx
    on public.support_cases(severity, first_response_due_at, created_at)
    where status not in ('resolved', 'closed');
create index if not exists support_cases_match_idx
    on public.support_cases(match_id)
    where match_id is not null;
create index if not exists support_cases_facility_idx
    on public.support_cases(facility_id)
    where facility_id is not null;

create table if not exists public.case_events (
    id                 uuid primary key default gen_random_uuid(),
    case_id            uuid not null references public.support_cases(id) on delete restrict,
    event_type         text not null check (event_type in (
                           'created', 'assignment_changed', 'status_changed',
                           'severity_changed', 'internal_note', 'user_visible_message',
                           'information_requested', 'attachment_added',
                           'financial_remedy_requested', 'financial_remedy_completed',
                           'moderation_escalated', 'notification_queued',
                           'resolution', 'closed', 'reopened'
                       )),
    visibility         text not null check (visibility in ('internal', 'requester')),
    actor_id           uuid references auth.users(id) on delete set null,
    actor_role         text not null check (actor_role in (
                           'requester', 'support_agent', 'senior_support',
                           'safety_moderator', 'finance', 'administrator', 'system'
                       )),
    message            text check (message is null or length(message) <= 10000),
    old_value          text,
    new_value          text,
    metadata           jsonb not null default '{}'::jsonb,
    idempotency_key    uuid,
    created_at         timestamptz not null default now()
);

create unique index if not exists case_events_idempotency_idx
    on public.case_events(case_id, idempotency_key)
    where idempotency_key is not null;
create index if not exists case_events_timeline_idx
    on public.case_events(case_id, created_at, id);

create table if not exists public.case_attachments (
    id                  uuid primary key default gen_random_uuid(),
    case_id             uuid not null references public.support_cases(id) on delete restrict,
    event_id            uuid references public.case_events(id) on delete set null,
    uploader_id         uuid references auth.users(id) on delete set null,
    storage_path        text not null unique,
    original_file_name  text not null check (length(original_file_name) between 1 and 255),
    mime_type           text not null check (mime_type in (
                            'image/jpeg', 'image/png', 'image/heic', 'application/pdf'
                        )),
    size_bytes          bigint not null check (size_bytes between 1 and 10485760),
    sha256_hex          text check (sha256_hex is null or sha256_hex ~ '^[0-9a-f]{64}$'),
    scan_status         text not null default 'pending' check (scan_status in (
                            'pending', 'clean', 'rejected', 'unavailable'
                        )),
    access_class        text not null default 'support_private' check (access_class in (
                            'support_private', 'safety_restricted', 'legal_restricted'
                        )),
    legal_hold          boolean not null default false,
    retention_until     timestamptz,
    created_at          timestamptz not null default now()
);

create index if not exists case_attachments_case_idx
    on public.case_attachments(case_id, created_at);

create table if not exists public.incident_records (
    id                            uuid primary key default gen_random_uuid(),
    case_id                       uuid not null unique references public.support_cases(id) on delete restrict,
    incident_type                 text not null,
    occurred_at                   timestamptz,
    match_id                      uuid references public.matches(id) on delete set null,
    facility_id                   uuid references public.facilities(id) on delete set null,
    immediate_actions             text,
    emergency_services_contacted  boolean,
    injury_reported               boolean not null default false,
    external_reference            text,
    follow_up_required            boolean not null default true,
    owner_id                      uuid references auth.users(id) on delete set null,
    legal_hold                    boolean not null default false,
    created_at                    timestamptz not null default now(),
    updated_at                    timestamptz not null default now()
);

-- A durable bridge for Feature 4. Safety cases are never silently "sent" to a
-- moderation table that may not yet be deployed: they remain pending here until
-- an authorized worker links a moderation report and records completion.
create table if not exists public.support_escalation_outbox (
    id                    uuid primary key default gen_random_uuid(),
    case_id               uuid not null unique references public.support_cases(id) on delete restrict,
    destination           text not null default 'moderation' check (destination = 'moderation'),
    status                text not null default 'pending' check (status in (
                              'pending', 'processing', 'linked', 'failed'
                          )),
    moderation_report_id  uuid,
    attempt_count         integer not null default 0 check (attempt_count >= 0),
    last_error            text,
    created_at            timestamptz not null default now(),
    linked_at             timestamptz
);

create index if not exists support_escalation_pending_idx
    on public.support_escalation_outbox(created_at)
    where status in ('pending', 'failed');

-- Financial actions are requests, not direct ledger edits. An Edge Function must
-- execute the approved Stripe/game operation idempotently, then set the outcome.
create table if not exists public.support_remedy_requests (
    id                  uuid primary key default gen_random_uuid(),
    case_id             uuid not null references public.support_cases(id) on delete restrict,
    remedy_type         text not null check (remedy_type in (
                            'policy_refund', 'exception_refund', 'goodwill_credit',
                            'cancel_game', 'reconciliation_review'
                        )),
    payment_id          uuid references public.payments(id) on delete set null,
    amount_cents        integer check (amount_cents is null or amount_cents >= 0),
    reason              text not null check (length(reason) between 3 and 1000),
    policy_basis        text,
    status              text not null default 'requested' check (status in (
                            'requested', 'processing', 'completed', 'failed', 'rejected'
                        )),
    requested_by        uuid not null references auth.users(id) on delete restrict,
    idempotency_key     uuid not null unique,
    external_reference  text,
    last_error          text,
    requested_at        timestamptz not null default now(),
    completed_at        timestamptz
);

create index if not exists support_remedy_pending_idx
    on public.support_remedy_requests(requested_at)
    where status in ('requested', 'failed');

alter table public.support_staff_roles enable row level security;
alter table public.support_settings enable row level security;
alter table public.support_cases enable row level security;
alter table public.case_events enable row level security;
alter table public.case_attachments enable row level security;
alter table public.incident_records enable row level security;
alter table public.support_escalation_outbox enable row level security;
alter table public.support_remedy_requests enable row level security;

revoke all on table public.support_staff_roles from public, anon, authenticated;
revoke all on table public.support_settings from public, anon, authenticated;
revoke all on table public.support_cases from public, anon, authenticated;
revoke all on table public.case_events from public, anon, authenticated;
revoke all on table public.case_attachments from public, anon, authenticated;
revoke all on table public.incident_records from public, anon, authenticated;
revoke all on table public.support_escalation_outbox from public, anon, authenticated;
revoke all on table public.support_remedy_requests from public, anon, authenticated;

-- Role helpers are internal to policies/RPCs and are not callable by clients.
create or replace function public.support_role_for_user(p_user_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select case
        when exists (
            select 1 from public.profiles
             where id = p_user_id and is_admin is true
        ) then 'administrator'
        else (
            select role
              from public.support_staff_roles
             where user_id = p_user_id and active is true
        )
    end;
$$;

create or replace function public.is_support_operator()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.support_role_for_user(auth.uid()) is not null;
$$;

revoke all on function public.support_role_for_user(uuid) from public, anon, authenticated;
revoke all on function public.is_support_operator() from public, anon;
grant execute on function public.is_support_operator() to authenticated;

create or replace function public.owns_support_case(p_case_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (
        select 1
          from public.support_cases
         where id = p_case_id and requester_id = auth.uid()
    );
$$;

revoke all on function public.owns_support_case(uuid) from public, anon;
grant execute on function public.owns_support_case(uuid) to authenticated;

-- Private attachment bucket. The app does not expose attachment upload until the
-- allowed evidence/retention decision is approved, but the storage boundary is
-- safe to activate without making any object public.
insert into storage.buckets (
    id, name, public, file_size_limit, allowed_mime_types
)
values (
    'case-attachments',
    'case-attachments',
    false,
    10485760,
    array['image/jpeg', 'image/png', 'image/heic', 'application/pdf']
)
on conflict (id) do update
    set public = false,
        file_size_limit = excluded.file_size_limit,
        allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "requesters upload own case attachments" on storage.objects;
create policy "requesters upload own case attachments"
    on storage.objects for insert to authenticated
    with check (
        bucket_id = 'case-attachments'
        and (storage.foldername(name))[1] ~
            '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
        and public.owns_support_case(((storage.foldername(name))[1])::uuid)
    );

drop policy if exists "support operators read case attachments" on storage.objects;
create policy "support operators read case attachments"
    on storage.objects for select to authenticated
    using (
        bucket_id = 'case-attachments'
        and public.is_support_operator()
    );

-- Append-only means append-only even for privileged direct SQL clients.
create or replace function public.reject_case_event_mutation()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    raise exception 'Case events are append-only';
end;
$$;

drop trigger if exists case_events_append_only on public.case_events;
create trigger case_events_append_only
before update or delete on public.case_events
for each row execute function public.reject_case_event_mutation();

revoke all on function public.reject_case_event_mutation() from public, anon, authenticated;

create or replace function public.support_case_user_json(p_case public.support_cases)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'id', p_case.id,
        'case_number', p_case.case_number,
        'category', p_case.category,
        'status', p_case.status,
        'subject', p_case.subject,
        'match_id', p_case.match_id,
        'facility_id', p_case.facility_id,
        'payment_id', p_case.payment_id,
        'created_at', p_case.created_at,
        'updated_at', p_case.updated_at,
        'resolved_at', p_case.resolved_at,
        'user_visible_resolution', p_case.user_visible_resolution
    );
$$;

create or replace function public.support_case_operations_json(p_case public.support_cases)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'id', p_case.id,
        'case_number', p_case.case_number,
        'requester_id', p_case.requester_id,
        'category', p_case.category,
        'severity', p_case.severity,
        'status', p_case.status,
        'subject', p_case.subject,
        'description', p_case.description,
        'match_id', p_case.match_id,
        'facility_id', p_case.facility_id,
        'payment_id', p_case.payment_id,
        'assigned_team', p_case.assigned_team,
        'assigned_user_id', p_case.assigned_user_id,
        'escalation_level', p_case.escalation_level,
        'created_at', p_case.created_at,
        'updated_at', p_case.updated_at,
        'first_response_due_at', p_case.first_response_due_at,
        'resolution_due_at', p_case.resolution_due_at,
        'resolved_at', p_case.resolved_at
    );
$$;

revoke all on function public.support_case_user_json(public.support_cases)
    from public, anon, authenticated;
revoke all on function public.support_case_operations_json(public.support_cases)
    from public, anon, authenticated;

create or replace function public.create_support_case(
    p_idempotency_key uuid,
    p_category text,
    p_subject text,
    p_description text,
    p_immediate_danger boolean default false,
    p_occurred_at timestamptz default null,
    p_emergency_services_contacted boolean default null,
    p_match_id uuid default null,
    p_facility_id uuid default null,
    p_payment_id uuid default null,
    p_booking_status text default null,
    p_source_surface text default 'profile',
    p_platform text default 'ios'
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_user_id uuid := auth.uid();
    v_existing public.support_cases;
    v_case public.support_cases;
    v_severity text;
    v_team text;
    v_case_number text;
    v_context_match uuid;
    v_match_facility uuid;
    v_payment_match uuid;
    v_booking_status text;
    v_is_safety boolean;
begin
    if v_user_id is null then raise exception 'Not signed in'; end if;
    if p_idempotency_key is null then raise exception 'Idempotency key required'; end if;

    select * into v_existing
      from public.support_cases
     where requester_id = v_user_id
       and client_idempotency_key = p_idempotency_key;
    if found then return public.support_case_user_json(v_existing); end if;

    if (select count(*) from public.support_cases
         where requester_id = v_user_id
           and created_at > now() - interval '1 hour') >= 10 then
        raise exception 'Support request rate limit reached';
    end if;

    if p_category not in (
        'payment_failed', 'duplicate_or_unrecognized_charge', 'refund_missing',
        'game_cancelled', 'facility_closed_or_inaccessible',
        'incorrect_location_or_field', 'host_absent_or_late', 'cannot_find_game',
        'roster_or_waitlist_error', 'calendar_or_notification_issue',
        'account_access', 'privacy_or_deletion', 'app_defect', 'other_service',
        'harassment_or_bullying', 'discrimination_or_hate', 'threat_or_violence',
        'dangerous_or_reckless_play', 'sexual_misconduct',
        'stalking_or_unwanted_contact', 'fraud_or_impersonation',
        'suspected_underage_participant', 'unsafe_facility_condition',
        'injury_or_medical_event', 'weapons_drugs_or_prohibited_conduct',
        'other_safety'
    ) then raise exception 'Invalid support category'; end if;
    if length(trim(coalesce(p_subject, ''))) not between 3 and 160 then
        raise exception 'Subject must be 3 to 160 characters';
    end if;
    if length(trim(coalesce(p_description, ''))) not between 10 and 10000 then
        raise exception 'Description must be 10 to 10000 characters';
    end if;
    if p_source_surface not in (
        'profile', 'game_detail', 'my_games', 'payment_history',
        'post_game', 'refund_failure'
    ) then raise exception 'Invalid source surface'; end if;
    if p_platform not in ('ios', 'web') then raise exception 'Invalid platform'; end if;

    if p_payment_id is not null then
        select match_id into v_payment_match
          from public.payments
         where id = p_payment_id and player_id = v_user_id;
        if v_payment_match is null then raise exception 'Payment not available'; end if;
        if p_match_id is not null and p_match_id <> v_payment_match then
            raise exception 'Payment does not match game';
        end if;
    end if;

    v_context_match := coalesce(p_match_id, v_payment_match);

    if v_context_match is not null then
        select s.facility_id into v_match_facility
          from public.matches m
          join public.slots s on s.id = m.slot_id
         where m.id = v_context_match;
        if v_match_facility is null then raise exception 'Game not available'; end if;
        if p_facility_id is not null and p_facility_id <> v_match_facility then
            raise exception 'Facility does not match game';
        end if;
        select status into v_booking_status
          from public.reservations
         where match_id = v_context_match and player_id = v_user_id
         order by created_at desc
         limit 1;
    elsif p_facility_id is not null and not exists (
        select 1 from public.facilities where id = p_facility_id
    ) then
        raise exception 'Facility not available';
    end if;

    v_is_safety := p_category in (
        'harassment_or_bullying', 'discrimination_or_hate', 'threat_or_violence',
        'dangerous_or_reckless_play', 'sexual_misconduct',
        'stalking_or_unwanted_contact', 'fraud_or_impersonation',
        'suspected_underage_participant', 'unsafe_facility_condition',
        'injury_or_medical_event', 'weapons_drugs_or_prohibited_conduct',
        'other_safety'
    );

    v_severity := case
        when p_immediate_danger then 's0'
        when p_category in (
            'facility_closed_or_inaccessible', 'incorrect_location_or_field',
            'host_absent_or_late', 'cannot_find_game', 'threat_or_violence',
            'sexual_misconduct', 'injury_or_medical_event',
            'weapons_drugs_or_prohibited_conduct'
        ) then 's1'
        when p_category = 'other_service' then 's4'
        when p_category in (
            'calendar_or_notification_issue', 'account_access', 'app_defect'
        ) then 's3'
        else 's2'
    end;

    v_team := case
        when v_is_safety then 'trust_safety'
        when p_category in (
            'payment_failed', 'duplicate_or_unrecognized_charge', 'refund_missing'
        ) then 'payments'
        when p_category in (
            'facility_closed_or_inaccessible', 'incorrect_location_or_field',
            'host_absent_or_late', 'cannot_find_game', 'game_cancelled'
        ) then 'game_day'
        when p_category = 'privacy_or_deletion' then 'privacy'
        when p_category = 'app_defect' then 'engineering'
        else 'general_support'
    end;

    v_case_number := 'KR-' || to_char(now(), 'YYMMDD') || '-' ||
        lpad(nextval('public.support_case_number_seq')::text, 6, '0');

    insert into public.support_cases (
        case_number, requester_id, client_idempotency_key, category, severity,
        match_id, facility_id, payment_id, booking_status_snapshot,
        assigned_team, subject, description, source, source_surface,
        immediate_danger, occurred_at, emergency_services_contacted,
        first_response_due_at, resolution_due_at, next_escalation_at
    )
    values (
        v_case_number, v_user_id, p_idempotency_key, p_category, v_severity,
        v_context_match, coalesce(p_facility_id, v_match_facility), p_payment_id,
        coalesce(
            v_booking_status,
            nullif(left(trim(coalesce(p_booking_status, '')), 50), '')
        ),
        v_team, trim(p_subject), trim(p_description), p_platform, p_source_surface,
        coalesce(p_immediate_danger, false), p_occurred_at,
        p_emergency_services_contacted,
        now() + case v_severity
            when 's0' then interval '5 minutes'
            when 's1' then interval '15 minutes'
            when 's2' then interval '4 hours'
            when 's3' then interval '1 day'
            else interval '3 days'
        end,
        now() + case v_severity
            when 's0' then interval '1 hour'
            when 's1' then interval '4 hours'
            when 's2' then interval '2 days'
            when 's3' then interval '5 days'
            else interval '10 days'
        end,
        now() + case v_severity
            when 's0' then interval '5 minutes'
            when 's1' then interval '15 minutes'
            when 's2' then interval '4 hours'
            when 's3' then interval '1 day'
            else interval '3 days'
        end
    )
    returning * into v_case;

    insert into public.case_events (
        case_id, event_type, visibility, actor_id, actor_role, message,
        idempotency_key
    )
    values (
        v_case.id, 'created', 'requester', v_user_id, 'requester',
        'Your case was received.', p_idempotency_key
    );

    if v_is_safety then
        insert into public.support_escalation_outbox(case_id)
        values (v_case.id)
        on conflict (case_id) do nothing;
    end if;

    if v_is_safety or v_severity in ('s0', 's1') then
        insert into public.incident_records (
            case_id, incident_type, occurred_at, match_id, facility_id,
            emergency_services_contacted, injury_reported, legal_hold
        )
        values (
            v_case.id, p_category, p_occurred_at, v_context_match,
            coalesce(p_facility_id, v_match_facility),
            p_emergency_services_contacted,
            p_category = 'injury_or_medical_event',
            v_severity = 's0'
        )
        on conflict (case_id) do nothing;
    end if;

    return public.support_case_user_json(v_case);
end;
$$;

revoke all on function public.create_support_case(
    uuid, text, text, text, boolean, timestamptz, boolean,
    uuid, uuid, uuid, text, text, text
) from public, anon;
grant execute on function public.create_support_case(
    uuid, text, text, text, boolean, timestamptz, boolean,
    uuid, uuid, uuid, text, text, text
) to authenticated;

create or replace function public.list_my_support_cases()
returns setof jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select public.support_case_user_json(sc)
      from public.support_cases sc
     where sc.requester_id = auth.uid()
     order by sc.created_at desc
     limit 100;
$$;

revoke all on function public.list_my_support_cases() from public, anon;
grant execute on function public.list_my_support_cases() to authenticated;

create or replace function public.get_my_support_case(p_case_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    v_case public.support_cases;
begin
    select * into v_case
      from public.support_cases
     where id = p_case_id and requester_id = auth.uid();
    if not found then raise exception 'Case not found'; end if;

    return jsonb_build_object(
        'case', public.support_case_user_json(v_case),
        'events', coalesce((
            select jsonb_agg(jsonb_build_object(
                'id', e.id,
                'type', e.event_type,
                'message', e.message,
                'created_at', e.created_at
            ) order by e.created_at, e.id)
              from public.case_events e
             where e.case_id = v_case.id
               and e.visibility = 'requester'
        ), '[]'::jsonb)
    );
end;
$$;

revoke all on function public.get_my_support_case(uuid) from public, anon;
grant execute on function public.get_my_support_case(uuid) to authenticated;

create or replace function public.add_support_case_message(
    p_case_id uuid,
    p_message text,
    p_idempotency_key uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_event public.case_events;
begin
    if length(trim(coalesce(p_message, ''))) not between 1 and 10000 then
        raise exception 'Message must be 1 to 10000 characters';
    end if;
    if not exists (
        select 1 from public.support_cases
         where id = p_case_id
           and requester_id = auth.uid()
           and status not in ('closed')
    ) then raise exception 'Case not available'; end if;

    select * into v_event
      from public.case_events
     where case_id = p_case_id and idempotency_key = p_idempotency_key;
    if not found then
        insert into public.case_events (
            case_id, event_type, visibility, actor_id, actor_role,
            message, idempotency_key
        )
        values (
            p_case_id, 'user_visible_message', 'requester', auth.uid(),
            'requester', trim(p_message), p_idempotency_key
        )
        returning * into v_event;

        update public.support_cases
           set status = case when status = 'waiting_user' then 'in_progress' else status end,
               updated_at = now()
         where id = p_case_id;
    end if;

    return jsonb_build_object(
        'id', v_event.id,
        'type', v_event.event_type,
        'message', v_event.message,
        'created_at', v_event.created_at
    );
end;
$$;

revoke all on function public.add_support_case_message(uuid, text, uuid)
    from public, anon;
grant execute on function public.add_support_case_message(uuid, text, uuid)
    to authenticated;

create or replace function public.reopen_support_case(
    p_case_id uuid,
    p_reason text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_case public.support_cases;
    v_window integer;
begin
    select integer_value into v_window
      from public.support_settings where key = 'reopen_window_hours';
    v_window := coalesce(v_window, 168);

    select * into v_case
      from public.support_cases
     where id = p_case_id and requester_id = auth.uid()
     for update;
    if not found then raise exception 'Case not found'; end if;
    if v_case.status not in ('resolved', 'closed') then
        raise exception 'Only resolved or closed cases can be reopened';
    end if;
    if coalesce(v_case.resolved_at, v_case.closed_at, v_case.updated_at)
       < now() - make_interval(hours => v_window) then
        raise exception 'Reopen window has ended';
    end if;
    if length(trim(coalesce(p_reason, ''))) not between 3 and 1000 then
        raise exception 'Reopen reason must be 3 to 1000 characters';
    end if;

    update public.support_cases
       set status = 'in_progress',
           resolved_at = null,
           closed_at = null,
           user_visible_resolution = null,
           resolution_code = null,
           updated_at = now()
     where id = p_case_id
     returning * into v_case;

    insert into public.case_events (
        case_id, event_type, visibility, actor_id, actor_role, message
    )
    values (
        p_case_id, 'reopened', 'requester', auth.uid(), 'requester', trim(p_reason)
    );

    return public.support_case_user_json(v_case);
end;
$$;

revoke all on function public.reopen_support_case(uuid, text) from public, anon;
grant execute on function public.reopen_support_case(uuid, text) to authenticated;

create or replace function public.list_support_operations_queue()
returns setof jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.is_support_operator() then
        raise exception 'Support operations role required';
    end if;
    return query
        select public.support_case_operations_json(sc)
          from public.support_cases sc
         where sc.status not in ('resolved', 'closed')
         order by
             case sc.severity
                 when 's0' then 0 when 's1' then 1 when 's2' then 2
                 when 's3' then 3 else 4
             end,
             sc.first_response_due_at,
             sc.created_at
         limit 200;
end;
$$;

revoke all on function public.list_support_operations_queue()
    from public, anon;
grant execute on function public.list_support_operations_queue()
    to authenticated;

create or replace function public.get_support_operations_case(p_case_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    v_case public.support_cases;
begin
    if not public.is_support_operator() then
        raise exception 'Support operations role required';
    end if;
    select * into v_case from public.support_cases where id = p_case_id;
    if not found then raise exception 'Case not found'; end if;

    return jsonb_build_object(
        'case', public.support_case_operations_json(v_case),
        'events', coalesce((
            select jsonb_agg(jsonb_build_object(
                'id', e.id,
                'event_type', e.event_type,
                'visibility', e.visibility,
                'actor_role', e.actor_role,
                'message', e.message,
                'old_value', e.old_value,
                'new_value', e.new_value,
                'created_at', e.created_at
            ) order by e.created_at, e.id)
              from public.case_events e
             where e.case_id = v_case.id
        ), '[]'::jsonb)
    );
end;
$$;

revoke all on function public.get_support_operations_case(uuid)
    from public, anon;
grant execute on function public.get_support_operations_case(uuid)
    to authenticated;

create or replace function public.operate_support_case(
    p_case_id uuid,
    p_action text,
    p_value text default null,
    p_message text default null,
    p_idempotency_key uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_user_id uuid := auth.uid();
    v_role text := public.support_role_for_user(auth.uid());
    v_case public.support_cases;
    v_old text;
    v_latest_resolution text;
begin
    if v_role is null then raise exception 'Support operations role required'; end if;
    select * into v_case from public.support_cases
     where id = p_case_id for update;
    if not found then raise exception 'Case not found'; end if;

    if p_idempotency_key is not null and exists (
        select 1 from public.case_events
         where case_id = p_case_id and idempotency_key = p_idempotency_key
    ) then
        return public.support_case_operations_json(v_case);
    end if;

    if p_action = 'assign_self' then
        v_old := v_case.assigned_user_id::text;
        update public.support_cases
           set assigned_user_id = v_user_id, updated_at = now()
         where id = p_case_id returning * into v_case;
        insert into public.case_events (
            case_id, event_type, visibility, actor_id, actor_role,
            old_value, new_value, idempotency_key
        ) values (
            p_case_id, 'assignment_changed', 'internal', v_user_id, v_role,
            v_old, v_user_id::text, p_idempotency_key
        );
    elsif p_action = 'set_severity' then
        if p_value not in ('s0', 's1', 's2', 's3', 's4') then
            raise exception 'Invalid severity';
        end if;
        if p_value in ('s0', 's1')
           and v_role not in ('senior_support', 'safety_moderator', 'administrator') then
            raise exception 'Senior safety authority required';
        end if;
        v_old := v_case.severity;
        update public.support_cases
           set severity = p_value,
               assigned_team = case
                   when p_value in ('s0', 's1') and assigned_team = 'general_support'
                       then 'game_day'
                   else assigned_team
               end,
               updated_at = now()
         where id = p_case_id returning * into v_case;
        insert into public.case_events (
            case_id, event_type, visibility, actor_id, actor_role,
            old_value, new_value, idempotency_key
        ) values (
            p_case_id, 'severity_changed', 'internal', v_user_id, v_role,
            v_old, p_value, p_idempotency_key
        );
    elsif p_action = 'set_status' then
        if p_value not in (
            'new', 'triaged', 'waiting_user', 'in_progress',
            'escalated', 'resolved', 'closed'
        ) then raise exception 'Invalid status'; end if;
        if p_value in ('escalated', 'resolved', 'closed')
           and v_role not in ('senior_support', 'safety_moderator', 'administrator') then
            raise exception 'Senior support authority required';
        end if;
        if p_value = 'resolved' then
            select message into v_latest_resolution
              from public.case_events
             where case_id = p_case_id
               and visibility = 'requester'
               and actor_role <> 'requester'
               and message is not null
             order by created_at desc
             limit 1;
            if v_latest_resolution is null then
                raise exception 'Send a requester-visible resolution before resolving';
            end if;
        end if;
        if p_value = 'closed' and v_case.status <> 'resolved' then
            raise exception 'Resolve the case before closing it';
        end if;
        v_old := v_case.status;
        update public.support_cases
           set status = p_value,
               first_responded_at = case
                   when first_responded_at is null and p_value <> 'new' then now()
                   else first_responded_at
               end,
               resolved_at = case
                   when p_value = 'resolved' then now()
                   when p_value not in ('resolved', 'closed') then null
                   else resolved_at
               end,
               closed_at = case when p_value = 'closed' then now() else closed_at end,
               resolution_code = case when p_value = 'resolved' then 'handled' else resolution_code end,
               user_visible_resolution = case
                   when p_value = 'resolved' then v_latest_resolution
                   else user_visible_resolution
               end,
               updated_at = now()
         where id = p_case_id returning * into v_case;
        insert into public.case_events (
            case_id, event_type, visibility, actor_id, actor_role,
            message, old_value, new_value, idempotency_key
        ) values (
            p_case_id,
            case when p_value = 'resolved' then 'resolution'
                 when p_value = 'closed' then 'closed'
                 else 'status_changed' end,
            'requester', v_user_id, v_role,
            case when p_value in ('resolved', 'closed')
                 then v_case.user_visible_resolution
                 else 'Case status changed to ' || replace(p_value, '_', ' ') end,
            v_old, p_value, p_idempotency_key
        );
    elsif p_action = 'escalate' then
        update public.support_cases
           set escalation_level = least(escalation_level + 1, 10),
               status = 'escalated',
               assigned_team = case
                   when category in (
                       'harassment_or_bullying', 'discrimination_or_hate',
                       'threat_or_violence', 'dangerous_or_reckless_play',
                       'sexual_misconduct', 'stalking_or_unwanted_contact',
                       'fraud_or_impersonation', 'suspected_underage_participant',
                       'unsafe_facility_condition', 'injury_or_medical_event',
                       'weapons_drugs_or_prohibited_conduct', 'other_safety'
                   ) then 'trust_safety'
                   else assigned_team
               end,
               updated_at = now()
         where id = p_case_id returning * into v_case;
        insert into public.case_events (
            case_id, event_type, visibility, actor_id, actor_role,
            message, new_value, idempotency_key
        ) values (
            p_case_id, 'moderation_escalated', 'internal', v_user_id, v_role,
            'Case escalated', v_case.escalation_level::text, p_idempotency_key
        );
        if v_case.assigned_team = 'trust_safety' then
            insert into public.support_escalation_outbox(case_id)
            values (p_case_id)
            on conflict (case_id) do update
                set status = case
                    when public.support_escalation_outbox.status = 'linked'
                        then public.support_escalation_outbox.status
                    else 'pending'
                end;
        end if;
    elsif p_action in ('user_message', 'internal_note') then
        if length(trim(coalesce(p_message, ''))) not between 1 and 10000 then
            raise exception 'Message must be 1 to 10000 characters';
        end if;
        insert into public.case_events (
            case_id, event_type, visibility, actor_id, actor_role,
            message, idempotency_key
        ) values (
            p_case_id,
            case when p_action = 'user_message'
                 then 'user_visible_message' else 'internal_note' end,
            case when p_action = 'user_message' then 'requester' else 'internal' end,
            v_user_id, v_role, trim(p_message), p_idempotency_key
        );
        update public.support_cases
           set first_responded_at = coalesce(first_responded_at, now()),
               status = case
                   when p_action = 'user_message' and status = 'new'
                       then 'in_progress'
                   else status
               end,
               updated_at = now()
         where id = p_case_id returning * into v_case;
    else
        raise exception 'Unsupported support operation';
    end if;

    return public.support_case_operations_json(v_case);
end;
$$;

revoke all on function public.operate_support_case(
    uuid, text, text, text, uuid
) from public, anon;
grant execute on function public.operate_support_case(
    uuid, text, text, text, uuid
) to authenticated;

create or replace function public.admin_set_support_role(
    p_email text,
    p_role text,
    p_active boolean default true
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_target uuid;
begin
    if not public.is_admin() then raise exception 'Administrator access required'; end if;
    if p_role not in (
        'support_agent', 'senior_support', 'safety_moderator',
        'finance', 'administrator'
    ) then raise exception 'Invalid support role'; end if;
    select id into v_target from auth.users
     where lower(email) = lower(trim(p_email));
    if v_target is null then raise exception 'User not found'; end if;

    insert into public.support_staff_roles (
        user_id, role, active, assigned_by
    ) values (
        v_target, p_role, coalesce(p_active, true), auth.uid()
    )
    on conflict (user_id) do update
       set role = excluded.role,
           active = excluded.active,
           assigned_by = auth.uid(),
           updated_at = now();
end;
$$;

revoke all on function public.admin_set_support_role(text, text, boolean)
    from public, anon;
grant execute on function public.admin_set_support_role(text, text, boolean)
    to authenticated;

create or replace function public.request_support_remedy(
    p_case_id uuid,
    p_remedy_type text,
    p_amount_cents integer,
    p_reason text,
    p_policy_basis text,
    p_idempotency_key uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_role text := public.support_role_for_user(auth.uid());
    v_case public.support_cases;
    v_limit integer;
    v_id uuid;
begin
    if v_role is null then raise exception 'Support operations role required'; end if;
    if p_remedy_type not in (
        'policy_refund', 'exception_refund', 'goodwill_credit',
        'cancel_game', 'reconciliation_review'
    ) then raise exception 'Invalid remedy'; end if;
    if length(trim(coalesce(p_reason, ''))) not between 3 and 1000 then
        raise exception 'Reason required';
    end if;
    select * into v_case from public.support_cases where id = p_case_id;
    if not found then raise exception 'Case not found'; end if;

    if p_remedy_type in ('exception_refund', 'cancel_game')
       and v_role not in ('senior_support', 'finance', 'administrator') then
        raise exception 'Senior or finance authority required';
    end if;
    if p_remedy_type = 'goodwill_credit' then
        select integer_value into v_limit
          from public.support_settings
         where key = case
             when v_role = 'support_agent' then 'support_agent_credit_limit_cents'
             else 'senior_support_credit_limit_cents'
         end;
        if coalesce(p_amount_cents, 0) > coalesce(v_limit, 0)
           and v_role <> 'administrator' then
            raise exception 'Credit limit exceeded';
        end if;
    end if;
    if p_remedy_type in ('policy_refund', 'exception_refund')
       and v_case.payment_id is null then
        raise exception 'Case has no payment context';
    end if;

    insert into public.support_remedy_requests (
        case_id, remedy_type, payment_id, amount_cents, reason,
        policy_basis, requested_by, idempotency_key
    )
    values (
        p_case_id, p_remedy_type, v_case.payment_id, p_amount_cents,
        trim(p_reason), nullif(trim(coalesce(p_policy_basis, '')), ''),
        auth.uid(), p_idempotency_key
    )
    on conflict (idempotency_key) do update
        set idempotency_key = excluded.idempotency_key
    returning id into v_id;

    insert into public.case_events (
        case_id, event_type, visibility, actor_id, actor_role,
        message, metadata, idempotency_key
    )
    values (
        p_case_id, 'financial_remedy_requested', 'internal', auth.uid(), v_role,
        trim(p_reason),
        jsonb_build_object(
            'remedy_request_id', v_id,
            'remedy_type', p_remedy_type,
            'amount_cents', p_amount_cents,
            'policy_basis', p_policy_basis
        ),
        p_idempotency_key
    )
    on conflict (case_id, idempotency_key)
        where idempotency_key is not null do nothing;

    return v_id;
end;
$$;

revoke all on function public.request_support_remedy(
    uuid, text, integer, text, text, uuid
) from public, anon;
grant execute on function public.request_support_remedy(
    uuid, text, integer, text, text, uuid
) to authenticated;

create or replace function public.register_case_attachment(
    p_case_id uuid,
    p_storage_path text,
    p_original_file_name text,
    p_mime_type text,
    p_size_bytes bigint,
    p_sha256_hex text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_id uuid;
    v_event_id uuid;
begin
    if not exists (
        select 1 from public.support_cases
         where id = p_case_id and requester_id = auth.uid()
    ) then raise exception 'Case not available'; end if;
    if p_storage_path !~ ('^' || p_case_id::text || '/[0-9a-fA-F-]{36}/[^/]+$') then
        raise exception 'Invalid attachment path';
    end if;
    if p_mime_type not in (
        'image/jpeg', 'image/png', 'image/heic', 'application/pdf'
    ) or p_size_bytes not between 1 and 10485760 then
        raise exception 'Unsupported attachment';
    end if;
    if not exists (
        select 1 from storage.objects
         where bucket_id = 'case-attachments' and name = p_storage_path
    ) then raise exception 'Attachment upload not found'; end if;

    insert into public.case_events (
        case_id, event_type, visibility, actor_id, actor_role,
        message, metadata
    ) values (
        p_case_id, 'attachment_added', 'internal', auth.uid(), 'requester',
        'Requester added an attachment.',
        jsonb_build_object('mime_type', p_mime_type, 'size_bytes', p_size_bytes)
    )
    returning id into v_event_id;

    insert into public.case_attachments (
        case_id, event_id, uploader_id, storage_path, original_file_name,
        mime_type, size_bytes, sha256_hex
    )
    values (
        p_case_id, v_event_id, auth.uid(), p_storage_path,
        left(p_original_file_name, 255), p_mime_type, p_size_bytes,
        lower(p_sha256_hex)
    )
    returning id into v_id;
    return v_id;
end;
$$;

revoke all on function public.register_case_attachment(
    uuid, text, text, text, bigint, text
) from public, anon;
grant execute on function public.register_case_attachment(
    uuid, text, text, text, bigint, text
) to authenticated;

-- Extend the existing durable APNs outbox with one deliberately neutral support
-- event. No allegation, category, severity, or subject appears on the lock screen.
alter table public.push_notification_outbox
    drop constraint if exists push_notification_outbox_event_type_check;
alter table public.push_notification_outbox
    add constraint push_notification_outbox_event_type_check check (event_type in (
        'waitlist_offer',
        'waitlist_offer_expired',
        'spot_confirmed',
        'game_locked_in',
        'game_cancelled',
        'refund_completed',
        'refund_failed',
        'game_reminder_24h',
        'game_reminder_2h',
        'support_case_updated'
    ));

create or replace function public.enqueue_support_case_notification()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_case public.support_cases;
begin
    if new.visibility <> 'requester'
       or new.actor_role = 'requester'
       or new.event_type not in (
           'status_changed', 'user_visible_message', 'information_requested',
           'resolution', 'closed', 'reopened'
       ) then
        return new;
    end if;

    select * into v_case from public.support_cases where id = new.case_id;
    if v_case.requester_id is not null then
        perform public.enqueue_push_notification(
            v_case.requester_id,
            'support_case_updated',
            v_case.match_id,
            'Your support case has an update',
            'Open kickr to view the latest case status.',
            'support_case_updated:' || new.id::text,
            now(),
            now() + interval '7 days'
        );
    end if;
    return new;
end;
$$;

drop trigger if exists case_events_enqueue_notification on public.case_events;
create trigger case_events_enqueue_notification
after insert on public.case_events
for each row execute function public.enqueue_support_case_notification();

revoke all on function public.enqueue_support_case_notification()
    from public, anon, authenticated;

-- Server-only observability views for alerting jobs and the web operations handoff.
create or replace view public.support_stuck_urgent_cases
with (security_invoker = true)
as
select
    id,
    case_number,
    severity,
    status,
    assigned_team,
    assigned_user_id,
    first_response_due_at,
    next_escalation_at,
    extract(epoch from (now() - first_response_due_at))::bigint as overdue_seconds
from public.support_cases
where severity in ('s0', 's1')
  and status not in ('resolved', 'closed')
  and first_responded_at is null
  and first_response_due_at < now();

revoke all on table public.support_stuck_urgent_cases
    from public, anon, authenticated;

create or replace view public.support_case_metrics_daily
with (security_invoker = true)
as
select
    date_trunc('day', sc.created_at)::date as metric_date,
    sc.category,
    sc.severity,
    sc.assigned_team,
    sc.facility_id,
    count(*) as case_count,
    count(*) filter (where sc.status in ('resolved', 'closed')) as resolved_count,
    count(*) filter (where sc.escalation_level > 0) as escalated_count,
    count(*) filter (
        where sc.first_responded_at is null
          and sc.first_response_due_at < now()
          and sc.status not in ('resolved', 'closed')
    ) as overdue_count,
    percentile_cont(0.5) within group (
        order by extract(epoch from (sc.first_responded_at - sc.created_at))
    ) filter (where sc.first_responded_at is not null)
        as median_first_response_seconds,
    percentile_cont(0.5) within group (
        order by extract(epoch from (sc.resolved_at - sc.created_at))
    ) filter (where sc.resolved_at is not null)
        as median_resolution_seconds
from public.support_cases sc
group by
    date_trunc('day', sc.created_at)::date,
    sc.category,
    sc.severity,
    sc.assigned_team,
    sc.facility_id;

revoke all on table public.support_case_metrics_daily
    from public, anon, authenticated;
