-- PostgreSQL's regular-expression engine rejects interval quantifiers whose
-- upper bound exceeds 255. Validate hexadecimal content with the regex and
-- enforce APNs token length separately.

create or replace function public.register_push_device(
    p_device_token text,
    p_environment text,
    p_bundle_id text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_user_id uuid := auth.uid();
    v_token text := lower(trim(p_device_token));
    v_bundle text := trim(p_bundle_id);
begin
    if v_user_id is null then raise exception 'Not signed in'; end if;
    if p_environment not in ('sandbox', 'production') then
        raise exception 'Invalid APNs environment';
    end if;
    if v_token !~ '^[0-9a-f]+$'
       or length(v_token) not between 32 and 512
       or length(v_token) % 2 <> 0 then
        raise exception 'Invalid APNs device token';
    end if;
    if v_bundle = '' or length(v_bundle) > 255 then
        raise exception 'Invalid bundle identifier';
    end if;

    insert into public.push_devices (
        user_id, device_token, environment, bundle_id, disabled_at
    )
    values (
        v_user_id, v_token, p_environment, v_bundle, null
    )
    on conflict (device_token, environment, bundle_id) do update
       set user_id = excluded.user_id,
           disabled_at = null,
           updated_at = now();
end;
$$;

revoke all on function public.register_push_device(text, text, text) from public, anon;
grant execute on function public.register_push_device(text, text, text) to authenticated;
