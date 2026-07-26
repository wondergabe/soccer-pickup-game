-- terms_acceptances — the clickwrap acceptance log.
--
-- Backs `LegalService` / `LegalServicing` in the iOS app: the signup consent flow
-- calls `record_terms_acceptance` once the player accepts the Terms of Service and
-- the Privacy Policy. Without the table and the RPC that call fails and the
-- acceptance is never recorded, which is the whole point of clickwrap.
--
-- Design notes:
--   • accepted_at and ip_address are stamped SERVER-SIDE. A client-supplied
--     timestamp or address is not evidence of anything, so the RPC never accepts
--     them as parameters.
--   • Unique on (user_id, document, version) so a retry after a dropped
--     connection is a no-op rather than a duplicate. The app relies on this: it
--     replays a pending acceptance after email-confirmation sign-in.
--   • Rows are INSERT-only for users and never updatable or deletable by them —
--     an acceptance record you can edit is worthless in a dispute.
--
-- Applied to prod 2026-07-23 as `20260723085451_terms_acceptances`; this file is
-- the after-the-fact recording of it. Drafted at the repo root as
-- `supabase-migration-terms-acceptances.sql` (now superseded by this file).

create table if not exists public.terms_acceptances (
    id          uuid primary key default gen_random_uuid(),
    user_id     uuid not null references auth.users (id) on delete cascade,
    document    text not null check (document in ('terms_of_service', 'privacy_policy')),
    version     text not null,
    accepted_at timestamptz not null default now(),
    ip_address  inet,
    user_agent  text,
    platform    text,
    constraint terms_acceptances_unique unique (user_id, document, version)
);

create index if not exists terms_acceptances_user_idx
    on public.terms_acceptances (user_id, document, accepted_at desc);

alter table public.terms_acceptances enable row level security;

-- Users may read their own acceptances. No UPDATE or DELETE policy exists, so
-- neither is permitted for anyone but the service role.
drop policy if exists "read own acceptances" on public.terms_acceptances;
create policy "read own acceptances"
    on public.terms_acceptances
    for select
    using (auth.uid() = user_id);

-- Admins may read all acceptances (dispute handling, audit).
drop policy if exists "admins read all acceptances" on public.terms_acceptances;
create policy "admins read all acceptances"
    on public.terms_acceptances
    for select
    using (public.is_admin());

-- ---------------------------------------------------------------------------
-- record_terms_acceptance(document, version, platform)
--
-- SECURITY DEFINER so the insert can stamp the request IP and user agent, which
-- the client must not be trusted to supply. Idempotent per (user, doc, version).
-- ---------------------------------------------------------------------------

create or replace function public.record_terms_acceptance(
    p_document text,
    p_version  text,
    p_platform text default null
)
returns public.terms_acceptances
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_headers json;
    v_ip      inet;
    v_agent   text;
    v_row     public.terms_acceptances;
begin
    if v_user_id is null then
        raise exception 'record_terms_acceptance requires an authenticated user'
            using errcode = '28000';
    end if;

    if p_document not in ('terms_of_service', 'privacy_policy') then
        raise exception 'unknown legal document: %', p_document
            using errcode = '22023';
    end if;

    if coalesce(trim(p_version), '') = '' then
        raise exception 'a document version is required'
            using errcode = '22023';
    end if;

    -- PostgREST forwards the caller's headers; inet_client_addr() would give us
    -- the API gateway, not the player. Split on ',' because x-forwarded-for is a
    -- chain and the first entry is the original client.
    begin
        v_headers := current_setting('request.headers', true)::json;
        v_ip := nullif(split_part(coalesce(v_headers ->> 'x-forwarded-for', ''), ',', 1), '')::inet;
        v_agent := v_headers ->> 'user-agent';
    exception when others then
        -- Never fail an acceptance because the address couldn't be determined.
        v_ip := null;
        v_agent := null;
    end;

    insert into public.terms_acceptances (user_id, document, version, ip_address, user_agent, platform)
    values (v_user_id, p_document, p_version, v_ip, v_agent, p_platform)
    on conflict on constraint terms_acceptances_unique do nothing
    returning * into v_row;

    -- Conflict path: the acceptance already exists, so return the original row
    -- (and its original timestamp) rather than nothing.
    if v_row.id is null then
        select * into v_row
        from public.terms_acceptances
        where user_id = v_user_id and document = p_document and version = p_version;
    end if;

    return v_row;
end;
$$;

revoke all on function public.record_terms_acceptance(text, text, text) from public;
grant execute on function public.record_terms_acceptance(text, text, text) to authenticated;
