-- PARKED: superseded by app-bundled documents with no publication gate.
-- Feature 2: counsel-gated legal publication, immutable acceptance evidence,
-- material re-consent, and account-deletion request status.
--
-- No legal body is seeded as published. Production remains deliberately blocked
-- until counsel-approved content and every launch control below are supplied.

create extension if not exists pgcrypto with schema extensions;

-- ---------------------------------------------------------------------------
-- Authoritative legal-document lifecycle
-- ---------------------------------------------------------------------------

create table if not exists public.legal_documents (
    id                      uuid primary key default gen_random_uuid(),
    document_identifier     text not null,
    audience                text not null check (audience in ('player', 'host', 'facility')),
    title                   text not null,
    version                 text not null,
    body_markdown           text not null,
    content_checksum        text generated always as
        (encode(extensions.digest(convert_to(body_markdown, 'UTF8'), 'sha256'), 'hex')) stored,
    app_content_checksum    text not null,
    web_content_checksum    text not null,
    status                  text not null default 'draft'
                            check (status in ('draft', 'approved', 'published', 'superseded')),
    effective_at            timestamptz,
    published_at            timestamptz,
    last_updated_at         timestamptz not null default now(),
    requires_acceptance     boolean not null default false,
    requires_reconsent      boolean not null default false,
    contact_method          text,
    contact_ready           boolean not null default false,
    product_controls_ready  boolean not null default false,
    unresolved_decisions    text[] not null default '{}',
    approval_reference      text,
    approved_by             uuid,
    approval_timestamp      timestamptz,
    supersedes_id           uuid references public.legal_documents(id) on delete restrict,
    created_at              timestamptz not null default now(),
    created_by              uuid,
    constraint legal_documents_identifier_version_unique
        unique (document_identifier, version),
    constraint legal_documents_semantic_version
        check (version ~ '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?$'),
    constraint legal_documents_reconsent_requires_acceptance
        check (not requires_reconsent or requires_acceptance)
);

create unique index if not exists legal_documents_one_published_identifier
    on public.legal_documents(document_identifier)
    where status = 'published';

create index if not exists legal_documents_current_idx
    on public.legal_documents(audience, status, effective_at);

alter table public.legal_documents enable row level security;

drop policy if exists "public reads effective legal publications" on public.legal_documents;
create policy "public reads effective legal publications"
    on public.legal_documents
    for select
    to anon, authenticated
    using (status = 'published' and effective_at <= now());

drop policy if exists "admins read legal lifecycle" on public.legal_documents;
create policy "admins read legal lifecycle"
    on public.legal_documents
    for select
    to authenticated
    using (public.is_admin());

revoke insert, update, delete on public.legal_documents from anon, authenticated;

create or replace function public.protect_published_legal_document()
returns trigger
language plpgsql
set search_path = public
as $$
begin
    if old.status = 'published' and (
        new.document_identifier is distinct from old.document_identifier
        or new.audience is distinct from old.audience
        or new.title is distinct from old.title
        or new.version is distinct from old.version
        or new.body_markdown is distinct from old.body_markdown
        or new.app_content_checksum is distinct from old.app_content_checksum
        or new.web_content_checksum is distinct from old.web_content_checksum
        or new.effective_at is distinct from old.effective_at
        or new.requires_acceptance is distinct from old.requires_acceptance
        or new.requires_reconsent is distinct from old.requires_reconsent
        or new.contact_method is distinct from old.contact_method
        or new.approval_reference is distinct from old.approval_reference
        or new.approved_by is distinct from old.approved_by
        or new.approval_timestamp is distinct from old.approval_timestamp
    ) then
        raise exception 'published legal documents are immutable; publish a new semantic version'
            using errcode = '55000';
    end if;
    return new;
end;
$$;

drop trigger if exists legal_documents_protect_published on public.legal_documents;
create trigger legal_documents_protect_published
before update on public.legal_documents
for each row execute function public.protect_published_legal_document();

create table if not exists public.legal_publication_audit (
    id                  uuid primary key default gen_random_uuid(),
    legal_document_id   uuid not null references public.legal_documents(id) on delete restrict,
    document_identifier text not null,
    version             text not null,
    old_status          text,
    new_status          text not null,
    content_checksum    text not null,
    actor_id            uuid,
    reason              text not null,
    occurred_at         timestamptz not null default now()
);

alter table public.legal_publication_audit enable row level security;

drop policy if exists "admins read legal publication audit" on public.legal_publication_audit;
create policy "admins read legal publication audit"
    on public.legal_publication_audit
    for select
    to authenticated
    using (public.is_admin());

revoke insert, update, delete on public.legal_publication_audit from anon, authenticated;

-- Global launch controls. Evidence is intentionally empty and unsatisfied.
create table if not exists public.legal_release_controls (
    control_key       text primary key,
    is_required       boolean not null default true,
    is_satisfied      boolean not null default false,
    evidence_reference text,
    approved_by       uuid,
    approved_at       timestamptz,
    updated_at        timestamptz not null default now(),
    constraint legal_release_control_evidence
        check (
            not is_satisfied
            or (
                nullif(trim(evidence_reference), '') is not null
                and approved_by is not null
                and approved_at is not null
            )
        )
);

insert into public.legal_release_controls (control_key)
values
    ('operating_model_characterization_approved'),
    ('host_classification_and_compensation_approved'),
    ('facility_agreement_and_compensation_approved'),
    ('early_stoppage_refund_rule_operational'),
    ('insurance_requirements_approved'),
    ('dmca_and_legal_notice_details_approved'),
    ('retention_schedule_operational'),
    ('account_deletion_policy_operational'),
    ('refund_policy_parity_verified'),
    ('support_contacts_operational'),
    ('safety_contacts_operational'),
    ('facility_b2b_contract_workflow_operational')
on conflict (control_key) do nothing;

alter table public.legal_release_controls enable row level security;

drop policy if exists "admins read legal release controls" on public.legal_release_controls;
create policy "admins read legal release controls"
    on public.legal_release_controls
    for select
    to authenticated
    using (public.is_admin());

revoke insert, update, delete on public.legal_release_controls from anon, authenticated;

create table if not exists public.legal_release_control_audit (
    id                 uuid primary key default gen_random_uuid(),
    control_key        text not null,
    old_satisfied      boolean not null,
    new_satisfied      boolean not null,
    evidence_reference text,
    actor_id           uuid not null,
    occurred_at        timestamptz not null default now()
);

alter table public.legal_release_control_audit enable row level security;

drop policy if exists "admins read legal release control audit"
    on public.legal_release_control_audit;
create policy "admins read legal release control audit"
    on public.legal_release_control_audit
    for select
    to authenticated
    using (public.is_admin());

revoke insert, update, delete on public.legal_release_control_audit
    from anon, authenticated;

create or replace function public.set_legal_release_control(
    p_control_key text,
    p_is_satisfied boolean,
    p_evidence_reference text
)
returns public.legal_release_controls
language plpgsql
security definer
set search_path = public
as $$
declare
    v_old public.legal_release_controls;
    v_new public.legal_release_controls;
begin
    if not public.is_admin() then
        raise exception 'administrator access required' using errcode = '42501';
    end if;
    if p_is_satisfied and nullif(trim(p_evidence_reference), '') is null then
        raise exception 'evidence is required to satisfy a release control'
            using errcode = '22023';
    end if;

    select * into v_old
    from public.legal_release_controls
    where control_key = p_control_key
    for update;

    if v_old.control_key is null then
        raise exception 'unknown legal release control: %', p_control_key
            using errcode = '22023';
    end if;

    update public.legal_release_controls
    set is_satisfied = p_is_satisfied,
        evidence_reference = case
            when p_is_satisfied then trim(p_evidence_reference)
            else null
        end,
        approved_by = case when p_is_satisfied then auth.uid() else null end,
        approved_at = case when p_is_satisfied then now() else null end,
        updated_at = now()
    where control_key = p_control_key
    returning * into v_new;

    insert into public.legal_release_control_audit (
        control_key,
        old_satisfied,
        new_satisfied,
        evidence_reference,
        actor_id
    )
    values (
        v_new.control_key,
        v_old.is_satisfied,
        v_new.is_satisfied,
        v_new.evidence_reference,
        auth.uid()
    );

    return v_new;
end;
$$;

revoke all on function public.set_legal_release_control(text, boolean, text)
    from public, anon;
grant execute on function public.set_legal_release_control(text, boolean, text)
    to authenticated;

create or replace function public.approve_legal_document(
    p_legal_document_id uuid,
    p_approval_reference text
)
returns public.legal_documents
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
    v_row public.legal_documents;
begin
    if not public.is_admin() then
        raise exception 'administrator access required' using errcode = '42501';
    end if;
    if nullif(trim(p_approval_reference), '') is null then
        raise exception 'an approval reference is required' using errcode = '22023';
    end if;

    select * into v_row
    from public.legal_documents
    where id = p_legal_document_id
    for update;

    if v_row.id is null then
        raise exception 'legal document not found' using errcode = 'P0002';
    end if;
    if v_row.status <> 'draft' then
        raise exception 'only a draft may be approved' using errcode = '55000';
    end if;
    if cardinality(v_row.unresolved_decisions) > 0 then
        raise exception 'unresolved counsel inputs remain' using errcode = '55000';
    end if;
    if regexp_replace(
        v_row.body_markdown,
        '\[[^][]+\]\([^)]+\)',
        '',
        'g'
    ) ~ '\[[^][]+\]' then
        raise exception 'bracketed placeholder text remains in the document body'
            using errcode = '55000';
    end if;
    if v_row.app_content_checksum <> v_row.content_checksum
       or v_row.web_content_checksum <> v_row.content_checksum then
        raise exception 'app, website, and canonical checksums must match'
            using errcode = '55000';
    end if;
    if nullif(trim(v_row.contact_method), '') is null or not v_row.contact_ready then
        raise exception 'an owned operational contact is required' using errcode = '55000';
    end if;
    if not v_row.product_controls_ready then
        raise exception 'referenced product controls are not operational' using errcode = '55000';
    end if;

    update public.legal_documents
    set status = 'approved',
        approval_reference = trim(p_approval_reference),
        approved_by = auth.uid(),
        approval_timestamp = now(),
        last_updated_at = now()
    where id = p_legal_document_id
    returning * into v_row;

    insert into public.legal_publication_audit (
        legal_document_id, document_identifier, version, old_status, new_status,
        content_checksum, actor_id, reason
    )
    values (
        v_row.id, v_row.document_identifier, v_row.version, 'draft', 'approved',
        v_row.content_checksum, auth.uid(),
        'Approval reference: ' || trim(p_approval_reference)
    );

    return v_row;
end;
$$;

create or replace function public.publish_legal_document(
    p_legal_document_id uuid,
    p_reason text
)
returns public.legal_documents
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
    v_row public.legal_documents;
    v_superseded public.legal_documents;
    v_missing_controls text[];
begin
    if not public.is_admin() then
        raise exception 'administrator access required' using errcode = '42501';
    end if;
    if nullif(trim(p_reason), '') is null then
        raise exception 'a publication reason is required' using errcode = '22023';
    end if;

    select array_agg(control_key order by control_key)
    into v_missing_controls
    from public.legal_release_controls
    where is_required and not is_satisfied;

    if cardinality(v_missing_controls) > 0 then
        raise exception 'legal publication controls remain unsatisfied: %', v_missing_controls
            using errcode = '55000';
    end if;
    if not exists (
        select 1
        from public.account_deletion_policy_config
        where singleton_id and is_publication_ready
    ) then
        raise exception 'the approved account-deletion policy is not operational'
            using errcode = '55000';
    end if;

    select * into v_row
    from public.legal_documents
    where id = p_legal_document_id
    for update;

    if v_row.id is null then
        raise exception 'legal document not found' using errcode = 'P0002';
    end if;
    if v_row.status <> 'approved' then
        raise exception 'only an approved document may be published' using errcode = '55000';
    end if;
    if v_row.version !~ '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$' then
        raise exception 'published documents require a stable semantic version'
            using errcode = '55000';
    end if;
    if v_row.effective_at is null then
        raise exception 'an effective date is required' using errcode = '55000';
    end if;

    for v_superseded in
        select *
        from public.legal_documents
        where document_identifier = v_row.document_identifier
          and status = 'published'
          and id <> v_row.id
        for update
    loop
        update public.legal_documents
        set status = 'superseded', last_updated_at = now()
        where id = v_superseded.id;

        insert into public.legal_publication_audit (
            legal_document_id, document_identifier, version, old_status, new_status,
            content_checksum, actor_id, reason
        )
        values (
            v_superseded.id,
            v_superseded.document_identifier,
            v_superseded.version,
            'published',
            'superseded',
            v_superseded.content_checksum,
            auth.uid(),
            'Superseded by ' || v_row.version
        );
    end loop;

    update public.legal_documents
    set status = 'published',
        published_at = now(),
        last_updated_at = now()
    where id = p_legal_document_id
    returning * into v_row;

    insert into public.legal_publication_audit (
        legal_document_id, document_identifier, version, old_status, new_status,
        content_checksum, actor_id, reason
    )
    values (
        v_row.id, v_row.document_identifier, v_row.version, 'approved', 'published',
        v_row.content_checksum, auth.uid(), trim(p_reason)
    );

    return v_row;
end;
$$;

revoke all on function public.approve_legal_document(uuid, text) from public, anon;
revoke all on function public.publish_legal_document(uuid, text) from public, anon;
grant execute on function public.approve_legal_document(uuid, text) to authenticated;
grant execute on function public.publish_legal_document(uuid, text) to authenticated;

drop view if exists public.current_legal_documents;
create view public.current_legal_documents
with (security_invoker = true)
as
select
    id,
    document_identifier,
    title,
    version,
    effective_at,
    published_at,
    last_updated_at,
    content_checksum,
    app_content_checksum,
    web_content_checksum,
    requires_acceptance,
    requires_reconsent,
    contact_method,
    approval_timestamp,
    contact_ready,
    product_controls_ready
from public.legal_documents
where audience = 'player'
  and status = 'published'
  and effective_at <= now();

grant select on public.current_legal_documents to anon, authenticated;

-- ---------------------------------------------------------------------------
-- Extend legacy acceptance evidence and replace the client-version RPC.
-- ---------------------------------------------------------------------------

alter table public.terms_acceptances
    add column if not exists legal_document_id uuid
        references public.legal_documents(id) on delete restrict,
    add column if not exists document_checksum text,
    add column if not exists consent_flow_version text,
    add column if not exists request_metadata jsonb not null default '{}'::jsonb;

alter table public.terms_acceptances
    alter column user_id drop not null;

alter table public.terms_acceptances
    drop constraint if exists terms_acceptances_user_id_fkey;

alter table public.terms_acceptances
    add constraint terms_acceptances_user_id_fkey
    foreign key (user_id) references auth.users(id) on delete set null;

alter table public.terms_acceptances
    drop constraint if exists terms_acceptances_document_check;

alter table public.terms_acceptances
    add constraint terms_acceptances_document_check
    check (document in (
        'terms_of_service',
        'privacy_policy',
        'refund_policy',
        'community_standards',
        'safety_guidelines'
    ));

-- Evidence can be inserted only by the server-authoritative RPC below. Keep
-- this explicit even though no INSERT RLS policy exists, so a future policy
-- change cannot accidentally restore client-supplied evidence.
revoke insert, update, delete on public.terms_acceptances from anon, authenticated;

revoke all on function public.record_terms_acceptance(text, text, text) from public, anon, authenticated;
drop function if exists public.record_terms_acceptance(text, text, text);

create or replace function public.record_required_legal_acceptances(
    p_platform text,
    p_consent_flow_version text
)
returns setof public.terms_acceptances
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_headers jsonb := '{}'::jsonb;
    v_ip inet;
    v_agent text;
    v_required_count integer;
begin
    if v_user_id is null then
        raise exception 'authentication required' using errcode = '28000';
    end if;
    if nullif(trim(p_consent_flow_version), '') is null then
        raise exception 'consent flow version is required' using errcode = '22023';
    end if;

    -- A complete player publication set is a prerequisite for any acceptance.
    select count(*) into v_required_count
    from public.current_legal_documents
    where document_identifier in (
        'terms_of_service',
        'privacy_policy',
        'refund_policy',
        'community_standards',
        'safety_guidelines'
    );
    if v_required_count <> 5 then
        raise exception 'the complete player legal-document set is not published'
            using errcode = '55000';
    end if;

    begin
        v_headers := current_setting('request.headers', true)::jsonb;
        v_ip := nullif(
            split_part(coalesce(v_headers ->> 'x-forwarded-for', ''), ',', 1),
            ''
        )::inet;
        v_agent := v_headers ->> 'user-agent';
    exception when others then
        v_ip := null;
        v_agent := null;
        v_headers := '{}'::jsonb;
    end;

    return query
    insert into public.terms_acceptances (
        user_id,
        document,
        version,
        accepted_at,
        ip_address,
        user_agent,
        platform,
        legal_document_id,
        document_checksum,
        consent_flow_version,
        request_metadata
    )
    select
        v_user_id,
        d.document_identifier,
        d.version,
        now(),
        v_ip,
        v_agent,
        nullif(trim(p_platform), ''),
        d.id,
        d.content_checksum,
        trim(p_consent_flow_version),
        jsonb_strip_nulls(jsonb_build_object(
            'request_id', v_headers ->> 'x-request-id',
            'client_version', v_headers ->> 'x-client-info'
        ))
    from public.current_legal_documents d
    where d.requires_acceptance
    on conflict on constraint terms_acceptances_unique do nothing
    returning *;
end;
$$;

revoke all on function public.record_required_legal_acceptances(text, text)
    from public, anon;
grant execute on function public.record_required_legal_acceptances(text, text)
    to authenticated;

-- ---------------------------------------------------------------------------
-- Account-deletion policy and durable request status
-- ---------------------------------------------------------------------------

create table if not exists public.account_deletion_policy_config (
    singleton_id          boolean primary key default true check (singleton_id),
    deletion_summary      text not null,
    retention_summary     text not null,
    reservation_summary   text not null,
    completion_timing     text not null,
    is_publication_ready  boolean not null default false,
    approval_reference    text,
    approved_by           uuid,
    approved_at           timestamptz,
    updated_at            timestamptz not null default now(),
    constraint account_deletion_policy_approval
        check (
            not is_publication_ready
            or (
                nullif(trim(approval_reference), '') is not null
                and approved_by is not null
                and approved_at is not null
            )
        )
);

insert into public.account_deletion_policy_config (
    singleton_id,
    deletion_summary,
    retention_summary,
    reservation_summary,
    completion_timing,
    is_publication_ready
)
values (
    true,
    'The counsel-approved deletion and de-identification description has not been supplied.',
    'The counsel-approved payment, fraud, dispute, safety, legal-hold, and other retention exceptions have not been supplied.',
    'Future paid reservations require an explicit attendance, eligible cancellation, transfer-with-consent, or refund outcome before deletion can complete.',
    'The counsel-approved completion estimate has not been supplied.',
    false
)
on conflict (singleton_id) do nothing;

alter table public.account_deletion_policy_config enable row level security;

drop policy if exists "authenticated reads account deletion policy"
    on public.account_deletion_policy_config;
create policy "authenticated reads account deletion policy"
    on public.account_deletion_policy_config
    for select
    to authenticated
    using (true);

revoke insert, update, delete on public.account_deletion_policy_config
    from anon, authenticated;

create or replace function public.approve_account_deletion_policy(
    p_deletion_summary text,
    p_retention_summary text,
    p_reservation_summary text,
    p_completion_timing text,
    p_approval_reference text
)
returns public.account_deletion_policy_config
language plpgsql
security definer
set search_path = public
as $$
declare
    v_row public.account_deletion_policy_config;
begin
    if not public.is_admin() then
        raise exception 'administrator access required' using errcode = '42501';
    end if;
    if nullif(trim(p_deletion_summary), '') is null
       or nullif(trim(p_retention_summary), '') is null
       or nullif(trim(p_reservation_summary), '') is null
       or nullif(trim(p_completion_timing), '') is null
       or nullif(trim(p_approval_reference), '') is null then
        raise exception 'complete approved deletion-policy inputs are required'
            using errcode = '22023';
    end if;

    update public.account_deletion_policy_config
    set deletion_summary = trim(p_deletion_summary),
        retention_summary = trim(p_retention_summary),
        reservation_summary = trim(p_reservation_summary),
        completion_timing = trim(p_completion_timing),
        is_publication_ready = true,
        approval_reference = trim(p_approval_reference),
        approved_by = auth.uid(),
        approved_at = now(),
        updated_at = now()
    where singleton_id
    returning * into v_row;

    perform public.set_legal_release_control(
        'account_deletion_policy_operational',
        true,
        trim(p_approval_reference)
    );

    return v_row;
end;
$$;

revoke all on function public.approve_account_deletion_policy(text, text, text, text, text)
    from public, anon;
grant execute on function public.approve_account_deletion_policy(text, text, text, text, text)
    to authenticated;

drop view if exists public.account_deletion_policy;
create view public.account_deletion_policy
with (security_invoker = true)
as
select
    deletion_summary,
    retention_summary,
    reservation_summary,
    completion_timing,
    is_publication_ready
from public.account_deletion_policy_config
where singleton_id;

grant select on public.account_deletion_policy to authenticated;

create table if not exists public.account_deletion_requests (
    id                  uuid primary key default gen_random_uuid(),
    user_id             uuid references auth.users(id) on delete set null,
    status              text not null default 'pending_review'
                        check (status in (
                            'pending_review',
                            'reservations_require_resolution',
                            'processing',
                            'completed',
                            'declined'
                        )),
    user_visible_status text not null,
    requested_at        timestamptz not null default now(),
    updated_at          timestamptz not null default now(),
    completed_at        timestamptz,
    decision_actor_id   uuid,
    internal_reason     text,
    request_metadata    jsonb not null default '{}'::jsonb
);

create unique index if not exists account_deletion_one_active_request
    on public.account_deletion_requests(user_id)
    where status in ('pending_review', 'reservations_require_resolution', 'processing')
      and user_id is not null;

alter table public.account_deletion_requests enable row level security;

drop policy if exists "users read own deletion requests" on public.account_deletion_requests;
create policy "users read own deletion requests"
    on public.account_deletion_requests
    for select
    to authenticated
    using (auth.uid() = user_id);

drop policy if exists "admins read deletion requests" on public.account_deletion_requests;
create policy "admins read deletion requests"
    on public.account_deletion_requests
    for select
    to authenticated
    using (public.is_admin());

revoke insert, update, delete on public.account_deletion_requests
    from anon, authenticated;

create table if not exists public.account_deletion_events (
    id                  uuid primary key default gen_random_uuid(),
    request_id          uuid not null references public.account_deletion_requests(id) on delete restrict,
    event_type          text not null,
    old_status          text,
    new_status          text,
    actor_id            uuid,
    user_visible_detail text,
    internal_detail     text,
    occurred_at         timestamptz not null default now()
);

alter table public.account_deletion_events enable row level security;

drop policy if exists "users read requester-safe deletion events"
    on public.account_deletion_events;
create policy "users read requester-safe deletion events"
    on public.account_deletion_events
    for select
    to authenticated
    using (
        user_visible_detail is not null
        and exists (
            select 1
            from public.account_deletion_requests r
            where r.id = request_id and r.user_id = auth.uid()
        )
    );

drop policy if exists "admins read deletion events" on public.account_deletion_events;
create policy "admins read deletion events"
    on public.account_deletion_events
    for select
    to authenticated
    using (public.is_admin());

revoke insert, update, delete on public.account_deletion_events
    from anon, authenticated;

create or replace function public.request_account_deletion()
returns public.account_deletion_requests
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_existing public.account_deletion_requests;
    v_request public.account_deletion_requests;
    v_has_paid_future_reservation boolean;
    v_headers jsonb := '{}'::jsonb;
begin
    if v_user_id is null then
        raise exception 'authentication required' using errcode = '28000';
    end if;

    select * into v_existing
    from public.account_deletion_requests
    where user_id = v_user_id
      and status in ('pending_review', 'reservations_require_resolution', 'processing')
    order by requested_at desc
    limit 1;

    if v_existing.id is not null then
        return v_existing;
    end if;

    select exists (
        select 1
        from public.reservations r
        join public.matches m on m.id = r.match_id
        join public.slots s on s.id = m.slot_id
        join public.payments p
          on p.match_id = r.match_id
         and p.player_id = r.player_id
         and p.status = 'succeeded'
         and coalesce(p.refunded_cents, 0) < p.amount_cents
        where r.player_id = v_user_id
          and r.status = 'confirmed'
          and s.start_time > now()
    ) into v_has_paid_future_reservation;

    begin
        v_headers := current_setting('request.headers', true)::jsonb;
    exception when others then
        v_headers := '{}'::jsonb;
    end;

    insert into public.account_deletion_requests (
        user_id,
        status,
        user_visible_status,
        request_metadata
    )
    values (
        v_user_id,
        case
            when v_has_paid_future_reservation
                then 'reservations_require_resolution'
            else 'pending_review'
        end,
        case
            when v_has_paid_future_reservation
                then 'Your request is recorded. Future paid reservations must receive an explicit outcome before deletion can proceed.'
            else 'Your request is recorded and pending review under the approved deletion policy.'
        end,
        jsonb_strip_nulls(jsonb_build_object(
            'request_id', v_headers ->> 'x-request-id',
            'client_version', v_headers ->> 'x-client-info'
        ))
    )
    returning * into v_request;

    insert into public.account_deletion_events (
        request_id,
        event_type,
        new_status,
        actor_id,
        user_visible_detail
    )
    values (
        v_request.id,
        'requested',
        v_request.status,
        v_user_id,
        v_request.user_visible_status
    );

    return v_request;
end;
$$;

revoke all on function public.request_account_deletion() from public, anon;
grant execute on function public.request_account_deletion() to authenticated;

create or replace function public.admin_update_account_deletion_request(
    p_request_id uuid,
    p_status text,
    p_user_visible_status text,
    p_internal_reason text
)
returns public.account_deletion_requests
language plpgsql
security definer
set search_path = public
as $$
declare
    v_old public.account_deletion_requests;
    v_new public.account_deletion_requests;
begin
    if not public.is_admin() then
        raise exception 'administrator access required' using errcode = '42501';
    end if;
    if p_status not in (
        'pending_review',
        'reservations_require_resolution',
        'processing',
        'completed',
        'declined'
    ) then
        raise exception 'invalid deletion status' using errcode = '22023';
    end if;
    if nullif(trim(p_user_visible_status), '') is null
       or nullif(trim(p_internal_reason), '') is null then
        raise exception 'user-visible status and internal reason are required'
            using errcode = '22023';
    end if;

    select * into v_old
    from public.account_deletion_requests
    where id = p_request_id
    for update;

    if v_old.id is null then
        raise exception 'deletion request not found' using errcode = 'P0002';
    end if;

    update public.account_deletion_requests
    set status = p_status,
        user_visible_status = trim(p_user_visible_status),
        internal_reason = trim(p_internal_reason),
        decision_actor_id = auth.uid(),
        updated_at = now(),
        completed_at = case when p_status = 'completed' then now() else null end
    where id = p_request_id
    returning * into v_new;

    insert into public.account_deletion_events (
        request_id,
        event_type,
        old_status,
        new_status,
        actor_id,
        user_visible_detail,
        internal_detail
    )
    values (
        v_new.id,
        'status_changed',
        v_old.status,
        v_new.status,
        auth.uid(),
        v_new.user_visible_status,
        trim(p_internal_reason)
    );

    return v_new;
end;
$$;

revoke all on function public.admin_update_account_deletion_request(uuid, text, text, text)
    from public, anon;
grant execute on function public.admin_update_account_deletion_request(uuid, text, text, text)
    to authenticated;
