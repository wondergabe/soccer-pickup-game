-- Durable, admin-only payment reconciliation findings.
--
-- The nightly Edge Function compares Stripe with the Supabase ledger and
-- self-heals recoverable reservations. Actionable exceptions land here for a
-- kickr administrator to resolve. Customer data remains server-side and RLS
-- protected; the app fetches only this operational projection after admin auth.

create table if not exists public.reconciliation_log (
    id                    uuid primary key default gen_random_uuid(),
    dedupe_key            text not null unique,
    run_date              date not null,
    kind                  text not null check (kind in (
                              'recovered',
                              'stripe_without_ledger',
                              'missing_reservation',
                              'ledger_missing_intent',
                              'ledger_without_stripe',
                              'status_mismatch',
                              'amount_mismatch',
                              'refund_mismatch'
                          )),
    severity              text not null default 'warning'
                              check (severity in ('info', 'warning', 'error')),
    payment_intent_id     text,
    ledger_payment_id     uuid references public.payments(id) on delete set null,
    match_id              uuid references public.matches(id) on delete set null,
    player_id             uuid references auth.users(id) on delete set null,
    stripe_amount_cents   integer check (stripe_amount_cents is null or stripe_amount_cents >= 0),
    ledger_amount_cents   integer check (ledger_amount_cents is null or ledger_amount_cents >= 0),
    detail                text,
    resolved              boolean not null default false,
    resolved_at           timestamptz,
    resolved_by           uuid references auth.users(id) on delete set null,
    resolution_note       text,
    created_at            timestamptz not null default now(),
    last_seen_at          timestamptz not null default now()
);

create index if not exists reconciliation_log_unresolved_idx
    on public.reconciliation_log(severity, run_date desc, created_at desc)
    where resolved is false;

create index if not exists reconciliation_log_payment_intent_idx
    on public.reconciliation_log(payment_intent_id)
    where payment_intent_id is not null;

alter table public.reconciliation_log enable row level security;
revoke all on table public.reconciliation_log from public, anon, authenticated;

drop policy if exists "admins read reconciliation" on public.reconciliation_log;
create policy "admins read reconciliation"
    on public.reconciliation_log for select to authenticated
    using (public.is_admin());

grant select on table public.reconciliation_log to authenticated;

-- Resolve/reopen through a narrow RPC so an authenticated client cannot alter
-- evidence, amounts, ownership, or severity even when the caller is an admin.
create or replace function public.resolve_reconciliation_finding(
    p_finding_id uuid,
    p_resolved boolean,
    p_note text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_user_id uuid := auth.uid();
begin
    if v_user_id is null or not exists (
        select 1
          from public.profiles
         where id = v_user_id
           and is_admin is true
    ) then
        raise exception 'Administrator access required';
    end if;

    update public.reconciliation_log
       set resolved = p_resolved,
           resolved_at = case when p_resolved then now() else null end,
           resolved_by = case when p_resolved then v_user_id else null end,
           resolution_note = case
               when p_resolved then nullif(left(trim(coalesce(p_note, '')), 500), '')
               else null
           end
     where id = p_finding_id;

    if not found then
        raise exception 'Reconciliation finding not found';
    end if;
end;
$$;

revoke all on function public.resolve_reconciliation_finding(uuid, boolean, text)
    from public, anon;
grant execute on function public.resolve_reconciliation_finding(uuid, boolean, text)
    to authenticated;
