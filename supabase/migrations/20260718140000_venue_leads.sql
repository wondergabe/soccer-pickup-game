-- Step 8 (webapp, independent track): venue_leads + anon submit RPC.
--
-- Powers the public marketing site's "list your facility" waitlist form at
-- getkickr.com. Independent of the gated iOS work — safe/additive, no impact on the
-- shipped app.
--
-- Security model (per reconciliation doc): NO raw INSERT policy is exposed to anon.
-- Submissions go through a narrow SECURITY DEFINER RPC that validates server-side, so
-- the public route never needs the service-role key and the blast radius is one
-- function. Admins read the table in the /admin zone.

create table if not exists public.venue_leads (
    id            uuid primary key default gen_random_uuid(),
    facility_name text not null,
    contact_name  text,
    email         text not null,
    phone         text,
    city          text,
    message       text,
    status        text not null default 'new'
        check (status in ('new', 'contacted', 'converted', 'declined')),
    source        text,                                  -- e.g. 'getkickr.com'
    created_at    timestamptz not null default now()
);

create index if not exists venue_leads_created_idx on public.venue_leads (created_at desc);

alter table public.venue_leads enable row level security;

-- Admin-only read surface for the /admin zone. No INSERT/UPDATE policy for anon —
-- writes flow exclusively through submit_venue_lead below.
drop policy if exists "admins read venue leads" on public.venue_leads;
create policy "admins read venue leads"
    on public.venue_leads for select
    using (public.is_admin());

-- Admins may advance a lead's status as they work it.
drop policy if exists "admins update venue leads" on public.venue_leads;
create policy "admins update venue leads"
    on public.venue_leads for update to authenticated
    using (public.is_admin())
    with check (public.is_admin());

-- Anon-callable submission. Validates facility + email server-side, trims/normalizes,
-- and inserts. Returns the new lead id. SECURITY DEFINER so it can insert past RLS
-- without exposing a broad INSERT policy or the service-role key to the public site.
create or replace function public.submit_venue_lead(p jsonb)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
    v_facility text := nullif(btrim(p->>'facility_name'), '');
    v_email    text := lower(nullif(btrim(p->>'email'), ''));
    v_id       uuid;
begin
    if v_facility is null then
        raise exception 'facility_name is required';
    end if;
    if v_email is null or v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
        raise exception 'A valid email is required';
    end if;

    insert into public.venue_leads
        (facility_name, contact_name, email, phone, city, message, source)
    values (
        v_facility,
        nullif(btrim(p->>'contact_name'), ''),
        v_email,
        nullif(btrim(p->>'phone'), ''),
        nullif(btrim(p->>'city'), ''),
        nullif(btrim(p->>'message'), ''),
        nullif(btrim(p->>'source'), '')
    )
    returning id into v_id;

    return v_id;
end;
$$;

revoke all on function public.submit_venue_lead(jsonb) from public;
grant execute on function public.submit_venue_lead(jsonb) to anon, authenticated;
