-- Account deletion requests, independent of legal-document publication.

create table if not exists public.account_deletion_requests (
    id                  uuid primary key default gen_random_uuid(),
    user_id             uuid not null references auth.users(id) on delete cascade,
    status              text not null default 'pending_review'
                        check (status in (
                            'pending_review',
                            'reservations_require_resolution',
                            'processing',
                            'completed',
                            'declined'
                        )),
    requested_at        timestamptz not null default now(),
    updated_at          timestamptz not null default now(),
    user_visible_status text not null default
                        'Your account deletion request is pending review.'
);

create unique index if not exists account_deletion_one_open_request
    on public.account_deletion_requests(user_id)
    where status in (
        'pending_review',
        'reservations_require_resolution',
        'processing'
    );

create index if not exists account_deletion_requests_user_idx
    on public.account_deletion_requests(user_id, requested_at desc);

alter table public.account_deletion_requests enable row level security;

drop policy if exists "users read own account deletion requests"
    on public.account_deletion_requests;
create policy "users read own account deletion requests"
    on public.account_deletion_requests
    for select
    to authenticated
    using (user_id = auth.uid());

drop policy if exists "admins read account deletion requests"
    on public.account_deletion_requests;
create policy "admins read account deletion requests"
    on public.account_deletion_requests
    for select
    to authenticated
    using (public.is_admin());

revoke insert, update, delete on public.account_deletion_requests
    from anon, authenticated;
grant select on public.account_deletion_requests to authenticated;

create or replace function public.request_account_deletion()
returns public.account_deletion_requests
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_request public.account_deletion_requests;
begin
    if v_user_id is null then
        raise exception 'authentication required' using errcode = '28000';
    end if;

    select * into v_request
    from public.account_deletion_requests
    where user_id = v_user_id
      and status in (
          'pending_review',
          'reservations_require_resolution',
          'processing'
      )
    order by requested_at desc
    limit 1;

    if v_request.id is not null then
        return v_request;
    end if;

    insert into public.account_deletion_requests (
        user_id,
        status,
        user_visible_status
    )
    values (
        v_user_id,
        'pending_review',
        'Your account deletion request is pending review.'
    )
    returning * into v_request;

    return v_request;
end;
$$;

revoke all on function public.request_account_deletion()
    from public, anon;
grant execute on function public.request_account_deletion()
    to authenticated;
