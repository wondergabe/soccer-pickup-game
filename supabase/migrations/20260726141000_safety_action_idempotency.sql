-- Durable idempotency for moderator enforcement writes. This follow-up wraps
-- the protected base RPC without changing already-deployed function signatures.

create extension if not exists pgcrypto with schema extensions;

create table if not exists public.moderation_action_idempotency (
    actor_id             uuid not null references auth.users(id) on delete restrict,
    client_key           uuid not null,
    report_id            uuid not null references public.safety_reports(id) on delete restrict,
    request_sha256       text not null check (request_sha256 ~ '^[0-9a-f]{64}$'),
    action_id            uuid references public.moderation_actions(id) on delete restrict,
    created_at           timestamptz not null default now(),
    primary key (actor_id, client_key)
);

alter table public.moderation_action_idempotency enable row level security;
revoke all on table public.moderation_action_idempotency
    from public, anon, authenticated;

create or replace function public.apply_moderation_action_idempotent(
    p_report_id uuid,
    p_idempotency_key uuid,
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
    v_request_sha256 text;
    v_record public.moderation_action_idempotency;
    v_result jsonb;
begin
    if p_idempotency_key is null then
        raise exception 'Idempotency key required';
    end if;

    v_request_sha256 := encode(
        extensions.digest(
            convert_to(
                jsonb_build_object(
                    'report_id', p_report_id,
                    'action_type', p_action_type,
                    'scope', p_scope,
                    'reason_code', p_reason_code,
                    'internal_rationale', p_internal_rationale,
                    'user_visible_reason', p_user_visible_reason,
                    'is_interim', p_is_interim,
                    'ends_at', p_ends_at,
                    'review_at', p_review_at
                )::text,
                'UTF8'
            ),
            'sha256'
        ),
        'hex'
    );

    insert into public.moderation_action_idempotency (
        actor_id, client_key, report_id, request_sha256
    )
    values (v_actor, p_idempotency_key, p_report_id, v_request_sha256)
    on conflict (actor_id, client_key) do nothing;

    select * into v_record
      from public.moderation_action_idempotency
     where actor_id = v_actor
       and client_key = p_idempotency_key
     for update;

    if v_record.report_id <> p_report_id
       or v_record.request_sha256 <> v_request_sha256 then
        raise exception 'Idempotency key was reused with different action data';
    end if;

    if v_record.action_id is not null then
        select public.moderation_action_json(a) into v_result
          from public.moderation_actions a
         where a.id = v_record.action_id;
        if v_result is null then raise exception 'Recorded moderation action is unavailable'; end if;
        return next v_result;
        return;
    end if;

    select action_result into v_result
      from public.apply_moderation_action(
          p_report_id,
          p_action_type,
          p_scope,
          p_reason_code,
          p_internal_rationale,
          p_user_visible_reason,
          p_is_interim,
          p_ends_at,
          p_review_at
      ) as result(action_result)
     limit 1;

    if v_result is null then raise exception 'Moderation action returned no result'; end if;

    update public.moderation_action_idempotency
       set action_id = (v_result->>'id')::uuid
     where actor_id = v_actor
       and client_key = p_idempotency_key;

    return next v_result;
end;
$$;

revoke all on function public.apply_moderation_action_idempotent(
    uuid, uuid, text, text, text, text, text, boolean, timestamptz, timestamptz
) from public, anon;
grant execute on function public.apply_moderation_action_idempotent(
    uuid, uuid, text, text, text, text, text, boolean, timestamptz, timestamptz
) to authenticated;

-- Players and ordinary clients must not bypass the durable wrapper.
revoke execute on function public.apply_moderation_action(
    uuid, text, text, text, text, text, boolean, timestamptz, timestamptz
) from authenticated;

-- Reversal is naturally keyed by the action: once reversed, retries return the
-- same projection without another audit event, notification, or capability write.
create or replace function public.reverse_moderation_action_idempotent(
    p_action_id uuid,
    p_reason text
)
returns setof jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_role text := public.safety_role_required();
    v_action public.moderation_actions;
    v_result jsonb;
begin
    select * into v_action
      from public.moderation_actions
     where id = p_action_id
     for update;
    if not found then raise exception 'Action not found'; end if;

    if v_action.status = 'reversed' then
        return next public.moderation_action_json(v_action);
        return;
    end if;
    if v_action.status <> 'active' then
        raise exception 'Only active actions can be reversed';
    end if;

    select action_result into v_result
      from public.reverse_moderation_action(p_action_id, p_reason)
           as result(action_result)
     limit 1;
    if v_result is null then raise exception 'Moderation reversal returned no result'; end if;
    return next v_result;
end;
$$;

revoke all on function public.reverse_moderation_action_idempotent(uuid, text)
    from public, anon;
grant execute on function public.reverse_moderation_action_idempotent(uuid, text)
    to authenticated;
revoke execute on function public.reverse_moderation_action(uuid, text)
    from authenticated;
