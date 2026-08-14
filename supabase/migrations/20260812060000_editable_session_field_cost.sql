-- Editable session field cost.
--
-- Field cost was writable only while a session was still unclaimed. Two guards
-- closed the door the moment a host claimed the slot:
--
--   * update_slot_price refused any slot carrying a non-cancelled match, and
--   * protect_published_match_pricing rejected every price change on a match
--     that already had a pricing snapshot.
--
-- Together they made an operator typo permanent — a session booked at the wrong
-- field cost could only be fixed by cancelling the game. That immutability
-- exists to keep a quote a player has paid trustworthy, which is a real
-- obligation only once money has actually moved.
--
-- Field cost is now editable for the whole life of a session, up until the
-- first successful payment locks the quote (`match_pricing_snapshots.locked_at`,
-- set by `lock_pricing_on_successful_payment`). Repricing writes a NEW immutable
-- snapshot version rather than mutating history, so every quote a player was
-- ever shown stays auditable, and the retail price is re-derived by the same
-- server-owned `compute_match_pricing_quote` that priced the game originally —
-- an operator sets cost, never the player-facing price.

-- 1. A guarded escape hatch for the immutability trigger ----------------------

-- `protect_published_match_pricing` still rejects every price write it does not
-- recognise. `update_slot_price` announces an authorized reprice by setting a
-- transaction-local GUC to the match it is about to rewrite; nothing else can
-- set it, because the only writer is this SECURITY DEFINER function and the
-- pricing columns remain revoked from anon/authenticated.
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
    ) and coalesce(
        current_setting('kickr.repricing_match', true), ''
    ) is distinct from new.id::text then
        raise exception 'Published game pricing and roster economics are immutable.';
    end if;
    return new;
end;
$$;

revoke execute on function public.protect_published_match_pricing()
    from public, anon, authenticated;

-- 2. Field cost, editable for the life of a session --------------------------

-- Sets a session's field cost. On an unclaimed slot that is the whole job: the
-- cost is read when a host claims it. On a claimed slot the attached game is
-- re-quoted and re-snapshotted so the player price tracks the corrected cost.
create or replace function public.update_slot_price(p_slot_id uuid, p_new_price numeric)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_slot        public.slots%rowtype;
    v_match       public.matches%rowtype;
    v_snapshot    public.match_pricing_snapshots%rowtype;
    v_cost_cents  integer;
    v_comp        integer;
    v_retail      integer;
    v_quote       jsonb;
    v_version     integer;
    v_snapshot_id uuid;
begin
    if p_new_price is null or p_new_price < 0 then
        raise exception 'Field cost must be zero or greater.';
    end if;

    select * into v_slot from public.slots where id = p_slot_id for update;
    if not found then
        raise exception 'Slot % does not exist.', p_slot_id;
    end if;

    perform public.assert_can_manage_facility(v_slot.facility_id);

    if v_slot.status = 'cancelled' then
        raise exception 'Cannot set the field cost of a cancelled session.';
    end if;

    update public.slots set base_price = p_new_price where id = p_slot_id;

    select * into v_match
      from public.matches
     where slot_id = p_slot_id and status <> 'cancelled'
     for update;
    -- No game on this session yet: the new cost is picked up at claim time by
    -- attach_match_pricing_snapshot, so there is nothing else to re-quote.
    if not found or v_match.pricing_snapshot_id is null then
        return;
    end if;

    select * into v_snapshot
      from public.match_pricing_snapshots
     where id = v_match.pricing_snapshot_id;

    -- Once a player has actually paid, the quote they agreed to is an
    -- obligation. Correcting cost from here needs a refund decision, not a
    -- silent reprice.
    if v_snapshot.locked_at is not null or exists (
        select 1 from public.payments
         where match_id = v_match.id and status = 'succeeded'
    ) then
        raise exception
            'This session already has a paid player, so its field cost is locked.';
    end if;

    v_cost_cents := greatest(round(p_new_price * 100)::integer, 0);
    v_comp := least(
        coalesce(v_snapshot.complimentary_spots, 1),
        v_match.min_players - 1
    );

    -- Two passes, exactly as at publish time: the first finds the sustainable
    -- floor for the new cost, the second models the quote at that price.
    v_quote := public.compute_match_pricing_quote(
        v_cost_cents, v_match.player_cap, v_match.min_players, v_comp, 0,
        coalesce(v_snapshot.subsidy_cents, 0),
        coalesce(v_snapshot.absorbed_tax_cents, 0),
        coalesce(v_snapshot.cash_host_compensation_cents, 0)
    );
    v_retail := greatest((v_quote->>'floor_price_cents')::integer, 1);
    v_quote := public.compute_match_pricing_quote(
        v_cost_cents, v_match.player_cap, v_match.min_players, v_comp, v_retail,
        coalesce(v_snapshot.subsidy_cents, 0),
        coalesce(v_snapshot.absorbed_tax_cents, 0),
        coalesce(v_snapshot.cash_host_compensation_cents, 0)
    );

    select coalesce(max(version), 0) + 1 into v_version
      from public.match_pricing_snapshots
     where match_id = v_match.id;

    insert into public.match_pricing_snapshots(
        match_id, version, pricing_policy_id, retail_price_cents, promotion_label,
        minimum_paid_players, complimentary_spots, allocated_field_cost_cents,
        estimated_processing_cents, operating_reserve_cents,
        target_contribution_cents, target_margin_bps, floor_price_cents,
        subsidy_cents, subsidy_reason, subsidy_budget_owner, subsidy_approved_by,
        absorbed_tax_cents, cash_host_compensation_cents,
        modeled_contribution_cents, modeled_margin_bps, guardrail_passed
    ) values (
        v_match.id, v_version, (v_quote->>'pricing_policy_id')::uuid,
        (v_quote->>'retail_price_cents')::integer, v_snapshot.promotion_label,
        (v_quote->>'minimum_paid_players')::integer, v_comp,
        v_cost_cents, (v_quote->>'estimated_processing_cents')::integer,
        (v_quote->>'operating_reserve_cents')::integer,
        (v_quote->>'target_contribution_cents')::integer,
        (v_quote->>'target_margin_bps')::integer,
        (v_quote->>'floor_price_cents')::integer,
        coalesce(v_snapshot.subsidy_cents, 0), v_snapshot.subsidy_reason,
        v_snapshot.subsidy_budget_owner, v_snapshot.subsidy_approved_by,
        coalesce(v_snapshot.absorbed_tax_cents, 0),
        coalesce(v_snapshot.cash_host_compensation_cents, 0),
        (v_quote->>'contribution_cents')::integer,
        (v_quote->>'contribution_margin_bps')::integer,
        (v_quote->>'guardrail_passed')::boolean
    )
    returning id into v_snapshot_id;

    perform set_config('kickr.repricing_match', v_match.id::text, true);
    update public.matches
       set price_per_player = v_retail,
           pricing_snapshot_id = v_snapshot_id,
           pricing_version = v_version
     where id = v_match.id;
    perform set_config('kickr.repricing_match', '', true);

    -- An in-flight checkout still quotes the superseded snapshot, and
    -- begin_join_payment_attempt would wedge on it. Close those attempts so the
    -- player simply re-quotes at the corrected price.
    update public.payments
       set status = 'failed'
     where match_id = v_match.id and status = 'pending';

    insert into public.pricing_events(
        event_name, match_id, facility_id, actor_id, dimensions
    ) values (
        'field_cost_updated', v_match.id, v_slot.facility_id, auth.uid(),
        v_quote || jsonb_build_object(
            'pricing_version', v_version,
            'previous_pricing_version', v_snapshot.version,
            'previous_retail_price_cents', v_snapshot.retail_price_cents,
            'previous_allocated_field_cost_cents',
                v_snapshot.allocated_field_cost_cents
        )
    );
end;
$$;

revoke execute on function public.update_slot_price(uuid, numeric) from anon;
grant execute on function public.update_slot_price(uuid, numeric) to authenticated;
