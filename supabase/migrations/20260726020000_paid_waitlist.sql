-- Paid waitlist state machine.
--
-- A paid waitlist entry is free. When capacity opens, the first player receives
-- a 10-minute `pending_payment` hold. Only a verified Stripe success changes the
-- hold to `confirmed`; expired holds are deleted and the next player is offered
-- the spot. Confirmed + pending_payment rows both occupy capacity.

-- 1. Reservation payment/claim state --------------------------------------

alter table public.reservations
    add column if not exists payment_deadline timestamptz;

alter table public.reservations
    drop constraint if exists reservations_status_check;

alter table public.reservations
    add constraint reservations_status_check
    check (status in ('confirmed', 'waitlist', 'pending_payment'));

alter table public.reservations
    drop constraint if exists reservations_payment_status_check;

alter table public.reservations
    add constraint reservations_payment_status_check
    check (payment_status in ('free', 'pending', 'paid'));

create index if not exists reservations_expiring_claims_idx
    on public.reservations(payment_deadline)
    where status = 'pending_payment';

-- 2. Capacity-aware insert assignment -------------------------------------

create or replace function public.assign_reservation_status()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_cap int;
    v_occupied int;
    v_price numeric;
begin
    select m.player_cap, coalesce(s.base_price, 0)
      into v_cap, v_price
      from public.matches m
      join public.slots s on s.id = m.slot_id
     where m.id = new.match_id
       for update of m;

    if v_cap is null then raise exception 'Match not found'; end if;

    select count(*) into v_occupied
      from public.reservations
     where match_id = new.match_id
       and status in ('confirmed', 'pending_payment');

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

-- 3. Fullness includes unpaid holds ---------------------------------------

create or replace function public.sync_match_fullness()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_match_id uuid := coalesce(new.match_id, old.match_id);
    v_cap int;
    v_occupied int;
begin
    select player_cap into v_cap from public.matches where id = v_match_id;
    select count(*) into v_occupied
      from public.reservations
     where match_id = v_match_id
       and status in ('confirmed', 'pending_payment');

    update public.matches
       set status = case
           when status = 'cancelled' then 'cancelled'
           when v_occupied >= v_cap then 'full'
           else 'open'
       end
     where id = v_match_id;

    return null;
end;
$$;

drop trigger if exists reservations_sync_fullness on public.reservations;
create trigger reservations_sync_fullness
after insert or delete or update of status on public.reservations
for each row execute function public.sync_match_fullness();

-- 4. Join a full game's waitlist without paying ---------------------------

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
    v_cap int;
    v_occupied int;
    v_status text;
begin
    if v_player is null then raise exception 'Not signed in'; end if;

    select player_cap, status
      into v_cap, v_status
      from public.matches
     where id = p_match_id
       for update;

    if v_cap is null or v_status = 'cancelled' then
        raise exception 'Game not found';
    end if;

    if exists (
        select 1 from public.reservations
         where match_id = p_match_id and player_id = v_player
    ) then
        return;
    end if;

    select count(*) into v_occupied
      from public.reservations
     where match_id = p_match_id
       and status in ('confirmed', 'pending_payment');

    if v_occupied < v_cap then
        raise exception 'A spot is available; join and pay to confirm it';
    end if;

    insert into public.reservations(match_id, player_id, payment_status, position, note)
    values (
        p_match_id,
        v_player,
        'free',
        coalesce(nullif(p_position, ''), 'any'),
        nullif(p_note, '')
    );
end;
$$;

revoke all on function public.join_match_waitlist(uuid, text, text) from public, anon;
grant execute on function public.join_match_waitlist(uuid, text, text) to authenticated;

-- 5. Service-only paid hold + confirmation --------------------------------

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
    v_price numeric;
    v_start timestamptz;
    v_existing public.reservations%rowtype;
begin
    select m.player_cap, coalesce(s.base_price, 0), s.start_time
      into v_cap, v_price, v_start
      from public.matches m
      join public.slots s on s.id = m.slot_id
     where m.id = p_match_id
       and m.status <> 'cancelled'
       for update of m;

    if v_cap is null or v_start <= now() then return 'unavailable'; end if;
    if v_price <= 0 then return 'free'; end if;

    select * into v_existing
      from public.reservations
     where match_id = p_match_id
       and player_id = p_player_id
     for update;

    if found then
        if v_existing.status = 'confirmed' then return 'confirmed'; end if;
        if v_existing.status = 'pending_payment'
           and v_existing.payment_deadline > now() then
            return 'pending_payment';
        end if;
        return 'unavailable';
    end if;

    select count(*) into v_occupied
      from public.reservations
     where match_id = p_match_id
       and status in ('confirmed', 'pending_payment');

    if v_occupied >= v_cap then return 'unavailable'; end if;

    insert into public.reservations(
        match_id, player_id, payment_status, payment_deadline, position, note
    )
    values (
        p_match_id,
        p_player_id,
        'pending',
        now() + interval '10 minutes',
        coalesce(nullif(p_position, ''), 'any'),
        nullif(p_note, '')
    );

    return 'pending_payment';
end;
$$;

revoke all on function public.claim_paid_spot(uuid, uuid, text, text) from public, anon, authenticated;
grant execute on function public.claim_paid_spot(uuid, uuid, text, text) to service_role;

create or replace function public.confirm_paid_spot(
    p_match_id uuid,
    p_player_id uuid
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_status text;
begin
    select status into v_status
      from public.reservations
     where match_id = p_match_id
       and player_id = p_player_id
     for update;

    if v_status = 'confirmed' then return true; end if;

    update public.reservations
       set status = 'confirmed',
           payment_status = 'paid',
           payment_deadline = null
     where match_id = p_match_id
       and player_id = p_player_id
       and status = 'pending_payment'
       and payment_deadline > now();

    return found;
end;
$$;

revoke all on function public.confirm_paid_spot(uuid, uuid) from public, anon, authenticated;
grant execute on function public.confirm_paid_spot(uuid, uuid) to service_role;

-- 6. Ordered paid/free promotion ------------------------------------------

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
    v_price numeric;
begin
    if old.status not in ('confirmed', 'pending_payment') then return null; end if;

    select m.player_cap, coalesce(s.base_price, 0)
      into v_cap, v_price
      from public.matches m
      join public.slots s on s.id = m.slot_id
     where m.id = old.match_id
       and m.status <> 'cancelled'
       for update of m;

    if v_cap is null then return null; end if;

    select count(*) into v_occupied
      from public.reservations
     where match_id = old.match_id
       and status in ('confirmed', 'pending_payment');

    if v_occupied < v_cap then
        select id into v_next_id
          from public.reservations
         where match_id = old.match_id
           and status = 'waitlist'
         order by created_at asc
         limit 1
         for update skip locked;

        if v_next_id is not null then
            if v_price > 0 then
                update public.reservations
                   set status = 'pending_payment',
                       payment_status = 'pending',
                       payment_deadline = now() + interval '10 minutes'
                 where id = v_next_id;
            else
                update public.reservations
                   set status = 'confirmed',
                       payment_status = 'free',
                       payment_deadline = null
                 where id = v_next_id;
            end if;
        end if;
    end if;

    return null;
end;
$$;

revoke execute on function public.promote_from_waitlist() from public, anon, authenticated;

-- 7. Expire unpaid offers and advance the queue every minute --------------

create or replace function public.expire_paid_waitlist_claims()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_deleted integer;
begin
    delete from public.reservations
     where status = 'pending_payment'
       and payment_deadline <= now();
    get diagnostics v_deleted = row_count;
    return v_deleted;
end;
$$;

revoke all on function public.expire_paid_waitlist_claims() from public, anon, authenticated;
grant execute on function public.expire_paid_waitlist_claims() to service_role;

select cron.unschedule('expire-paid-waitlist-claims-1m')
 where exists (
    select 1 from cron.job where jobname = 'expire-paid-waitlist-claims-1m'
 );

select cron.schedule(
    'expire-paid-waitlist-claims-1m',
    '* * * * *',
    $cron$select public.expire_paid_waitlist_claims();$cron$
);
