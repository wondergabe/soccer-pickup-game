-- Feature 3/4 compatibility: both support and safety add neutral APNs event
-- classes. The later safety migration replaces the original check constraint,
-- so restore the union after both feature migrations have applied.

alter table public.push_notification_outbox
    drop constraint if exists push_notification_outbox_event_type_check;
alter table public.push_notification_outbox
    add constraint push_notification_outbox_event_type_check check (event_type in (
        'waitlist_offer',
        'waitlist_offer_expired',
        'spot_confirmed',
        'game_locked_in',
        'game_cancelled',
        'refund_completed',
        'refund_failed',
        'game_reminder_24h',
        'game_reminder_2h',
        'support_case_updated',
        'safety_report_update',
        'safety_account_update'
    ));
