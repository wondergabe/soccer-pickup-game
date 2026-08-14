-- Restore operator-reviewed host applications.
--
-- 20260726200000 made a completed application self-approve and immediately set
-- profiles.is_host. Hosting is an operator-granted role: applicants submit a
-- pending application, and only an explicit operator/admin approval activates it.
--
-- Keep activate_host_self_service as a compatibility wrapper for already-shipped
-- clients, but change its behavior to submit pending instead of granting access.

alter table public.host_applications
    add column if not exists review_note text;

create or replace function public.submit_host_application(
    p_message text,
    p_phone text,
    p_city text,
    p_postal_code text,
    p_intended_frequency text,
    p_is_adult boolean,
    p_agreed_conduct boolean,
    p_agreed_liability boolean
)
returns uuid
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

    select p.is_host
      into v_is_host
      from public.profiles p
     where p.id = v_user_id
     for update;

    if not found then
        raise exception 'Active profile not found';
    end if;
    if v_is_host is true then
        raise exception 'This account is already approved to host';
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

    -- Treat a retry as success and return the application already awaiting review.
    select a.id
      into v_application_id
      from public.host_applications a
     where a.user_id = v_user_id
       and a.status = 'pending'
     order by a.created_at desc
     limit 1
     for update;

    if v_application_id is not null then
        return v_application_id;
    end if;

    insert into public.host_applications (
        user_id,
        message,
        status,
        phone,
        city,
        postal_code,
        intended_frequency,
        is_adult,
        agreed_conduct,
        agreed_liability
    )
    values (
        v_user_id,
        btrim(p_message),
        'pending',
        btrim(p_phone),
        nullif(btrim(coalesce(p_city, '')), ''),
        nullif(btrim(coalesce(p_postal_code, '')), ''),
        p_intended_frequency,
        true,
        true,
        true
    )
    returning id into v_application_id;

    return v_application_id;
end;
$$;

revoke all on function public.submit_host_application(
    text, text, text, text, text, boolean, boolean, boolean
) from public, anon;

grant execute on function public.submit_host_application(
    text, text, text, text, text, boolean, boolean, boolean
) to authenticated, service_role;

-- Backward compatibility for app builds that still call the old RPC name.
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
begin
    perform public.submit_host_application(
        p_message,
        p_phone,
        p_city,
        p_postal_code,
        p_intended_frequency,
        p_is_adult,
        p_agreed_conduct,
        p_agreed_liability
    );
end;
$$;

revoke all on function public.activate_host_self_service(
    text, text, text, text, text, boolean, boolean, boolean
) from public, anon;

grant execute on function public.activate_host_self_service(
    text, text, text, text, text, boolean, boolean, boolean
) to authenticated, service_role;

create or replace function public.portal_list_host_applications(
    p_status text default 'pending'
)
returns table (
    application_id uuid,
    user_id uuid,
    display_name text,
    email text,
    message text,
    phone text,
    city text,
    postal_code text,
    intended_frequency text,
    is_adult boolean,
    agreed_conduct boolean,
    agreed_liability boolean,
    status text,
    created_at timestamptz,
    reviewed_at timestamptz,
    review_note text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if auth.uid() is null or not public.is_portal_operator() then
        raise exception 'Not authorized: only a kickr operator can review host applications.'
            using errcode = '42501';
    end if;
    if p_status is null
       or p_status not in ('pending', 'approved', 'rejected') then
        raise exception 'Choose a valid application status.';
    end if;

    return query
    select
        a.id,
        a.user_id,
        p.display_name,
        u.email::text,
        a.message,
        a.phone,
        a.city,
        a.postal_code,
        a.intended_frequency,
        a.is_adult,
        a.agreed_conduct,
        a.agreed_liability,
        a.status,
        a.created_at,
        a.reviewed_at,
        a.review_note
    from public.host_applications a
    join auth.users u on u.id = a.user_id
    left join public.profiles p on p.id = a.user_id
    where a.status = p_status
    order by a.created_at asc;
end;
$$;

revoke all on function public.portal_list_host_applications(text)
    from public, anon;

grant execute on function public.portal_list_host_applications(text)
    to authenticated, service_role;

create or replace function public.portal_review_host_application(
    p_application_id uuid,
    p_approve boolean,
    p_note text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_user_id uuid;
begin
    if auth.uid() is null or not public.is_portal_operator() then
        raise exception 'Not authorized: only a kickr operator can review host applications.'
            using errcode = '42501';
    end if;
    if p_approve is null then
        raise exception 'Choose approve or reject.';
    end if;

    select a.user_id
      into v_user_id
      from public.host_applications a
     where a.id = p_application_id
       and a.status = 'pending'
     for update;

    if v_user_id is null then
        raise exception 'Pending host application not found.';
    end if;
    if p_approve
       and public.has_active_moderation_scope(v_user_id, 'hosting') then
        raise exception 'This account currently has a hosting restriction.';
    end if;

    update public.host_applications
       set status = case when p_approve then 'approved' else 'rejected' end,
           reviewed_at = now(),
           reviewed_by = auth.uid(),
           review_note = nullif(btrim(coalesce(p_note, '')), '')
     where id = p_application_id;

    if p_approve then
        update public.profiles
           set is_host = true
         where id = v_user_id;
    end if;
end;
$$;

revoke all on function public.portal_review_host_application(uuid, boolean, text)
    from public, anon;

grant execute on function public.portal_review_host_application(uuid, boolean, text)
    to authenticated, service_role;
