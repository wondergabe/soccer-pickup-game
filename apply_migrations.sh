#!/usr/bin/env bash
#
# apply_migrations.sh — push the local supabase/migrations to the linked project
# and verify the slot-management functions actually exist.
#
# The "function does not exist" error happens because writing a .sql file into
# supabase/migrations/ does NOT apply it — migrations only run when pushed. This
# script does the push, then confirms the three functions are present.
#
# RECOMMENDED — set DB_URL and this pushes directly over the DB connection,
# with no `supabase login` / access token needed, and also runs verification:
#   DB_URL='postgresql://postgres:[PASSWORD]@db.<ref>.supabase.co:5432/postgres' ./apply_migrations.sh
# Get the string from the dashboard → Project Settings → Database → Connection string
# (URI). Replace [PASSWORD] with your database password.
#
# Without DB_URL it falls back to `supabase db push`, which requires auth first
# (run `supabase login`, or export SUPABASE_ACCESS_TOKEN from the dashboard →
# Account → Access Tokens).

set -euo pipefail

# Run from this script's directory (the repo root) so `supabase` finds ./supabase.
cd "$(dirname "$0")"

if ! command -v supabase >/dev/null 2>&1; then
    echo "error: supabase CLI not found. Install it: https://supabase.com/docs/guides/cli" >&2
    exit 1
fi

if [[ -n "${DB_URL:-}" ]]; then
    echo "==> Pushing migrations directly over DB connection (no token needed)…"
    supabase db push --db-url "$DB_URL"
else
    echo "==> Pushing migrations (supabase db push)…"
    echo "    (no DB_URL set — this needs auth; run 'supabase login' first if it fails)"
    supabase db push
fi

VERIFY_SQL="select proname, pg_get_function_arguments(oid) as args
from pg_proc
where proname in ('update_slot_price', 'regenerate_slots', 'assert_can_manage_facility')
order by proname;"

echo
echo "==> Verifying functions exist…"
if [[ -n "${DB_URL:-}" ]]; then
    if ! command -v psql >/dev/null 2>&1; then
        echo "warn: DB_URL set but psql not installed; skipping verification query." >&2
    else
        psql "$DB_URL" -c "$VERIFY_SQL"
        echo "Expected 3 rows; update_slot_price should show: p_slot_id uuid, p_new_price numeric"
    fi
else
    echo "DB_URL not set — run this in the Supabase SQL editor to confirm:"
    echo
    echo "$VERIFY_SQL"
fi

echo
echo "Done. If update_slot_price shows up, re-run the guard test snippets."
