# Security Audit — Game Finded (kickr) iOS

**Date:** 2026-07-20 · **Scope:** iOS app repo + the Supabase controls the app depends on (RLS, RPC
grants, storage). Read-only verification against the live project `xrduhifwueagtlwibhme` — no live
database or dashboard changes were made. Backend remediation is provided as ready-to-apply SQL below.

---

## TL;DR

The app is in **good shape**. The two things a payment + PII app most often gets wrong —
**client-trusted prices** and **missing/broken RLS** — are both done correctly. Secrets hygiene is
already correct. **Nothing sensitive is exposed to anonymous callers.** The remaining findings are
minor backend hardening: two RPCs are callable by *any authenticated user* (not `anon`) without a
role check, plus a few one-line dashboard/DB toggles.

> **Note on the Supabase Advisor.** The security advisor reports ~60
> `*_security_definer_function_executable` warnings. These are **largely false positives here** —
> the lint flags functions as if the default `PUBLIC` EXECUTE grant applied, but the project has
> already `REVOKE`d `PUBLIC` and granted explicit roles. Verified against the real ACLs
> (`pg_proc.proacl` via `aclexplode`), the trigger/internal functions are restricted to
> `service_role`, and the `admin_*` functions are `authenticated`-only **and** internally
> `is_admin()`-guarded. Don't be alarmed by the advisor's count.

| # | Severity | Area | Finding |
|---|----------|------|---------|
| 1 | Low-Mod | RPC grants | `generate_slots()` callable by **any authenticated user** (no role check) |
| 2 | Low-Mod | RPC grants | `create_facility_full()` — any authenticated user can create facilities → **fixed on branch** (operator-gated) |
| 3 | Low | RPC grants | `recompute_hosted_games()` callable by any authenticated user (full-table UPDATE) |
| 4 | Low | DB hardening | `is_peak_hour()` has a mutable `search_path` |
| 5 | Low | Storage | `facility-photos` public bucket allows **listing** (path enumeration) |
| 6 | Low | Auth | Leaked-password protection (HaveIBeenPwned) is **disabled** |
| 7 | Low | Privacy | `profiles` is fully readable by any authenticated user — confirm no PII columns |
| — | ✅ Pass | Payments | Cannot join a **paid** game without paying; ledger not client-writable |
| — | ✅ Pass | RLS | Enabled on **all 16** public tables |
| — | ✅ Pass | RPC surface | Trigger/internal fns restricted to `service_role`; `admin_*` are auth-only + guarded |
| — | ✅ Pass | Secrets | Only public client keys; gitignored; never in git history |
| — | ✅ Pass | Client | No client-trusted amounts, no secret logging, Keychain sessions, safe deep links |

Regression tests locking in the ✅ invariants: [`supabase/tests/rls_security.test.sql`](supabase/tests/rls_security.test.sql).

---

## What's already correct (verified against live ACLs/policies, not assumed)

- **RLS is ON for all 16 public tables.**
- **Payment integrity — the money path is server-authoritative.**
  - `PaymentService` sends only `matchId` / `position` / `note`; the **server computes the fee**
    (`create-join-payment`) and re-verifies the charge (`confirm-join`). No client-supplied amount.
  - `reservations` INSERT policy: `WITH CHECK (auth.uid() = player_id AND match_is_free(match_id))`
    — a user can only self-RSVP, and **only to free games** (`match_is_free` = `slots.base_price = 0`).
    Paid seats can *only* be created by the payment-verifying edge function. **You cannot join a paid
    game without paying**, and you cannot RSVP on someone else's behalf.
  - `payments` is read-own-only with **no client INSERT/UPDATE policy** → the ledger is not
    client-writable (only `service_role` via edge functions).
  - Stripe **secret** key is not in the app; only the publishable `pk_test` ships (correct).
- **RPC EXECUTE surface is properly locked (confirmed via `aclexplode`).**
  - Trigger/internal functions (`promote_from_waitlist`, `assign_reservation_status`,
    `sync_host_rating`, `sync_match_fullness`, `handle_new_user`, `rls_auto_enable`) are granted
    **only to `postgres`/`service_role`** — not reachable via the client API.
  - `admin_*` (`admin_set_host`, `admin_add_manager`, `admin_create_facility`,
    `admin_review_host_application`) are `authenticated`-only **and** guard the caller with
    `is_admin()` internally, so a normal user's call is rejected.
  - `publish_facility`, `update_slot_price`, `regenerate_slots` are `authenticated` but internally
    call `assert_can_manage_facility`.
  - The only `anon`/PUBLIC-executable functions are by design: `match_is_free`, `is_admin` (RLS
    helpers) and `submit_venue_lead` (the public "list your venue" form).
- **Secrets hygiene.** `Config/SupabaseConfig.swift` and `Config/StripeConfig.swift` are gitignored
  and **never appear in git history**. Both hold only *public* client keys (Supabase
  anon/publishable + Stripe publishable), safe to ship under RLS. **No key rotation needed.**
- **Client code.** Sign in with Apple uses a random nonce + SHA-256 (replay-safe); password reset is
  email-enumeration-safe; deep-link parsing validates host + scheme + UUID; no `print`/`NSLog` of
  secrets; sessions live in Keychain (not `UserDefaults`); no `WKWebView`/`eval`; no ATS
  arbitrary-loads exception.

---

## Findings & remediation (all backend)

> Database/edge changes. Apply wherever your schema is owned (the migration set), as a single
> tracked migration — not by editing the live DB by hand. SQL below.

### 1. `generate_slots(integer)` — callable by any authenticated user, no role check · Low-Moderate
EXECUTE is granted to `authenticated` with **no internal guard**, and the body loops over *all*
active availability rules across *all* facilities. Any signed-in user can `POST
/rest/v1/rpc/generate_slots` and force platform-wide slot generation (idempotent — skips existing
slots — so it's resource/abuse, not corruption or cross-tenant leak). It reads like the global cron
job. **Managers already have the guarded, per-field `regenerate_slots(field_id)`** for in-app use,
so restrict `generate_slots` to `service_role`/cron.

**Caller check:** the iOS app does **not** call `generate_slots` (or `regenerate_slots`) — its
facility service is read-only (`host_match`, `list_managed_facilities`, `facility_dashboard`,
`facility_earnings_summary`, `facility_utilization`). Facility writes live in the **web portal**
(`kickr-web`), which is the likely `generate_slots` caller as an authenticated operator. So confirm
the portal's slot-generation path before revoking from `authenticated` — a blanket revoke could break
it. Cleanest end state: portal triggers generation via a `service_role` edge function (or the guarded
per-field `regenerate_slots`), and `generate_slots` is revoked from `authenticated`.

### 2. `create_facility_full(payload)` — any authenticated user can create facilities · Low-Moderate → **fixed on branch**
The function only checks `auth.uid() IS NOT NULL`; there's no operator/admin gate — **and it inserts
the creator into `facility_managers`**, so any signed-up player could call it and self-promote into a
facility manager. **Decision (product):** facility creation is for **facility accounts only**, not
self-serve. Fixed in
[`supabase/migrations/20260720120000_security_hardening.sql`](supabase/migrations/20260720120000_security_hardening.sql)
by gating the body to `is_portal_admin(v_uid) OR is_admin()` (portal operators / existing managers /
app admins). Operators are provisioned via the portal, then create facilities in-app.
*Migration is committed to the branch, not applied to the live DB — deploy it through your normal
pipeline.*

### 3. `recompute_hosted_games()` — callable by any authenticated user · Low
No guard; runs a full-table UPDATE over `profiles`. A signed-in user can hammer it (minor resource
abuse). It's a maintenance/trigger helper — restrict to `service_role`.

### 4. `is_peak_hour()` mutable `search_path` · Low
Pin it so a hijacked `search_path` can't shadow referenced objects: `ALTER FUNCTION … SET
search_path = ''` (adjust the arg list to the real signature).
Remediation: https://supabase.com/docs/guides/database/database-linter?lint=0011_function_search_path_mutable

### 5. `facility-photos` public bucket allows listing · Low
A broad SELECT policy on `storage.objects` lets clients **enumerate every file** in the bucket
(paths can leak facility IDs / counts). Public buckets don't need a list policy for object URLs to
resolve — drop it.
Remediation: https://supabase.com/docs/guides/database/database-linter?lint=0025_public_bucket_allows_listing

### 6. Leaked-password protection disabled · Low
Enable HaveIBeenPwned checks: **Dashboard → Authentication → Passwords → "Leaked password
protection."** Also consider raising the min length (the client currently accepts 6).
Remediation: https://supabase.com/docs/guides/auth/password-security

### 7. `profiles` fully readable by any authenticated user · Low / privacy
SELECT policy is `true` for `authenticated` (needed for rosters/host cards) — any signed-in user can
read every column of every profile. Today `profiles` holds no direct PII (name, avatar, skill,
counts); host-application PII (phone/city/postal) correctly lives in `host_applications`. Keep it
that way — if email/phone/precise location ever lands on `profiles`, move it or expose a narrowed
public view.

---

## Ready-to-apply remediation SQL

Findings **2, 3, 4** are implemented in
[`supabase/migrations/20260720120000_security_hardening.sql`](supabase/migrations/20260720120000_security_hardening.sql)
(committed to the branch, **not applied to the live DB** — deploy via your normal pipeline): it
operator-gates `create_facility_full`, revokes `recompute_hosted_games` from `authenticated`, and
pins `is_peak_hour`'s `search_path`.

**Finding 1** is left out — the iOS app doesn't call `generate_slots`, but the **web portal** likely
does as an authenticated operator, so confirm that path first (see finding #1). Then:

```sql
-- generate_slots is the global (all-facility) generator → service_role / cron only.
-- Verify the portal doesn't call it as `authenticated` first, then:
revoke execute on function public.generate_slots(integer) from authenticated;
```

Storage (#5) and leaked-password (#6) are Dashboard/Storage-policy changes, per the links above.

> The trigger/internal function EXECUTE grants are **already** restricted to `service_role` — no
> revoke needed there (the advisor's warnings notwithstanding).

---

## Regression tests

[`supabase/tests/rls_security.test.sql`](supabase/tests/rls_security.test.sql) is a pgTAP suite that
makes the access-control invariants a **tested contract** (runs in a rolled-back transaction — no
real accounts, no secrets, no persisted data):

```sh
supabase start        # local Postgres with all migrations applied (needs Docker)
supabase test db      # runs supabase/tests/*.test.sql
```

It asserts: a player can only self-RSVP and only to free games; players can't read others' payments
or edit others' profiles; non-admins can't call `admin_set_host`; **non-operators can't create
facilities**; and the trigger functions stay non-client-callable. One check is intentional
**red → green** — the facility-creation gate fails on today's DB and passes once
`20260720120000_security_hardening.sql` is deployed. *(Written and
schema-validated against the live DB read-only; run it once locally to confirm green — I could not
run the local Supabase stack from here.)*

---

*App-side code and secrets are in good shape; the items above are backend hardening, none exposed to
anonymous callers. No application code was changed by this audit.*
