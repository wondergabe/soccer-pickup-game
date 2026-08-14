-- Rollback snapshot captured immediately before the 1.1 backend deploy.
--
-- Restores the pre-20260812060000 definitions of the two functions that the
-- editable-session-field-cost migration replaces. Apply this file to revert the
-- field-cost behavior change without touching anything else.
--
-- Note: 20260811000000_kickr_booked_venues is purely additive (a new column, a
-- CHECK constraint, an index, and three new RPCs). To reverse it, drop the three
-- portal_* functions and the facilities_operating_model_check constraint,
-- facilities_operating_model_idx index, and facilities.operating_model column.

CREATE OR REPLACE FUNCTION public.protect_published_match_pricing()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
$function$
;

CREATE OR REPLACE FUNCTION public.update_slot_price(p_slot_id uuid, p_new_price numeric)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
    v_facility_id uuid;
    v_status      text;
begin
    if p_new_price is null or p_new_price < 0 then
        raise exception 'Price must be zero or greater.';
    end if;

    select facility_id, status into v_facility_id, v_status
    from public.slots
    where id = p_slot_id;

    if not found then
        raise exception 'Slot % does not exist.', p_slot_id;
    end if;

    -- Caller must manage this slot's facility (or be an admin).
    perform public.assert_can_manage_facility(v_facility_id);

    if v_status <> 'open' then
        raise exception 'Cannot reprice a slot that is not open (status is %).', v_status;
    end if;

    if exists (
        select 1
        from public.reservations r
        join public.matches m on m.id = r.match_id
        where m.slot_id = p_slot_id
    ) then
        raise exception 'Cannot reprice a slot that already has reservations.';
    end if;

    if exists (
        select 1 from public.matches m
        where m.slot_id = p_slot_id and m.status <> 'cancelled'
    ) then
        raise exception 'Cannot reprice a slot with a claimed game.';
    end if;

    update public.slots set base_price = p_new_price where id = p_slot_id;
end;
$function$
;
