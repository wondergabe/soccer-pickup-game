-- Turn public "list your facility" submissions into a private operator queue.
--
-- Privacy boundary:
--   * anon may submit through submit_venue_lead(jsonb), but cannot read rows;
--   * managers, hosts, players, and CMS-only operators cannot list/review rows;
--   * only portal_operators can use the queue and review RPCs;
--   * approval creates or reuses a DRAFT facility. It does not grant a manager
--     link or any portal access.

-- Keep this dependency self-contained for clean database replays.
create or replace function public.is_portal_operator()
returns boolean
language sql
stable
security definer
set search_path to ''
as $function$
  select exists (
    select 1
      from public.portal_operators po
     where po.user_id = auth.uid()
  );
$function$;

alter table public.venue_leads
  add column if not exists facility_id uuid
    references public.facilities(id) on delete set null,
  add column if not exists reviewed_at timestamptz,
  add column if not exists reviewed_by uuid
    references auth.users(id) on delete set null,
  add column if not exists review_note text;

create index if not exists venue_leads_pending_created_idx
  on public.venue_leads (created_at asc, id asc)
  where status in ('new', 'contacted');

create index if not exists venue_leads_facility_idx
  on public.venue_leads (facility_id)
  where facility_id is not null;

-- Replace the old is_admin policies. is_admin includes facility managers and is
-- therefore too broad for applicant names, emails, phone numbers, and notes.
drop policy if exists "admins read venue leads" on public.venue_leads;
drop policy if exists "admins update venue leads" on public.venue_leads;
drop policy if exists "Portal operators read venue leads" on public.venue_leads;
drop policy if exists "Portal operators update venue leads" on public.venue_leads;

create policy "Portal operators read venue leads"
  on public.venue_leads
  for select
  to authenticated
  using (public.is_portal_operator());

create policy "Portal operators update venue leads"
  on public.venue_leads
  for update
  to authenticated
  using (public.is_portal_operator())
  with check (public.is_portal_operator());

-- Remove broad default table grants, then grant only the operations used by the
-- operator surface. RLS remains the deciding layer for authenticated users.
revoke all on public.venue_leads from public, anon, authenticated;
grant select, update on public.venue_leads to authenticated;
grant all on public.venue_leads to service_role;

-- Operator-only queue. Duplicate public submissions are collapsed to the newest
-- row while still reporting the count, so the operator sees one clear decision.
create or replace function public.portal_list_facility_leads()
returns table (
  id                         uuid,
  facility_name              text,
  contact_name               text,
  email                      text,
  phone                      text,
  city                       text,
  message                    text,
  status                     text,
  source                     text,
  created_at                 timestamptz,
  duplicate_submission_count integer,
  matching_facility_id       uuid,
  matching_facility_name     text
)
language plpgsql
stable
security definer
set search_path to ''
as $function$
begin
  if auth.uid() is null or not public.is_portal_operator() then
    raise exception 'Not authorized: portal operator required.';
  end if;

  return query
  with pending as (
    select
      vl.*,
      (
        count(*) over (
          partition by
            lower(regexp_replace(btrim(vl.facility_name), '[[:space:]]+', ' ', 'g')),
            lower(btrim(vl.email))
        )
      )::integer as duplicate_count,
      row_number() over (
        partition by
          lower(regexp_replace(btrim(vl.facility_name), '[[:space:]]+', ' ', 'g')),
          lower(btrim(vl.email))
        order by vl.created_at desc, vl.id desc
      ) as duplicate_rank
    from public.venue_leads vl
    where vl.status in ('new', 'contacted')
  )
  select
    p.id,
    p.facility_name,
    p.contact_name,
    p.email,
    p.phone,
    p.city,
    p.message,
    p.status,
    p.source,
    p.created_at,
    p.duplicate_count,
    match.id,
    match.name
  from pending p
  left join lateral (
    select f.id, f.name
      from public.facilities f
     where lower(regexp_replace(btrim(f.name), '[[:space:]]+', ' ', 'g'))
           = lower(regexp_replace(btrim(p.facility_name), '[[:space:]]+', ' ', 'g'))
       and f.status <> 'archived'
       and (
         nullif(lower(regexp_replace(btrim(p.city), '[[:space:]]+', ' ', 'g')), '') is null
         or lower(regexp_replace(btrim(f.city), '[[:space:]]+', ' ', 'g'))
            = lower(regexp_replace(btrim(p.city), '[[:space:]]+', ' ', 'g'))
       )
     order by f.created_at asc, f.id asc
     limit 1
  ) match on true
  where p.duplicate_rank = 1
  order by p.created_at asc, p.id asc
  limit 200;
end;
$function$;

-- Atomic review. Approval reuses an exact name/city match when present;
-- otherwise it creates a draft. It never inserts a facility_managers row.
create or replace function public.portal_review_facility_lead(
  p_lead_id uuid,
  p_approve boolean,
  p_note text default null
)
returns uuid
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_actor           uuid := auth.uid();
  v_lead            public.venue_leads%rowtype;
  v_facility_id     uuid;
  v_normalized_name text;
  v_normalized_city text;
  v_note            text := nullif(btrim(coalesce(p_note, '')), '');
begin
  if v_actor is null or not public.is_portal_operator() then
    raise exception 'Not authorized: portal operator required.';
  end if;
  if p_approve is null then
    raise exception 'Choose approve or decline.';
  end if;
  if char_length(coalesce(p_note, '')) > 1000 then
    raise exception 'Keep the private note under 1,000 characters.';
  end if;

  select *
    into v_lead
    from public.venue_leads vl
   where vl.id = p_lead_id
   for update;

  if not found then
    raise exception 'Facility request not found.';
  end if;

  -- Safe retries after a slow response or double-click.
  if v_lead.status = 'converted' and p_approve then
    return v_lead.facility_id;
  elsif v_lead.status = 'declined' and not p_approve then
    return null;
  elsif v_lead.status not in ('new', 'contacted') then
    raise exception 'This facility request has already been reviewed.';
  end if;

  if not p_approve then
    update public.venue_leads
       set status = 'declined',
           reviewed_at = now(),
           reviewed_by = v_actor,
           review_note = v_note
     where id = v_lead.id;
    return null;
  end if;

  v_normalized_name :=
    lower(regexp_replace(btrim(v_lead.facility_name), '[[:space:]]+', ' ', 'g'));
  v_normalized_city :=
    nullif(
      lower(regexp_replace(btrim(v_lead.city), '[[:space:]]+', ' ', 'g')),
      ''
    );

  -- Serialize approvals for the same real-world venue.
  perform pg_advisory_xact_lock(
    hashtextextended(v_normalized_name || '|' || coalesce(v_normalized_city, ''), 0)
  );

  select f.id
    into v_facility_id
    from public.facilities f
   where lower(regexp_replace(btrim(f.name), '[[:space:]]+', ' ', 'g'))
         = v_normalized_name
     and f.status <> 'archived'
     and (
       v_normalized_city is null
       or lower(regexp_replace(btrim(f.city), '[[:space:]]+', ' ', 'g'))
          = v_normalized_city
     )
   order by f.created_at asc, f.id asc
   limit 1;

  if v_facility_id is null then
    insert into public.facilities (name, city, contact_phone, status)
    values (
      regexp_replace(btrim(v_lead.facility_name), '[[:space:]]+', ' ', 'g'),
      nullif(regexp_replace(btrim(v_lead.city), '[[:space:]]+', ' ', 'g'), ''),
      nullif(btrim(v_lead.phone), ''),
      'draft'
    )
    returning id into v_facility_id;
  end if;

  update public.venue_leads
     set status = 'converted',
         facility_id = v_facility_id,
         reviewed_at = now(),
         reviewed_by = v_actor,
         review_note = v_note
   where id = v_lead.id;

  -- Resolve older/newer copies of the same person's same-facility submission.
  update public.venue_leads vl
     set status = 'declined',
         facility_id = v_facility_id,
         reviewed_at = now(),
         reviewed_by = v_actor,
         review_note = 'Duplicate of approved facility request ' || v_lead.id::text || '.'
   where vl.id <> v_lead.id
     and vl.status in ('new', 'contacted')
     and lower(regexp_replace(btrim(vl.facility_name), '[[:space:]]+', ' ', 'g'))
         = v_normalized_name
     and lower(btrim(vl.email)) = lower(btrim(v_lead.email));

  return v_facility_id;
end;
$function$;

-- Preserve the public submission endpoint, but collapse future repeats from the
-- same email/facility into one pending row.
create or replace function public.submit_venue_lead(p jsonb)
returns uuid
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_facility    text := nullif(
    regexp_replace(btrim(p->>'facility_name'), '[[:space:]]+', ' ', 'g'),
    ''
  );
  v_contact     text := nullif(btrim(p->>'contact_name'), '');
  v_email       text := lower(nullif(btrim(p->>'email'), ''));
  v_phone       text := nullif(btrim(p->>'phone'), '');
  v_city        text := nullif(
    regexp_replace(btrim(p->>'city'), '[[:space:]]+', ' ', 'g'),
    ''
  );
  v_message     text := nullif(btrim(p->>'message'), '');
  v_source      text := nullif(btrim(p->>'source'), '');
  v_id          uuid;
begin
  if v_facility is null then
    raise exception 'facility_name is required';
  end if;
  if char_length(v_facility) > 200 then
    raise exception 'Facility name is too long';
  end if;
  if v_email is null
     or char_length(v_email) > 320
     or v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    raise exception 'A valid email is required';
  end if;
  if char_length(coalesce(v_contact, '')) > 200
     or char_length(coalesce(v_phone, '')) > 80
     or char_length(coalesce(v_city, '')) > 160
     or char_length(coalesce(v_message, '')) > 2000
     or char_length(coalesce(v_source, '')) > 100 then
    raise exception 'One or more facility request fields are too long';
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended(lower(v_facility) || '|' || v_email, 0)
  );

  select vl.id
    into v_id
    from public.venue_leads vl
   where vl.status in ('new', 'contacted')
     and lower(regexp_replace(btrim(vl.facility_name), '[[:space:]]+', ' ', 'g'))
         = lower(v_facility)
     and lower(btrim(vl.email)) = v_email
   order by vl.created_at desc, vl.id desc
   limit 1
   for update;

  if v_id is not null then
    update public.venue_leads
       set contact_name = coalesce(v_contact, contact_name),
           phone = coalesce(v_phone, phone),
           city = coalesce(v_city, city),
           message = coalesce(v_message, message),
           source = coalesce(v_source, source)
     where id = v_id;
    return v_id;
  end if;

  insert into public.venue_leads
    (facility_name, contact_name, email, phone, city, message, source)
  values
    (v_facility, v_contact, v_email, v_phone, v_city, v_message, v_source)
  returning id into v_id;

  return v_id;
end;
$function$;

revoke all on function public.portal_list_facility_leads()
  from public, anon, authenticated;
revoke all on function public.portal_review_facility_lead(uuid, boolean, text)
  from public, anon, authenticated;
grant execute on function public.portal_list_facility_leads()
  to authenticated, service_role;
grant execute on function public.portal_review_facility_lead(uuid, boolean, text)
  to authenticated, service_role;

revoke all on function public.submit_venue_lead(jsonb) from public;
grant execute on function public.submit_venue_lead(jsonb)
  to anon, authenticated, service_role;
