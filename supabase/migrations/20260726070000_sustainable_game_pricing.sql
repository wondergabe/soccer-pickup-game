-- Sustainable, all-in game pricing.
--
-- New money is integer cents. Player charges come only from an immutable match
-- pricing snapshot; slots.base_price remains a legacy wholesale-dollar column for
-- backward-compatible facility tooling. The migration installs a conservative
-- active launch default, so publication never depends on a hidden activation
-- step. New policies are drafted separately and replace the active policy
-- atomically only after the owner approves them.

-- 1. Policy, inventory, allocation, and immutable snapshots ----------------

create table if not exists public.pricing_policies (
    id                                  uuid primary key default gen_random_uuid(),
    name                                text not null unique,
    percentage_processing_fee_bps       integer not null check (percentage_processing_fee_bps between 0 and 9999),
    fixed_processing_fee_cents          integer not null check (fixed_processing_fee_cents >= 0),
    operating_reserve_cents             integer not null check (operating_reserve_cents >= 0),
    target_contribution_cents            integer not null check (target_contribution_cents >= 0),
    target_margin_bps                    integer not null check (target_margin_bps between 0 and 9999),
    approved_price_ladder_cents          integer[] not null,
    active                              boolean not null default false,
    approved_by                         uuid references auth.users(id),
    approved_at                         timestamptz,
    created_at                          timestamptz not null default now(),
    check (array_length(approved_price_ladder_cents, 1) > 0),
    check ((active and approved_at is not null) or not active)
);

create unique index if not exists one_active_pricing_policy
    on public.pricing_policies ((active)) where active;

-- Conservative launch defaults reproduce the specification reference outcomes.
-- They are active immediately so a deploy cannot disable game publication merely
-- because an owner missed an out-of-band policy activation step. Later changes use
-- the audited draft + atomic approval RPC below.
insert into public.pricing_policies (
    name, percentage_processing_fee_bps, fixed_processing_fee_cents,
    operating_reserve_cents, target_contribution_cents, target_margin_bps,
    approved_price_ladder_cents, active, approved_at
)
values (
    'launch-default-v1', 290, 30, 1000, 2500, 1500,
    array[1299, 1399, 1499, 1599], true, now()
)
on conflict (name) do nothing;

create table if not exists public.field_booking_blocks (
    id                  uuid primary key default gen_random_uuid(),
    facility_id         uuid not null references public.facilities(id) on delete restrict,
    physical_field_id   uuid not null references public.fields(id) on delete restrict,
    start_time          timestamptz not null,
    end_time            timestamptz not null,
    wholesale_cents     integer not null check (wholesale_cents >= 0),
    max_partitions      integer not null check (max_partitions between 1 and 8),
    status              text not null default 'confirmed'
                        check (status in ('draft', 'held', 'confirmed', 'cancelled', 'completed')),
    source              text not null default 'manual'
                        check (source in ('contract', 'manual', 'facility_feed')),
    contract_reference  text,
    cancellation_terms  jsonb,
    created_by          uuid references auth.users(id),
    created_at          timestamptz not null default now(),
    check (end_time > start_time),
    unique (physical_field_id, start_time, end_time)
);

create table if not exists public.slot_booking_allocations (
    slot_id                 uuid primary key references public.slots(id) on delete restrict,
    booking_block_id        uuid not null references public.field_booking_blocks(id) on delete restrict,
    partition_label         text not null,
    allocated_cost_cents    integer not null check (allocated_cost_cents >= 0),
    allocation_method       text not null default 'equal'
                            check (allocation_method in ('equal', 'manual', 'weighted')),
    allocation_reason       text,
    created_by              uuid references auth.users(id),
    created_at              timestamptz not null default now(),
    unique (booking_block_id, partition_label),
    check (allocation_method <> 'manual' or nullif(btrim(allocation_reason), '') is not null)
);

create table if not exists public.slot_pricing_plans (
    slot_id                         uuid primary key references public.slot_booking_allocations(slot_id) on delete cascade,
    proposed_price_cents            integer not null check (proposed_price_cents >= 0),
    promotion_label                 text,
    complimentary_spots             integer not null default 1 check (complimentary_spots >= 0),
    subsidy_cents                   integer not null default 0 check (subsidy_cents >= 0),
    subsidy_reason                  text,
    subsidy_budget_owner            text,
    subsidy_maximum_cents           integer check (subsidy_maximum_cents is null or subsidy_maximum_cents >= 0),
    absorbed_tax_cents              integer not null default 0 check (absorbed_tax_cents >= 0),
    cash_host_compensation_cents    integer not null default 0 check (cash_host_compensation_cents >= 0),
    configured_by                   uuid not null references auth.users(id),
    configured_at                   timestamptz not null default now(),
    check (
        subsidy_cents = 0
        or (
            nullif(btrim(subsidy_reason), '') is not null
            and nullif(btrim(subsidy_budget_owner), '') is not null
            and subsidy_maximum_cents is not null
            and subsidy_cents <= subsidy_maximum_cents
        )
    )
);

create or replace function public.enforce_booking_block_allocation()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_max_partitions integer;
    v_wholesale_cents integer;
    v_other_count integer;
    v_other_cost bigint;
begin
    select max_partitions, wholesale_cents
      into v_max_partitions, v_wholesale_cents
      from public.field_booking_blocks
     where id = new.booking_block_id
     for update;
    if not found then raise exception 'Booking block not found.'; end if;
    select count(*), coalesce(sum(allocated_cost_cents), 0)
      into v_other_count, v_other_cost
      from public.slot_booking_allocations
     where booking_block_id = new.booking_block_id
       and slot_id <> new.slot_id;
    if v_other_count >= v_max_partitions then
        raise exception 'Booking block partition capacity exceeded.';
    end if;
    if v_other_cost + new.allocated_cost_cents > v_wholesale_cents then
        raise exception 'Allocated costs exceed booking block wholesale cost.';
    end if;
    return new;
end;
$$;

drop trigger if exists slot_allocations_enforce_block on public.slot_booking_allocations;
create trigger slot_allocations_enforce_block
before insert or update on public.slot_booking_allocations
for each row execute function public.enforce_booking_block_allocation();
revoke execute on function public.enforce_booking_block_allocation()
    from public, anon, authenticated;

create table if not exists public.match_allocations (
    match_id                 uuid primary key references public.matches(id) on delete restrict,
    booking_block_id         uuid not null references public.field_booking_blocks(id) on delete restrict,
    partition_label          text not null,
    allocated_cost_cents     integer not null check (allocated_cost_cents >= 0),
    allocation_method        text not null check (allocation_method in ('equal', 'manual', 'weighted')),
    allocation_reason        text,
    created_at               timestamptz not null default now(),
    unique (booking_block_id, partition_label)
);

create table if not exists public.match_pricing_snapshots (
    id                              uuid primary key default gen_random_uuid(),
    match_id                        uuid not null references public.matches(id) on delete restrict,
    version                         integer not null check (version > 0),
    pricing_policy_id               uuid references public.pricing_policies(id) on delete restrict,
    retail_price_cents              integer not null check (retail_price_cents >= 0),
    promotion_label                 text,
    minimum_paid_players            integer not null check (minimum_paid_players >= 0),
    complimentary_spots             integer not null check (complimentary_spots >= 0),
    allocated_field_cost_cents      integer not null check (allocated_field_cost_cents >= 0),
    estimated_processing_cents      integer not null check (estimated_processing_cents >= 0),
    operating_reserve_cents         integer not null check (operating_reserve_cents >= 0),
    target_contribution_cents       integer not null check (target_contribution_cents >= 0),
    target_margin_bps               integer not null check (target_margin_bps between 0 and 9999),
    floor_price_cents               integer check (floor_price_cents is null or floor_price_cents >= 0),
    subsidy_cents                   integer not null default 0 check (subsidy_cents >= 0),
    subsidy_reason                  text,
    subsidy_budget_owner            text,
    subsidy_approved_by             uuid references auth.users(id),
    absorbed_tax_cents              integer not null default 0 check (absorbed_tax_cents >= 0),
    cash_host_compensation_cents    integer not null default 0 check (cash_host_compensation_cents >= 0),
    modeled_contribution_cents      integer not null,
    modeled_margin_bps              integer not null,
    guardrail_passed                boolean not null,
    legacy_backfill                 boolean not null default false,
    calculated_at                   timestamptz not null default now(),
    locked_at                       timestamptz,
    unique (match_id, version),
    check (
        subsidy_cents = 0
        or (
            nullif(btrim(subsidy_reason), '') is not null
            and nullif(btrim(subsidy_budget_owner), '') is not null
            and subsidy_approved_by is not null
        )
    )
);

alter table public.matches
    add column if not exists pricing_snapshot_id uuid,
    add column if not exists pricing_version integer,
    add column if not exists pricing_promotion_label text;

do $$
begin
    if not exists (
        select 1 from pg_constraint where conname = 'matches_pricing_snapshot_fk'
    ) then
        alter table public.matches
            add constraint matches_pricing_snapshot_fk
            foreign key (pricing_snapshot_id)
            references public.match_pricing_snapshots(id)
            deferrable initially deferred;
    end if;
end;
$$;

alter table public.payments
    add column if not exists pricing_snapshot_id uuid references public.match_pricing_snapshots(id) on delete restrict,
    add column if not exists pricing_version integer,
    add column if not exists disputed_cents integer not null default 0 check (disputed_cents >= 0),
    add column if not exists processing_fee_cents integer
        check (processing_fee_cents is null or processing_fee_cents >= 0);

create table if not exists public.complimentary_spots (
    id              uuid primary key default gen_random_uuid(),
    match_id        uuid not null references public.matches(id) on delete restrict,
    recipient_id    uuid not null references auth.users(id) on delete restrict,
    reason_code     text not null check (reason_code in ('host', 'admin_approved')),
    approved_by     uuid references auth.users(id),
    created_at      timestamptz not null default now(),
    unique (match_id, recipient_id),
    check (reason_code = 'host' or approved_by is not null)
);

create table if not exists public.pricing_events (
    id              bigint generated always as identity primary key,
    event_name      text not null,
    match_id        uuid references public.matches(id) on delete set null,
    facility_id     uuid references public.facilities(id) on delete set null,
    booking_block_id uuid references public.field_booking_blocks(id) on delete set null,
    actor_id        uuid references auth.users(id) on delete set null,
    dimensions      jsonb not null default '{}'::jsonb,
    occurred_at     timestamptz not null default now()
);

create index if not exists pricing_events_name_time_idx
    on public.pricing_events(event_name, occurred_at desc);

create or replace function public.record_minimum_reached_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_match public.matches%rowtype;
    v_confirmed integer;
begin
    select * into v_match from public.matches where id = new.match_id;
    if v_match.min_players <= 0 or v_match.pricing_snapshot_id is null then return new; end if;
    select count(*) into v_confirmed
      from public.reservations
     where match_id = new.match_id and status = 'confirmed';
    if v_confirmed >= v_match.min_players and not exists (
        select 1 from public.pricing_events
         where event_name = 'minimum_reached' and match_id = new.match_id
    ) then
        insert into public.pricing_events(event_name, match_id, dimensions)
        values (
            'minimum_reached', new.match_id,
            jsonb_build_object(
                'minimum_attendance', v_match.min_players,
                'capacity', v_match.player_cap,
                'confirmed_players', v_confirmed
            )
        );
    end if;
    return new;
end;
$$;

drop trigger if exists reservations_record_minimum_reached on public.reservations;
create trigger reservations_record_minimum_reached
after insert or update of status on public.reservations
for each row when (new.status = 'confirmed')
execute function public.record_minimum_reached_event();
revoke execute on function public.record_minimum_reached_event()
    from public, anon, authenticated;

create table if not exists public.match_economics_results (
    match_id                        uuid primary key references public.matches(id) on delete restrict,
    gross_revenue_cents             bigint not null,
    subsidy_revenue_cents           bigint not null,
    refunded_cents                  bigint not null,
    disputed_cents                  bigint not null,
    processing_cents                bigint not null,
    allocated_field_cost_cents      bigint not null,
    operating_cost_cents            bigint not null,
    contribution_cents              bigint not null,
    modeled_contribution_cents      bigint not null,
    variance_cents                  bigint not null,
    calculated_at                   timestamptz not null default now()
);

-- No player/host/facility-manager policies exist on private financial tables.
alter table public.pricing_policies enable row level security;
alter table public.field_booking_blocks enable row level security;
alter table public.slot_booking_allocations enable row level security;
alter table public.slot_pricing_plans enable row level security;
alter table public.match_allocations enable row level security;
alter table public.match_pricing_snapshots enable row level security;
alter table public.complimentary_spots enable row level security;
alter table public.pricing_events enable row level security;
alter table public.match_economics_results enable row level security;

-- 2. Integer-cent quote engine ---------------------------------------------

create or replace function public.compute_match_pricing_quote(
    p_allocated_cost_cents integer,
    p_player_cap integer,
    p_min_players integer,
    p_complimentary_spots integer,
    p_proposed_price_cents integer,
    p_subsidy_cents integer default 0,
    p_absorbed_tax_cents integer default 0,
    p_cash_host_compensation_cents integer default 0
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    v_policy public.pricing_policies%rowtype;
    v_min_paid integer;
    v_gross bigint;
    v_processing bigint;
    v_contribution bigint;
    v_revenue bigint;
    v_margin_bps integer;
    v_floor integer;
    v_candidate integer;
    v_candidate_gross bigint;
    v_candidate_processing bigint;
    v_candidate_contribution bigint;
    v_candidate_revenue bigint;
    v_full_paid integer;
    v_full_gross bigint;
    v_full_processing bigint;
    v_full_contribution bigint;
    v_break_even_paid integer;
    v_break_candidate integer;
    v_break_gross bigint;
    v_break_processing bigint;
    v_guardrail boolean;
begin
    if p_allocated_cost_cents < 0 or p_player_cap <= 0 or p_min_players <= 0
       or p_complimentary_spots < 0 or p_proposed_price_cents < 0
       or p_subsidy_cents < 0 or p_absorbed_tax_cents < 0
       or p_cash_host_compensation_cents < 0 then
        raise exception 'Pricing inputs must be nonnegative integer cents and positive roster values.';
    end if;
    if p_min_players > p_player_cap or p_complimentary_spots >= p_min_players then
        raise exception 'Invalid minimum attendance or complimentary spot count.';
    end if;

    select * into v_policy
      from public.pricing_policies
     where active
     limit 1;
    if not found then
        raise exception 'Pricing policy is not approved and active.';
    end if;

    v_min_paid := p_min_players - p_complimentary_spots;

    foreach v_candidate in array v_policy.approved_price_ladder_cents loop
        v_candidate_gross := v_candidate::bigint * v_min_paid;
        v_candidate_processing :=
            round(v_candidate_gross * v_policy.percentage_processing_fee_bps / 10000.0)::bigint
            + v_policy.fixed_processing_fee_cents::bigint * v_min_paid;
        v_candidate_revenue := v_candidate_gross + p_subsidy_cents;
        v_candidate_contribution :=
            v_candidate_revenue - v_candidate_processing - p_allocated_cost_cents
            - v_policy.operating_reserve_cents - p_absorbed_tax_cents
            - p_cash_host_compensation_cents;
        if v_candidate_contribution >= v_policy.target_contribution_cents
           and v_candidate_contribution * 10000
               >= v_policy.target_margin_bps::bigint * v_candidate_revenue then
            v_floor := v_candidate;
            exit;
        end if;
    end loop;

    -- A high-cost or unusual field must not become unpublishable merely because
    -- its sustainable price sits above the launch ladder. Continue in $1 steps
    -- until the same contribution and margin rules pass.
    if v_floor is null then
        v_candidate := greatest(
            coalesce(
                v_policy.approved_price_ladder_cents[
                    array_upper(v_policy.approved_price_ladder_cents, 1)
                ],
                0
            ),
            0
        );
        loop
            v_candidate := v_candidate + 100;
            v_candidate_gross := v_candidate::bigint * v_min_paid;
            v_candidate_processing :=
                round(v_candidate_gross * v_policy.percentage_processing_fee_bps / 10000.0)::bigint
                + v_policy.fixed_processing_fee_cents::bigint * v_min_paid;
            v_candidate_revenue := v_candidate_gross + p_subsidy_cents;
            v_candidate_contribution :=
                v_candidate_revenue - v_candidate_processing - p_allocated_cost_cents
                - v_policy.operating_reserve_cents - p_absorbed_tax_cents
                - p_cash_host_compensation_cents;
            if v_candidate_contribution >= v_policy.target_contribution_cents
               and v_candidate_contribution * 10000
                   >= v_policy.target_margin_bps::bigint * v_candidate_revenue then
                v_floor := v_candidate;
                exit;
            end if;
        end loop;
    end if;

    v_gross := p_proposed_price_cents::bigint * v_min_paid;
    v_processing :=
        round(v_gross * v_policy.percentage_processing_fee_bps / 10000.0)::bigint
        + v_policy.fixed_processing_fee_cents::bigint * v_min_paid;
    v_revenue := v_gross + p_subsidy_cents;
    v_contribution :=
        v_revenue - v_processing - p_allocated_cost_cents
        - v_policy.operating_reserve_cents - p_absorbed_tax_cents
        - p_cash_host_compensation_cents;
    v_margin_bps := case when v_revenue > 0
        then floor(v_contribution * 10000.0 / v_revenue)::integer else 0 end;
    v_full_paid := p_player_cap - p_complimentary_spots;
    v_full_gross := p_proposed_price_cents::bigint * v_full_paid;
    v_full_processing :=
        round(v_full_gross * v_policy.percentage_processing_fee_bps / 10000.0)::bigint
        + v_policy.fixed_processing_fee_cents::bigint * v_full_paid;
    v_full_contribution :=
        v_full_gross + p_subsidy_cents - v_full_processing - p_allocated_cost_cents
        - v_policy.operating_reserve_cents - p_absorbed_tax_cents
        - p_cash_host_compensation_cents;
    for v_break_candidate in 1..v_full_paid loop
        v_break_gross := p_proposed_price_cents::bigint * v_break_candidate;
        v_break_processing :=
            round(v_break_gross * v_policy.percentage_processing_fee_bps / 10000.0)::bigint
            + v_policy.fixed_processing_fee_cents::bigint * v_break_candidate;
        if v_break_gross + p_subsidy_cents - v_break_processing
           - p_allocated_cost_cents - v_policy.operating_reserve_cents
           - p_absorbed_tax_cents - p_cash_host_compensation_cents >= 0 then
            v_break_even_paid := v_break_candidate;
            exit;
        end if;
    end loop;
    v_guardrail :=
        v_floor is not null
        and v_contribution >= v_policy.target_contribution_cents
        and v_contribution * 10000 >= v_policy.target_margin_bps::bigint * v_revenue;

    return jsonb_build_object(
        'pricing_policy_id', v_policy.id,
        'minimum_paid_players', v_min_paid,
        'retail_price_cents', p_proposed_price_cents,
        'gross_revenue_cents', v_gross,
        'subsidy_revenue_cents', p_subsidy_cents,
        'estimated_processing_cents', v_processing,
        'allocated_field_cost_cents', p_allocated_cost_cents,
        'operating_reserve_cents', v_policy.operating_reserve_cents,
        'target_contribution_cents', v_policy.target_contribution_cents,
        'target_margin_bps', v_policy.target_margin_bps,
        'floor_price_cents', v_floor,
        'contribution_cents', v_contribution,
        'contribution_margin_bps', v_margin_bps,
        'full_attendance_contribution_cents', v_full_contribution,
        'break_even_paid_players', v_break_even_paid,
        'maximum_affordable_discount_cents',
            case when v_floor is null then 0 else greatest(p_proposed_price_cents - v_floor, 0) end,
        'guardrail_passed', v_guardrail
    );
end;
$$;

revoke all on function public.compute_match_pricing_quote(integer, integer, integer, integer, integer, integer, integer, integer)
    from public, anon, authenticated;
grant execute on function public.compute_match_pricing_quote(integer, integer, integer, integer, integer, integer, integer, integer)
    to service_role;

create or replace function public.upsert_pricing_policy(
    p_name text,
    p_percentage_processing_fee_bps integer,
    p_fixed_processing_fee_cents integer,
    p_operating_reserve_cents integer,
    p_target_contribution_cents integer,
    p_target_margin_bps integer,
    p_approved_price_ladder_cents integer[]
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_id uuid;
begin
    if not public.is_admin() then raise exception 'Administrator access required.'; end if;
    if nullif(btrim(p_name), '') is null then raise exception 'Policy name is required.'; end if;
    if exists (
        select 1 from public.pricing_policies
         where name = p_name and active
    ) then
        raise exception 'Active policies are immutable. Create a new named policy, then approve it atomically.';
    end if;
    if p_percentage_processing_fee_bps not between 0 and 9999
       or p_target_margin_bps not between 0 and 9999
       or p_fixed_processing_fee_cents < 0 or p_operating_reserve_cents < 0
       or p_target_contribution_cents < 0
       or array_length(p_approved_price_ladder_cents, 1) is null then
        raise exception 'Invalid integer-cent pricing policy.';
    end if;
    insert into public.pricing_policies(
        name, percentage_processing_fee_bps, fixed_processing_fee_cents,
        operating_reserve_cents, target_contribution_cents, target_margin_bps,
        approved_price_ladder_cents, active, approved_by, approved_at
    ) values (
        p_name, p_percentage_processing_fee_bps, p_fixed_processing_fee_cents,
        p_operating_reserve_cents, p_target_contribution_cents, p_target_margin_bps,
        p_approved_price_ladder_cents, false, null, null
    )
    on conflict (name) do update set
        percentage_processing_fee_bps = excluded.percentage_processing_fee_bps,
        fixed_processing_fee_cents = excluded.fixed_processing_fee_cents,
        operating_reserve_cents = excluded.operating_reserve_cents,
        target_contribution_cents = excluded.target_contribution_cents,
        target_margin_bps = excluded.target_margin_bps,
        approved_price_ladder_cents = excluded.approved_price_ladder_cents
    returning id into v_id;
    return v_id;
end;
$$;

revoke all on function public.upsert_pricing_policy(text, integer, integer, integer, integer, integer, integer[])
    from public, anon;
grant execute on function public.upsert_pricing_policy(text, integer, integer, integer, integer, integer, integer[])
    to authenticated;

create or replace function public.approve_pricing_policy(p_policy_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not public.is_admin() then raise exception 'Administrator access required.'; end if;
    if nullif(btrim(p_reason), '') is null then raise exception 'Approval reason is required.'; end if;
    update public.pricing_policies
       set active = false
     where active and id <> p_policy_id;
    update public.pricing_policies
       set active = true, approved_by = auth.uid(), approved_at = now()
     where id = p_policy_id;
    if not found then raise exception 'Pricing policy not found.'; end if;
    insert into public.pricing_events(event_name, actor_id, dimensions)
    values ('pricing_policy_approved', auth.uid(), jsonb_build_object(
        'pricing_policy_id', p_policy_id, 'reason', p_reason
    ));
end;
$$;

revoke all on function public.approve_pricing_policy(uuid, text) from public, anon;
grant execute on function public.approve_pricing_policy(uuid, text) to authenticated;

create or replace function public.create_field_booking_block(
    p_facility_id uuid,
    p_physical_field_id uuid,
    p_start_time timestamptz,
    p_end_time timestamptz,
    p_wholesale_cents integer,
    p_max_partitions integer,
    p_source text default 'contract',
    p_contract_reference text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_id uuid;
begin
    if not public.is_admin() then raise exception 'Administrator access required.'; end if;
    if p_end_time <= p_start_time then
        raise exception 'Booking block end time must be after its start time.';
    end if;
    if p_wholesale_cents < 0 or p_max_partitions not between 1 and 8 then
        raise exception 'Invalid wholesale cents or partition capacity.';
    end if;
    if not exists (
        select 1 from public.fields f
         where f.id = p_physical_field_id and f.facility_id = p_facility_id
    ) then raise exception 'Physical field does not belong to facility.'; end if;
    insert into public.field_booking_blocks(
        facility_id, physical_field_id, start_time, end_time, wholesale_cents,
        max_partitions, status, source, contract_reference, created_by
    ) values (
        p_facility_id, p_physical_field_id, p_start_time, p_end_time,
        p_wholesale_cents, p_max_partitions, 'confirmed', p_source,
        p_contract_reference, auth.uid()
    )
    returning id into v_id;
    return v_id;
end;
$$;

revoke all on function public.create_field_booking_block(uuid, uuid, timestamptz, timestamptz, integer, integer, text, text)
    from public, anon;
grant execute on function public.create_field_booking_block(uuid, uuid, timestamptz, timestamptz, integer, integer, text, text)
    to authenticated;

-- Operations preview using equal allocation across the purchased block.
create or replace function public.calculate_match_pricing(
    p_booking_block_id uuid,
    p_format text,
    p_player_cap integer,
    p_min_players integer,
    p_complimentary_spots integer,
    p_proposed_price_cents integer
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_block public.field_booking_blocks%rowtype;
    v_quote jsonb;
begin
    if not public.is_admin() then raise exception 'Administrator access required.'; end if;
    if p_player_cap < 2 or p_min_players < 2 or p_min_players > p_player_cap then
        raise exception 'Player capacity and minimum attendance are invalid.';
    end if;
    select * into v_block from public.field_booking_blocks where id = p_booking_block_id;
    if not found then raise exception 'Booking block not found.'; end if;

    v_quote := public.compute_match_pricing_quote(
        ceil(v_block.wholesale_cents::numeric / v_block.max_partitions)::integer,
        p_player_cap, p_min_players, p_complimentary_spots,
        p_proposed_price_cents, 0, 0, 0
    );
    v_quote := v_quote || jsonb_build_object(
        'linked_partition_count', (
            select count(*) from public.slot_booking_allocations
             where booking_block_id = v_block.id
        ),
        'unallocated_block_cost_cents', greatest(
            v_block.wholesale_cents - coalesce((
                select sum(allocated_cost_cents)
                  from public.slot_booking_allocations
                 where booking_block_id = v_block.id
            ), 0),
            0
        ),
        'warnings', case when (
            select count(*) from public.slot_booking_allocations
             where booking_block_id = v_block.id
        ) < v_block.max_partitions
            then jsonb_build_array('One or more purchased partitions are unassigned.')
            else '[]'::jsonb end
    );
    insert into public.pricing_events(event_name, booking_block_id, actor_id, facility_id, dimensions)
    values (
        case when (v_quote->>'guardrail_passed')::boolean
             then 'pricing_previewed' else 'pricing_guardrail_failed' end,
        v_block.id, auth.uid(), v_block.facility_id,
        v_quote || jsonb_build_object('format', p_format)
    );
    return v_quote;
end;
$$;

revoke all on function public.calculate_match_pricing(uuid, text, integer, integer, integer, integer)
    from public, anon;
grant execute on function public.calculate_match_pricing(uuid, text, integer, integer, integer, integer)
    to authenticated;

-- Admin-only configuration of a slot's partition allocation and retail plan.
create or replace function public.configure_slot_pricing(
    p_slot_id uuid,
    p_booking_block_id uuid,
    p_partition_label text,
    p_allocated_cost_cents integer,
    p_allocation_method text,
    p_allocation_reason text,
    p_proposed_price_cents integer,
    p_promotion_label text default null,
    p_subsidy_cents integer default 0,
    p_subsidy_reason text default null,
    p_subsidy_budget_owner text default null,
    p_subsidy_maximum_cents integer default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_slot record;
    v_block public.field_booking_blocks%rowtype;
    v_quote jsonb;
    v_old_plan jsonb;
    v_format text;
    v_cap integer;
    v_min integer;
begin
    if not public.is_admin() then raise exception 'Administrator access required.'; end if;
    select to_jsonb(p) into v_old_plan
      from public.slot_pricing_plans p
     where p.slot_id = p_slot_id;
    select s.*, f.id as physical_field_id
      into v_slot
      from public.slots s
      join public.fields f on f.id = s.field_id
     where s.id = p_slot_id and s.status = 'open';
    if not found then raise exception 'Open slot not found.'; end if;
    select * into v_block from public.field_booking_blocks where id = p_booking_block_id for update;
    if not found or v_block.status not in ('held', 'confirmed') then
        raise exception 'Active booking block not found.';
    end if;
    if v_block.facility_id <> v_slot.facility_id
       or v_block.physical_field_id <> v_slot.physical_field_id
       or v_block.start_time <> v_slot.start_time
       or v_block.end_time <> v_slot.end_time then
        raise exception 'Slot and booking block inventory do not match.';
    end if;
    if p_allocated_cost_cents < 0 then raise exception 'Allocated cost must be nonnegative cents.'; end if;
    if (
        select count(*) from public.slot_booking_allocations
         where booking_block_id = p_booking_block_id and slot_id <> p_slot_id
    ) >= v_block.max_partitions then
        raise exception 'Booking block has no remaining partition capacity.';
    end if;
    if coalesce((
        select sum(allocated_cost_cents) from public.slot_booking_allocations
         where booking_block_id = p_booking_block_id and slot_id <> p_slot_id
    ), 0) + p_allocated_cost_cents > v_block.wholesale_cents then
        raise exception 'Allocated game costs exceed the booking block wholesale cost.';
    end if;

    v_format := v_slot.field_size;
    v_cap := greatest(
        2,
        least(
            30,
            coalesce(
                nullif(substring(v_format from '([0-9]+)'), '')::integer * 2,
                12
            )
        )
    );
    v_min := greatest(2, v_cap - 2);

    insert into public.slot_booking_allocations(
        slot_id, booking_block_id, partition_label, allocated_cost_cents,
        allocation_method, allocation_reason, created_by
    ) values (
        p_slot_id, p_booking_block_id, p_partition_label, p_allocated_cost_cents,
        p_allocation_method, p_allocation_reason, auth.uid()
    )
    on conflict (slot_id) do update set
        booking_block_id = excluded.booking_block_id,
        partition_label = excluded.partition_label,
        allocated_cost_cents = excluded.allocated_cost_cents,
        allocation_method = excluded.allocation_method,
        allocation_reason = excluded.allocation_reason,
        created_by = excluded.created_by,
        created_at = now();

    insert into public.slot_pricing_plans(
        slot_id, proposed_price_cents, promotion_label, complimentary_spots, subsidy_cents,
        subsidy_reason, subsidy_budget_owner, subsidy_maximum_cents, configured_by
    ) values (
        p_slot_id, p_proposed_price_cents, p_promotion_label, 1, p_subsidy_cents,
        p_subsidy_reason, p_subsidy_budget_owner, p_subsidy_maximum_cents, auth.uid()
    )
    on conflict (slot_id) do update set
        proposed_price_cents = excluded.proposed_price_cents,
        promotion_label = excluded.promotion_label,
        subsidy_cents = excluded.subsidy_cents,
        subsidy_reason = excluded.subsidy_reason,
        subsidy_budget_owner = excluded.subsidy_budget_owner,
        subsidy_maximum_cents = excluded.subsidy_maximum_cents,
        configured_by = excluded.configured_by,
        configured_at = now();

    insert into public.pricing_events(
        event_name, booking_block_id, actor_id, facility_id, dimensions
    ) values (
        'pricing_plan_configured', p_booking_block_id, auth.uid(), v_slot.facility_id,
        jsonb_build_object(
            'slot_id', p_slot_id,
            'old_plan', v_old_plan,
            'new_price_cents', p_proposed_price_cents,
            'promotion_label', p_promotion_label,
            'allocated_cost_cents', p_allocated_cost_cents,
            'allocation_method', p_allocation_method,
            'reason', p_allocation_reason
        )
    );

    v_quote := public.compute_match_pricing_quote(
        p_allocated_cost_cents, v_cap, v_min, 1, p_proposed_price_cents,
        p_subsidy_cents, 0, 0
    );
    v_quote := v_quote || jsonb_build_object(
        'linked_partition_count', (
            select count(*) from public.slot_booking_allocations
             where booking_block_id = p_booking_block_id
        ),
        'unallocated_block_cost_cents', greatest(
            v_block.wholesale_cents - coalesce((
                select sum(allocated_cost_cents)
                  from public.slot_booking_allocations
                 where booking_block_id = p_booking_block_id
            ), 0),
            0
        )
    );
    insert into public.pricing_events(event_name, booking_block_id, actor_id, facility_id, dimensions)
    values (
        case when (v_quote->>'guardrail_passed')::boolean
             then 'pricing_previewed' else 'pricing_guardrail_failed' end,
        p_booking_block_id, auth.uid(), v_slot.facility_id,
        v_quote || jsonb_build_object('format', v_format, 'slot_id', p_slot_id)
    );
    if p_subsidy_cents > 0 then
        insert into public.pricing_events(
            event_name, booking_block_id, actor_id, facility_id, dimensions
        ) values (
            'pricing_subsidy_approved', p_booking_block_id, auth.uid(), v_slot.facility_id,
            jsonb_build_object(
                'slot_id', p_slot_id,
                'subsidy_cents', p_subsidy_cents,
                'reason', p_subsidy_reason,
                'budget_owner', p_subsidy_budget_owner,
                'maximum_cents', p_subsidy_maximum_cents
            )
        );
    end if;
    return v_quote;
end;
$$;

revoke all on function public.configure_slot_pricing(uuid, uuid, text, integer, text, text, integer, text, integer, text, text, integer)
    from public, anon;
grant execute on function public.configure_slot_pricing(uuid, uuid, text, integer, text, text, integer, text, integer, text, text, integer)
    to authenticated;

-- 3. Atomic publication guardrail -----------------------------------------

create or replace function public.attach_match_pricing_snapshot()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_plan record;
    v_quote jsonb;
    v_snapshot_id uuid;
    v_allocated_cost_cents integer;
    v_complimentary_spots integer;
    v_retail_price_cents integer;
begin
    select s.start_time, s.end_time, s.field_size, s.facility_id, s.base_price,
           a.booking_block_id, a.partition_label, a.allocated_cost_cents,
           a.allocation_method, a.allocation_reason,
           p.proposed_price_cents, p.promotion_label, p.complimentary_spots, p.subsidy_cents,
           p.subsidy_reason, p.subsidy_budget_owner, p.configured_by,
           p.absorbed_tax_cents, p.cash_host_compensation_cents
      into v_plan
      from public.slots s
      left join public.slot_booking_allocations a on a.slot_id = s.id
      left join public.slot_pricing_plans p on p.slot_id = s.id
     where s.id = new.slot_id;
    if not found then
        raise exception 'Game slot not found.';
    end if;
    if new.host_id is null then raise exception 'A standard game requires one complimentary host.'; end if;
    if new.player_cap < 2 or new.min_players < 2 or new.min_players > new.player_cap then
        raise exception 'Player capacity and minimum attendance are invalid.';
    end if;

    -- Explicit operations configuration wins when present. Otherwise derive a
    -- complete, server-owned quote from the slot itself so a host never hits a
    -- hidden "ask an administrator to configure this slot" dead end.
    v_allocated_cost_cents := coalesce(
        v_plan.allocated_cost_cents,
        greatest(round(coalesce(v_plan.base_price, 0) * 100)::integer, 0)
    );
    v_complimentary_spots := least(
        coalesce(v_plan.complimentary_spots, 1),
        new.min_players - 1
    );
    v_retail_price_cents := v_plan.proposed_price_cents;

    if v_retail_price_cents is null then
        v_quote := public.compute_match_pricing_quote(
            v_allocated_cost_cents, new.player_cap, new.min_players,
            v_complimentary_spots, 0,
            coalesce(v_plan.subsidy_cents, 0),
            coalesce(v_plan.absorbed_tax_cents, 0),
            coalesce(v_plan.cash_host_compensation_cents, 0)
        );
        v_retail_price_cents := greatest(
            (v_quote->>'floor_price_cents')::integer,
            1
        );
    end if;

    v_quote := public.compute_match_pricing_quote(
        v_allocated_cost_cents, new.player_cap, new.min_players,
        v_complimentary_spots, v_retail_price_cents,
        coalesce(v_plan.subsidy_cents, 0),
        coalesce(v_plan.absorbed_tax_cents, 0),
        coalesce(v_plan.cash_host_compensation_cents, 0)
    );

    -- A configured price below the sustainable floor is raised automatically.
    if v_retail_price_cents > 0
       and not (v_quote->>'guardrail_passed')::boolean
       and (v_quote->>'floor_price_cents') is not null then
        v_retail_price_cents := greatest(
            v_retail_price_cents,
            (v_quote->>'floor_price_cents')::integer
        );
        v_quote := public.compute_match_pricing_quote(
            v_allocated_cost_cents, new.player_cap, new.min_players,
            v_complimentary_spots, v_retail_price_cents,
            coalesce(v_plan.subsidy_cents, 0),
            coalesce(v_plan.absorbed_tax_cents, 0),
            coalesce(v_plan.cash_host_compensation_cents, 0)
        );
    end if;

    if v_plan.booking_block_id is not null then
        insert into public.match_allocations(
            match_id, booking_block_id, partition_label, allocated_cost_cents,
            allocation_method, allocation_reason
        ) values (
            new.id, v_plan.booking_block_id, v_plan.partition_label,
            v_allocated_cost_cents, v_plan.allocation_method, v_plan.allocation_reason
        );
    end if;

    insert into public.match_pricing_snapshots(
        match_id, version, pricing_policy_id, retail_price_cents, promotion_label,
        minimum_paid_players, complimentary_spots, allocated_field_cost_cents,
        estimated_processing_cents, operating_reserve_cents,
        target_contribution_cents, target_margin_bps, floor_price_cents,
        subsidy_cents, subsidy_reason, subsidy_budget_owner, subsidy_approved_by,
        absorbed_tax_cents, cash_host_compensation_cents,
        modeled_contribution_cents, modeled_margin_bps, guardrail_passed
    ) values (
        new.id, 1, (v_quote->>'pricing_policy_id')::uuid,
        (v_quote->>'retail_price_cents')::integer, v_plan.promotion_label,
        (v_quote->>'minimum_paid_players')::integer, v_complimentary_spots,
        v_allocated_cost_cents, (v_quote->>'estimated_processing_cents')::integer,
        (v_quote->>'operating_reserve_cents')::integer,
        (v_quote->>'target_contribution_cents')::integer,
        (v_quote->>'target_margin_bps')::integer,
        (v_quote->>'floor_price_cents')::integer,
        coalesce(v_plan.subsidy_cents, 0), v_plan.subsidy_reason, v_plan.subsidy_budget_owner,
        case when coalesce(v_plan.subsidy_cents, 0) > 0 then v_plan.configured_by else null end,
        coalesce(v_plan.absorbed_tax_cents, 0),
        coalesce(v_plan.cash_host_compensation_cents, 0),
        (v_quote->>'contribution_cents')::integer,
        (v_quote->>'contribution_margin_bps')::integer,
        (v_quote->>'guardrail_passed')::boolean
    )
    returning id into v_snapshot_id;

    update public.matches
       set price_per_player = (v_quote->>'retail_price_cents')::integer,
           pricing_snapshot_id = v_snapshot_id,
           pricing_version = 1,
           pricing_promotion_label = v_plan.promotion_label
     where id = new.id;

    insert into public.complimentary_spots(match_id, recipient_id, reason_code)
    values (new.id, new.host_id, 'host');

    insert into public.pricing_events(
        event_name, match_id, facility_id, booking_block_id, actor_id, dimensions
    ) values (
        'game_published', new.id, v_plan.facility_id, v_plan.booking_block_id,
        new.host_id, v_quote || jsonb_build_object(
            'format', v_plan.field_size,
            'capacity', new.player_cap,
            'minimum_attendance', new.min_players,
            'linked_partition_count', (
                select count(*) from public.slot_booking_allocations
                 where booking_block_id = v_plan.booking_block_id
            )
        )
    );
    if nullif(btrim(v_plan.promotion_label), '') is not null then
        insert into public.pricing_events(
            event_name, match_id, facility_id, booking_block_id, actor_id, dimensions
        ) values (
            'promotion_applied', new.id, v_plan.facility_id,
            v_plan.booking_block_id, new.host_id,
            jsonb_build_object(
                'promotion', v_plan.promotion_label,
                'retail_price_cents', (v_quote->>'retail_price_cents')::integer,
                'subsidy_revenue_cents', v_plan.subsidy_cents,
                'format', v_plan.field_size
            )
        );
    end if;
    return new;
end;
$$;

drop trigger if exists matches_attach_pricing_snapshot on public.matches;
create trigger matches_attach_pricing_snapshot
after insert on public.matches
for each row execute function public.attach_match_pricing_snapshot();
revoke execute on function public.attach_match_pricing_snapshot()
    from public, anon, authenticated;

-- Prevent direct repricing or economic roster changes after publication.
create or replace function public.protect_published_match_pricing()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    if old.pricing_snapshot_id is not null and (
        new.price_per_player is distinct from old.price_per_player
        or new.pricing_snapshot_id is distinct from old.pricing_snapshot_id
        or new.pricing_version is distinct from old.pricing_version
        or new.pricing_promotion_label is distinct from old.pricing_promotion_label
        or new.player_cap is distinct from old.player_cap
        or new.min_players is distinct from old.min_players
    ) then
        raise exception 'Published game pricing and roster economics are immutable.';
    end if;
    return new;
end;
$$;

drop trigger if exists matches_protect_published_pricing on public.matches;
create trigger matches_protect_published_pricing
before update on public.matches
for each row execute function public.protect_published_match_pricing();
revoke execute on function public.protect_published_match_pricing()
    from public, anon, authenticated;

revoke update (price_per_player, pricing_snapshot_id, pricing_version, pricing_promotion_label)
    on public.matches from anon, authenticated;

create or replace function public.preserve_pricing_snapshot_history()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    if (to_jsonb(new) - 'locked_at') <> (to_jsonb(old) - 'locked_at')
       or (old.locked_at is not null and new.locked_at is distinct from old.locked_at) then
        raise exception 'Pricing snapshots are immutable.';
    end if;
    return new;
end;
$$;

drop trigger if exists pricing_snapshots_immutable on public.match_pricing_snapshots;
create trigger pricing_snapshots_immutable
before update on public.match_pricing_snapshots
for each row execute function public.preserve_pricing_snapshot_history();
revoke execute on function public.preserve_pricing_snapshot_history()
    from public, anon, authenticated;

create or replace function public.enforce_payment_pricing_snapshot()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
    v_snapshot public.match_pricing_snapshots%rowtype;
begin
    select * into v_snapshot
      from public.match_pricing_snapshots
     where id = new.pricing_snapshot_id;
    if not found
       or v_snapshot.match_id <> new.match_id
       or v_snapshot.version <> new.pricing_version
       or v_snapshot.retail_price_cents <> new.amount_cents then
        raise exception 'Payment amount does not match the immutable game pricing snapshot.';
    end if;
    return new;
end;
$$;

drop trigger if exists payments_enforce_pricing_snapshot on public.payments;
create trigger payments_enforce_pricing_snapshot
before insert or update of match_id, amount_cents, pricing_snapshot_id, pricing_version
on public.payments
for each row execute function public.enforce_payment_pricing_snapshot();
revoke execute on function public.enforce_payment_pricing_snapshot()
    from public, anon, authenticated;

-- First successful payment locks the quote. The ledger and Stripe metadata carry
-- the same snapshot/version/amount, so later refunds never rewrite history.
create or replace function public.lock_pricing_on_successful_payment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.status = 'succeeded' and old.status is distinct from 'succeeded' then
        update public.match_pricing_snapshots
           set locked_at = coalesce(locked_at, now())
         where id = new.pricing_snapshot_id;
        insert into public.pricing_events(event_name, match_id, actor_id, dimensions)
        values (
            'payment_succeeded', new.match_id, new.player_id,
            jsonb_build_object(
                'retail_price_cents', new.amount_cents,
                'pricing_version', new.pricing_version,
                'payment_method_category', 'stripe'
            )
        );
    end if;
    return new;
end;
$$;

drop trigger if exists payments_lock_pricing on public.payments;
create trigger payments_lock_pricing
after update of status on public.payments
for each row execute function public.lock_pricing_on_successful_payment();
revoke execute on function public.lock_pricing_on_successful_payment()
    from public, anon, authenticated;

-- 4. Preserve existing paid obligations with explicit legacy snapshots ----------

insert into public.match_pricing_snapshots(
    match_id, version, retail_price_cents, minimum_paid_players,
    complimentary_spots, allocated_field_cost_cents, estimated_processing_cents,
    operating_reserve_cents, target_contribution_cents, target_margin_bps,
    floor_price_cents, modeled_contribution_cents, modeled_margin_bps,
    guardrail_passed, legacy_backfill, locked_at
)
select
    m.id, 1, coalesce(m.price_per_player, 0),
    greatest(m.min_players - 1, 0), 1,
    greatest(round(coalesce(s.base_price, 0) * 100)::integer, 0),
    0, 0, 0, 0, null, 0, 0, false, true,
    case when exists (
        select 1 from public.payments p
         where p.match_id = m.id and p.status = 'succeeded'
    ) then now() else null end
from public.matches m
join public.slots s on s.id = m.slot_id
where m.pricing_snapshot_id is null
on conflict (match_id, version) do nothing;

update public.matches m
   set pricing_snapshot_id = ps.id,
       pricing_version = ps.version,
       price_per_player = ps.retail_price_cents
  from public.match_pricing_snapshots ps
 where ps.match_id = m.id
   and ps.version = 1
   and m.pricing_snapshot_id is null;

insert into public.complimentary_spots(match_id, recipient_id, reason_code)
select m.id, m.host_id, 'host'
  from public.matches m
 where m.host_id is not null
on conflict (match_id, recipient_id) do nothing;

update public.payments p
   set pricing_snapshot_id = m.pricing_snapshot_id,
       pricing_version = m.pricing_version
  from public.matches m
 where m.id = p.match_id
   and p.pricing_snapshot_id is null;

alter table public.payments
    alter column pricing_snapshot_id set not null,
    alter column pricing_version set not null;

-- Free/paid authorization now reads the retail snapshot, never wholesale.
create or replace function public.match_is_free(p_match_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(m.price_per_player, -1) = 0
      from public.matches m
     where m.id = p_match_id
       and m.pricing_snapshot_id is not null;
$$;

-- Paid waitlist helpers must also use retail price, not slots.base_price.
create or replace function public.assign_reservation_status()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_cap int;
    v_occupied int;
    v_price int;
begin
    select m.player_cap, m.price_per_player
      into v_cap, v_price
      from public.matches m
     where m.id = new.match_id
       and m.pricing_snapshot_id is not null
     for update;
    if v_cap is null then raise exception 'Match or authoritative price not found'; end if;
    select count(*) into v_occupied from public.reservations
     where match_id = new.match_id and status in ('confirmed', 'pending_payment');
    if v_price > 0 and new.payment_status = 'pending' and v_occupied < v_cap then
        new.status := 'pending_payment';
        new.payment_deadline := coalesce(new.payment_deadline, now() + interval '10 minutes');
    else
        new.status := case when v_occupied < v_cap then 'confirmed' else 'waitlist' end;
        new.payment_deadline := null;
    end if;
    return new;
end;
$$;

create or replace function public.claim_paid_spot(
    p_match_id uuid,
    p_player_id uuid,
    p_position text default 'any',
    p_note text default null
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_cap int;
    v_occupied int;
    v_price int;
    v_start timestamptz;
    v_existing public.reservations%rowtype;
begin
    select m.player_cap, m.price_per_player, s.start_time
      into v_cap, v_price, v_start
      from public.matches m
      join public.slots s on s.id = m.slot_id
     where m.id = p_match_id and m.status <> 'cancelled'
       and m.pricing_snapshot_id is not null
     for update of m;
    if v_cap is null or v_start <= now() then return 'unavailable'; end if;
    if v_price <= 0 then return 'free'; end if;

    select * into v_existing from public.reservations
     where match_id = p_match_id and player_id = p_player_id for update;
    if found then
        if v_existing.status = 'confirmed' then return 'confirmed'; end if;
        if v_existing.status = 'pending_payment' and v_existing.payment_deadline > now()
            then return 'pending_payment'; end if;
        return 'unavailable';
    end if;
    select count(*) into v_occupied from public.reservations
     where match_id = p_match_id and status in ('confirmed', 'pending_payment');
    if v_occupied >= v_cap then return 'unavailable'; end if;
    insert into public.reservations(
        match_id, player_id, payment_status, payment_deadline, position, note
    ) values (
        p_match_id, p_player_id, 'pending', now() + interval '10 minutes',
        coalesce(nullif(p_position, ''), 'any'), nullif(p_note, '')
    );
    return 'pending_payment';
end;
$$;

revoke all on function public.claim_paid_spot(uuid, uuid, text, text) from public, anon, authenticated;
grant execute on function public.claim_paid_spot(uuid, uuid, text, text) to service_role;

create or replace function public.promote_from_waitlist()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_cap int;
    v_occupied int;
    v_next_id uuid;
    v_price int;
begin
    if old.status not in ('confirmed', 'pending_payment') then return null; end if;
    select m.player_cap, m.price_per_player
      into v_cap, v_price from public.matches m
     where m.id = old.match_id and m.status <> 'cancelled'
       and m.pricing_snapshot_id is not null for update;
    if v_cap is null then return null; end if;
    select count(*) into v_occupied from public.reservations
     where match_id = old.match_id and status in ('confirmed', 'pending_payment');
    if v_occupied < v_cap then
        select id into v_next_id from public.reservations
         where match_id = old.match_id and status = 'waitlist'
         order by created_at asc limit 1 for update skip locked;
        if v_next_id is not null then
            update public.reservations
               set status = case when v_price > 0 then 'pending_payment' else 'confirmed' end,
                   payment_status = case when v_price > 0 then 'pending' else 'free' end,
                   payment_deadline = case when v_price > 0 then now() + interval '10 minutes' else null end
             where id = v_next_id;
        end if;
    end if;
    return null;
end;
$$;

-- 5. Actual economics and finance-only projection -------------------------

create or replace function public.recompute_match_economics(p_match_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_snapshot public.match_pricing_snapshots%rowtype;
    v_gross bigint;
    v_refunds bigint;
    v_disputed bigint;
    v_processing bigint;
    v_actual bigint;
begin
    select * into v_snapshot from public.match_pricing_snapshots
     where match_id = p_match_id order by version desc limit 1;
    if not found then return; end if;
    select
        coalesce(sum(amount_cents) filter (where status = 'succeeded'), 0),
        coalesce(sum(refunded_cents) filter (where status = 'succeeded'), 0),
        coalesce(sum(disputed_cents) filter (where status = 'succeeded'), 0),
        coalesce(sum(coalesce(
            processing_fee_cents,
            round(amount_cents * coalesce(pp.percentage_processing_fee_bps, 290) / 10000.0)::integer
                + coalesce(pp.fixed_processing_fee_cents, 30)
        )) filter (where p.status = 'succeeded'), 0)
      into v_gross, v_refunds, v_disputed, v_processing
      from public.payments p
      left join public.pricing_policies pp on pp.id = v_snapshot.pricing_policy_id
     where p.match_id = p_match_id;
    v_actual := v_gross + v_snapshot.subsidy_cents - v_refunds - v_disputed - v_processing
        - v_snapshot.allocated_field_cost_cents - v_snapshot.operating_reserve_cents
        - v_snapshot.absorbed_tax_cents - v_snapshot.cash_host_compensation_cents;

    insert into public.match_economics_results(
        match_id, gross_revenue_cents, subsidy_revenue_cents, refunded_cents, disputed_cents,
        processing_cents, allocated_field_cost_cents, operating_cost_cents,
        contribution_cents, modeled_contribution_cents, variance_cents, calculated_at
    ) values (
        p_match_id, v_gross, v_snapshot.subsidy_cents, v_refunds, v_disputed, v_processing,
        v_snapshot.allocated_field_cost_cents,
        v_snapshot.operating_reserve_cents + v_snapshot.absorbed_tax_cents
            + v_snapshot.cash_host_compensation_cents,
        v_actual, v_snapshot.modeled_contribution_cents,
        v_actual - v_snapshot.modeled_contribution_cents, now()
    )
    on conflict (match_id) do update set
        gross_revenue_cents = excluded.gross_revenue_cents,
        subsidy_revenue_cents = excluded.subsidy_revenue_cents,
        refunded_cents = excluded.refunded_cents,
        disputed_cents = excluded.disputed_cents,
        processing_cents = excluded.processing_cents,
        allocated_field_cost_cents = excluded.allocated_field_cost_cents,
        operating_cost_cents = excluded.operating_cost_cents,
        contribution_cents = excluded.contribution_cents,
        modeled_contribution_cents = excluded.modeled_contribution_cents,
        variance_cents = excluded.variance_cents,
        calculated_at = excluded.calculated_at;

    insert into public.pricing_events(event_name, match_id, dimensions)
    values (
        'pricing_model_variance_recorded', p_match_id,
        jsonb_build_object(
            'modeled_contribution_cents', v_snapshot.modeled_contribution_cents,
            'actual_contribution_cents', v_actual,
            'variance_cents', v_actual - v_snapshot.modeled_contribution_cents
        )
    );
end;
$$;

revoke all on function public.recompute_match_economics(uuid) from public, anon, authenticated;
grant execute on function public.recompute_match_economics(uuid) to service_role;

create or replace function public.finance_match_economics(p_match_id uuid default null)
returns setof public.match_economics_results
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.is_admin() then raise exception 'Finance or administrator access required.'; end if;
    return query
        select e.* from public.match_economics_results e
         where p_match_id is null or e.match_id = p_match_id
         order by e.calculated_at desc;
end;
$$;

revoke all on function public.finance_match_economics(uuid) from public, anon;
grant execute on function public.finance_match_economics(uuid) to authenticated;

create or replace function public.recompute_completed_match_economics()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_match record;
    v_count integer := 0;
begin
    for v_match in
        select m.id
          from public.matches m
          join public.slots s on s.id = m.slot_id
         where s.end_time <= now()
           and m.pricing_snapshot_id is not null
         order by s.end_time desc
         limit 500
    loop
        perform public.recompute_match_economics(v_match.id);
        if not exists (
            select 1 from public.pricing_events e
             where e.event_name = 'game_completed' and e.match_id = v_match.id
        ) then
            insert into public.pricing_events(event_name, match_id)
            values ('game_completed', v_match.id);
        end if;
        v_count := v_count + 1;
    end loop;
    return v_count;
end;
$$;

revoke all on function public.recompute_completed_match_economics() from public, anon, authenticated;
grant execute on function public.recompute_completed_match_economics() to service_role;

select cron.unschedule('recompute-match-economics-hourly')
 where exists (select 1 from cron.job where jobname = 'recompute-match-economics-hourly');

select cron.schedule(
    'recompute-match-economics-hourly',
    '17 * * * *',
    $cron$select public.recompute_completed_match_economics();$cron$
);
