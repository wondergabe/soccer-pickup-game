-- Paid-only player reservations, explicit host exemption, and server-owned
-- payment-attempt idempotency.

-- 1. Every discoverable game has a positive immutable player price ------------

insert into public.match_pricing_snapshots (
    match_id, version, pricing_policy_id, retail_price_cents, promotion_label,
    minimum_paid_players, complimentary_spots, allocated_field_cost_cents,
    estimated_processing_cents, operating_reserve_cents,
    target_contribution_cents, target_margin_bps, floor_price_cents,
    subsidy_cents, subsidy_reason, subsidy_budget_owner, subsidy_approved_by,
    absorbed_tax_cents, cash_host_compensation_cents,
    modeled_contribution_cents, modeled_margin_bps, guardrail_passed,
    legacy_backfill
)
select
    old.match_id,
    old.version + 1,
    old.pricing_policy_id,
    1499,
    old.promotion_label,
    old.minimum_paid_players,
    old.complimentary_spots,
    old.allocated_field_cost_cents,
    old.estimated_processing_cents,
    old.operating_reserve_cents,
    old.target_contribution_cents,
    old.target_margin_bps,
    greatest(coalesce(old.floor_price_cents, 0), 1499),
    old.subsidy_cents,
    old.subsidy_reason,
    old.subsidy_budget_owner,
    old.subsidy_approved_by,
    old.absorbed_tax_cents,
    old.cash_host_compensation_cents,
    old.modeled_contribution_cents,
    old.modeled_margin_bps,
    true,
    true
from public.matches m
join public.match_pricing_snapshots old on old.id = m.pricing_snapshot_id
where coalesce(m.price_per_player, 0) <= 0
on conflict (match_id, version) do nothing;

alter table public.matches disable trigger matches_protect_published_pricing;
update public.matches m
set price_per_player = replacement.retail_price_cents,
    pricing_snapshot_id = replacement.id,
    pricing_version = replacement.version
from public.match_pricing_snapshots replacement
where replacement.match_id = m.id
  and replacement.version = (
      select max(candidate.version)
      from public.match_pricing_snapshots candidate
      where candidate.match_id = m.id
  )
  and coalesce(m.price_per_player, 0) <= 0;
alter table public.matches enable trigger matches_protect_published_pricing;

alter table public.matches
    add column if not exists price_per_player_cents integer
    generated always as (price_per_player) stored;

create or replace function public.require_positive_player_price()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
    v_match public.matches%rowtype;
begin
    select * into v_match from public.matches where id = new.id;
    if v_match.status in ('open', 'full') and (
        coalesce(v_match.price_per_player, 0) <= 0
        or v_match.pricing_snapshot_id is null
        or coalesce(v_match.pricing_version, 0) <= 0
    ) then
        raise exception 'Player-joinable games require a positive versioned player price.';
    end if;
    return null;
end;
$$;

drop trigger if exists matches_require_positive_player_price on public.matches;
create constraint trigger matches_require_positive_player_price
after insert or update of status, price_per_player, pricing_snapshot_id, pricing_version
on public.matches
deferrable initially deferred
for each row execute function public.require_positive_player_price();

revoke execute on function public.require_positive_player_price()
    from public, anon, authenticated;

-- 2. Host coverage is a reservation exemption, never a zero-priced game ----------

alter table public.reservations
    add column if not exists exemption_reason text,
    add column if not exists amount_paid_cents integer not null default 0;

alter table public.reservations
    drop constraint if exists reservations_payment_status_check;
alter table public.reservations
    drop constraint if exists reservations_exemption_reason_check;
alter table public.reservations
    drop constraint if exists reservations_amount_paid_cents_check;

update public.reservations r
set payment_status = 'exempt_host',
    exemption_reason = 'host',
    amount_paid_cents = 0,
    status = 'confirmed',
    payment_deadline = null
from public.matches m
where m.id = r.match_id
  and m.host_id = r.player_id;

update public.reservations r
set payment_status = 'paid',
    exemption_reason = null,
    amount_paid_cents = p.amount_cents
from public.payments p,
     public.matches m
where p.match_id = r.match_id
  and p.player_id = r.player_id
  and p.status = 'succeeded'
  and m.id = r.match_id
  and r.player_id is distinct from m.host_id
  and p.amount_cents = m.price_per_player
  and p.pricing_snapshot_id = m.pricing_snapshot_id
  and p.pricing_version = m.pricing_version;

update public.reservations r
set status = case when r.status = 'confirmed' then 'pending_payment' else r.status end,
    payment_status = 'pending',
    exemption_reason = null,
    amount_paid_cents = 0,
    payment_deadline = case
        when r.status = 'confirmed' then now() + interval '10 minutes'
        when r.status = 'pending_payment'
            then coalesce(r.payment_deadline, now() + interval '10 minutes')
        else r.payment_deadline
    end
where exists (
        select 1
        from public.matches m
        where m.id = r.match_id
          and m.host_id is distinct from r.player_id
    )
  and not exists (
        select 1
        from public.payments p
        join public.matches m on m.id = p.match_id
        where p.match_id = r.match_id
          and p.player_id = r.player_id
          and p.status = 'succeeded'
          and p.amount_cents = m.price_per_player
          and p.pricing_snapshot_id = m.pricing_snapshot_id
          and p.pricing_version = m.pricing_version
    );

alter table public.reservations
    add constraint reservations_payment_status_check
        check (payment_status in ('pending', 'paid', 'refunded', 'exempt_host')),
    add constraint reservations_exemption_reason_check
        check (
            (payment_status = 'exempt_host' and exemption_reason = 'host')
            or (payment_status <> 'exempt_host' and exemption_reason is null)
        ),
    add constraint reservations_amount_paid_cents_check
        check (amount_paid_cents >= 0);

create or replace function public.enforce_reservation_payment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_host_id uuid;
    v_player_price integer;
    v_pricing_snapshot_id uuid;
    v_pricing_version integer;
    v_paid_amount integer;
begin
    select m.host_id, m.price_per_player, m.pricing_snapshot_id, m.pricing_version
      into v_host_id, v_player_price, v_pricing_snapshot_id, v_pricing_version
    from public.matches m
    where m.id = new.match_id;

    if new.player_id = v_host_id then
        if tg_op <> 'INSERT' and old.payment_status <> 'exempt_host' then
            raise exception 'Host exemption can only be created with the hosted game.';
        end if;
        new.status := 'confirmed';
        new.payment_status := 'exempt_host';
        new.exemption_reason := 'host';
        new.amount_paid_cents := 0;
        new.payment_deadline := null;
        return new;
    end if;

    if new.payment_status = 'exempt_host' or new.exemption_reason is not null then
        raise exception 'Only the game host can receive the host exemption.';
    end if;

    if new.status = 'confirmed' then
        select p.amount_cents into v_paid_amount
        from public.payments p
        where p.match_id = new.match_id
          and p.player_id = new.player_id
          and p.status = 'succeeded'
          and p.pricing_snapshot_id = v_pricing_snapshot_id
          and p.pricing_version = v_pricing_version
        order by p.created_at desc
        limit 1;
        if v_paid_amount is null
           or v_paid_amount <= 0
           or v_paid_amount <> v_player_price then
            raise exception 'A verified payment for the exact player price is required before confirmation.';
        end if;
        new.payment_status := 'paid';
        new.amount_paid_cents := v_paid_amount;
    elsif new.status in ('waitlist', 'pending_payment') then
        new.payment_status := 'pending';
        new.amount_paid_cents := 0;
    end if;
    new.exemption_reason := null;
    return new;
end;
$$;

drop trigger if exists zz_reservations_enforce_payment on public.reservations;
create trigger zz_reservations_enforce_payment
before insert or update of status, payment_status, exemption_reason, amount_paid_cents
on public.reservations
for each row execute function public.enforce_reservation_payment();

revoke execute on function public.enforce_reservation_payment()
    from public, anon, authenticated;

drop policy if exists "players insert own reservation (free games only)"
    on public.reservations;
drop policy if exists "players insert own reservation"
    on public.reservations;
drop policy if exists "Players can insert their reservations"
    on public.reservations;
drop policy if exists "Players can RSVP themselves"
    on public.reservations;
revoke insert on public.reservations from anon, authenticated;

-- 3. Paid-only waitlist queue ---------------------------------------------------

create or replace function public.join_match_waitlist(
    p_match_id uuid,
    p_position text default 'any',
    p_note text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_player uuid := auth.uid();
    v_cap integer;
    v_occupied integer;
    v_status text;
    v_price integer;
begin
    if v_player is null then
        raise exception 'Not signed in';
    end if;

    select m.player_cap, m.status, m.price_per_player
      into v_cap, v_status, v_price
      from public.matches m
     where m.id = p_match_id
       and m.pricing_snapshot_id is not null
       and coalesce(m.pricing_version, 0) > 0
     for update;

    if v_cap is null or v_status = 'cancelled' then
        raise exception 'Game not found';
    end if;
    if coalesce(v_price, 0) <= 0 then
        raise exception 'A positive player price is required';
    end if;
    if exists (
        select 1
          from public.reservations
         where match_id = p_match_id
           and player_id = v_player
    ) then
        return;
    end if;

    select count(*)
      into v_occupied
      from public.reservations
     where match_id = p_match_id
       and status in ('confirmed', 'pending_payment');

    if v_occupied < v_cap then
        raise exception 'A spot is available; review and pay to confirm it';
    end if;

    insert into public.reservations (
        match_id, player_id, status, payment_status, payment_deadline,
        position, note, exemption_reason, amount_paid_cents
    )
    values (
        p_match_id,
        v_player,
        'waitlist',
        'pending',
        null,
        case lower(coalesce(nullif(p_position, ''), 'any'))
            when 'striker' then 'st'
            when 'forward' then 'st'
            when 'midfield' then 'cm'
            when 'midfielder' then 'cm'
            when 'defense' then 'cb'
            when 'defence' then 'cb'
            when 'defender' then 'cb'
            when 'goalkeeper' then 'gk'
            when 'goalie' then 'gk'
            when 'keeper' then 'gk'
            when 'st' then 'st'
            when 'cm' then 'cm'
            when 'cb' then 'cb'
            when 'gk' then 'gk'
            else 'any'
        end,
        nullif(p_note, ''),
        null,
        0
    );
end;
$$;

revoke all on function public.join_match_waitlist(uuid, text, text)
    from public, anon;
grant execute on function public.join_match_waitlist(uuid, text, text)
    to authenticated;

create or replace function public.promote_from_waitlist()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_cap integer;
    v_occupied integer;
    v_next_id uuid;
begin
    if old.status not in ('confirmed', 'pending_payment') then
        return null;
    end if;

    select m.player_cap
      into v_cap
      from public.matches m
     where m.id = old.match_id
       and m.status <> 'cancelled'
       and m.price_per_player > 0
       and m.pricing_snapshot_id is not null
       and coalesce(m.pricing_version, 0) > 0
     for update;

    if v_cap is null then
        return null;
    end if;

    select count(*)
      into v_occupied
      from public.reservations
     where match_id = old.match_id
       and status in ('confirmed', 'pending_payment');

    if v_occupied < v_cap then
        select id
          into v_next_id
          from public.reservations
         where match_id = old.match_id
           and status = 'waitlist'
         order by created_at asc
         limit 1
         for update skip locked;

        if v_next_id is not null then
            update public.reservations
               set status = 'pending_payment',
                   payment_status = 'pending',
                   payment_deadline = now() + interval '10 minutes',
                   exemption_reason = null,
                   amount_paid_cents = 0
             where id = v_next_id;
        end if;
    end if;

    return null;
end;
$$;

revoke execute on function public.promote_from_waitlist()
    from public, anon, authenticated;

drop trigger if exists reservations_promote_paid_waitlist
    on public.reservations;
create trigger reservations_promote_paid_waitlist
after delete on public.reservations
for each row execute function public.promote_from_waitlist();

-- 4. One reusable open payment attempt per player/game -------------------------

update public.payments stale
set status = 'failed'
where stale.status = 'pending'
  and exists (
      select 1
      from public.payments newer
      where newer.match_id = stale.match_id
        and newer.player_id = stale.player_id
        and newer.status = 'pending'
        and (newer.created_at, newer.id) > (stale.created_at, stale.id)
  );

create unique index if not exists payments_one_open_attempt_idx
    on public.payments(match_id, player_id)
    where status = 'pending';

create or replace function public.begin_join_payment_attempt(
    p_match_id uuid,
    p_player_id uuid,
    p_amount_cents integer,
    p_pricing_snapshot_id uuid,
    p_pricing_version integer
)
returns public.payments
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_attempt public.payments%rowtype;
    v_match public.matches%rowtype;
begin
    select * into v_match
    from public.matches
    where id = p_match_id
    for update;

    if not found
       or p_amount_cents is null
       or p_amount_cents <= 0
       or v_match.price_per_player is distinct from p_amount_cents
       or v_match.pricing_snapshot_id is distinct from p_pricing_snapshot_id
       or v_match.pricing_version is distinct from p_pricing_version then
        raise exception 'Payment attempt does not match the current positive game quote.';
    end if;

    loop
        select * into v_attempt
        from public.payments
        where match_id = p_match_id
          and player_id = p_player_id
          and status = 'pending'
        for update;

        if found then
            if v_attempt.amount_cents <> p_amount_cents
               or v_attempt.pricing_snapshot_id <> p_pricing_snapshot_id
               or v_attempt.pricing_version <> p_pricing_version then
                raise exception 'Open payment attempt does not match the current quote.';
            end if;
            return v_attempt;
        end if;

        begin
            insert into public.payments (
                match_id, player_id, amount_cents, pricing_snapshot_id,
                pricing_version, currency, status
            ) values (
                p_match_id, p_player_id, p_amount_cents, p_pricing_snapshot_id,
                p_pricing_version, 'usd', 'pending'
            )
            returning * into v_attempt;
            return v_attempt;
        exception when unique_violation then
            -- A concurrent request created it; loop and return that same attempt.
        end;
    end loop;
end;
$$;

revoke all on function public.begin_join_payment_attempt(uuid, uuid, integer, uuid, integer)
    from public, anon, authenticated;
grant execute on function public.begin_join_payment_attempt(uuid, uuid, integer, uuid, integer)
    to service_role;

-- 5. Normalize persisted positions to the canonical enum -----------------------

update public.profiles
set preferred_position = case lower(coalesce(preferred_position, 'any'))
    when 'striker' then 'st'
    when 'forward' then 'st'
    when 'midfield' then 'cm'
    when 'midfielder' then 'cm'
    when 'defense' then 'cb'
    when 'defence' then 'cb'
    when 'defender' then 'cb'
    when 'goalkeeper' then 'gk'
    when 'goalie' then 'gk'
    when 'keeper' then 'gk'
    when 'st' then 'st'
    when 'cm' then 'cm'
    when 'cb' then 'cb'
    when 'gk' then 'gk'
    else 'any'
end
where preferred_position is not null;

update public.reservations
set position = case lower(coalesce(position, 'any'))
    when 'striker' then 'st'
    when 'forward' then 'st'
    when 'midfield' then 'cm'
    when 'midfielder' then 'cm'
    when 'defense' then 'cb'
    when 'defence' then 'cb'
    when 'defender' then 'cb'
    when 'goalkeeper' then 'gk'
    when 'goalie' then 'gk'
    when 'keeper' then 'gk'
    when 'st' then 'st'
    when 'cm' then 'cm'
    when 'cb' then 'cb'
    when 'gk' then 'gk'
    else 'any'
end;
