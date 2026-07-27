-- Self-service host activation.
--
-- The app already collects every launch requirement (adult confirmation,
-- contact, region, experience, intended frequency, conduct agreement, and
-- liability waiver). Validate those requirements on the server and activate the
-- host atomically instead of creating an unowned manual-review queue.

create table if not exists public.host_activation_audit (
    id                  bigint generated always as identity primary key,
    application_id      uuid not null unique,
    user_id             uuid not null,
    activation_source   text not null
                        check (activation_source in ('self_service', 'qualified_backfill')),
    activated_at        timestamptz not null default now()
);

alter table public.host_activation_audit enable row level security;
revoke all on public.host_activation_audit from public, anon, authenticated;
revoke insert on public.host_applications from anon, authenticated;

create or replace function public.activate_host_self_service(
    p_message text,
    p_phone text,
    p_city text,
    p_postal_code text,
    p_intended_frequency text,
    p_is_adult boolean,
    p_agreed_conduct boolean,
    p_agreed_liability boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_user_id uuid := auth.uid();
    v_application_id uuid;
    v_is_host boolean;
begin
    if v_user_id is null then
        raise exception 'Not signed in' using errcode = '42501';
    end if;

    -- Serialize activation attempts for this account so client retries or rapid
    -- double taps cannot create duplicate approved applications.
    select p.is_host
    into v_is_host
    from public.profiles p
    where p.id = v_user_id
    for update;

    if not found then
        raise exception 'Active profile not found';
    end if;

    if v_is_host is true then
        return;
    end if;

    if public.has_active_moderation_scope(v_user_id, 'hosting') then
        raise exception 'Account is not eligible to host games'
            using errcode = '42501';
    end if;

    if char_length(btrim(coalesce(p_message, ''))) < 20 then
        raise exception 'Tell us more about your hosting experience';
    end if;
    if char_length(regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g')) < 7 then
        raise exception 'A valid contact phone number is required';
    end if;
    if nullif(btrim(coalesce(p_city, '')), '') is null
       and nullif(btrim(coalesce(p_postal_code, '')), '') is null then
        raise exception 'A city or postal code is required';
    end if;
    if p_intended_frequency not in (
        'weekly', 'multiple_weekly', 'multiple_monthly', 'occasionally'
    ) then
        raise exception 'A valid hosting frequency is required';
    end if;
    if p_is_adult is not true
       or p_agreed_conduct is not true
       or p_agreed_liability is not true then
        raise exception 'Host eligibility and agreements are required';
    end if;

    insert into public.host_applications (
        user_id, message, status, phone, city, postal_code,
        intended_frequency, is_adult, agreed_conduct, agreed_liability
    )
    values (
        v_user_id,
        btrim(p_message),
        'approved',
        btrim(p_phone),
        nullif(btrim(coalesce(p_city, '')), ''),
        nullif(btrim(coalesce(p_postal_code, '')), ''),
        p_intended_frequency,
        true,
        true,
        true
    )
    returning id into v_application_id;

    update public.profiles
    set is_host = true
    where id = v_user_id;

    insert into public.host_activation_audit (
        application_id, user_id, activation_source
    )
    values (v_application_id, v_user_id, 'self_service');
end;
$$;

revoke all on function public.activate_host_self_service(
    text, text, text, text, text, boolean, boolean, boolean
) from public, anon;
grant execute on function public.activate_host_self_service(
    text, text, text, text, text, boolean, boolean, boolean
) to authenticated;

-- Existing pending applications that already meet the same objective launch
-- requirements are activated automatically. Incomplete legacy rows remain
-- re-submittable in the app and never trap the user behind the old queue.
insert into public.host_activation_audit (
    application_id, user_id, activation_source
)
select a.id, a.user_id, 'qualified_backfill'
from public.host_applications a
join public.profiles p on p.id = a.user_id
where a.status = 'pending'
  and p.is_host is false
  and char_length(btrim(coalesce(a.message, ''))) >= 20
  and char_length(regexp_replace(coalesce(a.phone, ''), '[^0-9]', '', 'g')) >= 7
  and (
      nullif(btrim(coalesce(a.city, '')), '') is not null
      or nullif(btrim(coalesce(a.postal_code, '')), '') is not null
  )
  and a.intended_frequency in (
      'weekly', 'multiple_weekly', 'multiple_monthly', 'occasionally'
  )
  and a.is_adult is true
  and a.agreed_conduct is true
  and a.agreed_liability is true
  and not public.has_active_moderation_scope(a.user_id, 'hosting')
on conflict (application_id) do nothing;

update public.host_applications a
set status = 'approved'
where exists (
    select 1
    from public.host_activation_audit audit
    where audit.application_id = a.id
      and audit.activation_source = 'qualified_backfill'
);

update public.profiles p
set is_host = true
where exists (
    select 1
    from public.host_activation_audit audit
    where audit.user_id = p.id
      and audit.activation_source = 'qualified_backfill'
);
