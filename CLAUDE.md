# Game Finded (brand name: **kickr**)

A premium iOS SwiftUI app for discovering, hosting, and joining indoor **pickup soccer** games.
Players browse a live feed of nearby games, RSVP (free or paid via Apple Pay), track their stats,
and rate hosts. Approved hosts claim open facility time slots and run games. Facility operators
manage fields/availability; owners run an admin panel. Backend is Supabase (Postgres + Auth +
Realtime + Storage + Edge Functions); payments run through Stripe.

The product bar is: **best-in-class haptics, animation, and feel** — beat GoodRec. Every interaction
should have appropriate haptic + motion feedback.

**Design principle:** the app matches players on **reliability and logistics, never skill level** —
ranking, badges, and host trust signals deliberately avoid surfacing player skill.

**Product authority:** render the owner-provided legal and policy documents directly in the app.
Do not invent counsel approval workflows, publication gates, or legal-review blockers unless the
owner explicitly requests that exact behavior.

---

## Tech Stack

- **SwiftUI**, iOS 17+ — `@Observable`, `@MainActor`, async/await, `NavigationStack`, MapKit
- **Supabase** — Postgres, Auth (email/password + Sign in with Apple), Realtime, Storage, Edge Functions (Deno/TypeScript)
- **Stripe** — `PaymentSheet` with Apple Pay
- **CoreHaptics** + `UINotificationFeedbackGenerator` — custom haptic patterns
- **MapKit** (near-me discovery), **HealthKit** (soccer metrics), **EventKit** (calendar), **UserNotifications** (reminders)
- **Swift Testing** (NOT XCTest) for unit tests; **XCUIAutomation** for UI tests

Package deps: Supabase, Stripe, swift-concurrency-extras, swift-clocks, swift-crypto, xctest-dynamic-overlay.

---

## Architecture

**MVVM + protocol-driven dependency injection.** This is mandatory on all new/changed code.

- Every service exposes a `*Servicing` (or similarly named) **protocol**; concrete `*Service` is a struct/class conforming to it.
- **ViewModels** depend on protocols, injected via `init` params that default to production implementations.
- Tests inject **recording mocks** (see `Mocks.swift`) — no live network.
- **`SupabaseManager.shared.client`** is the single app-wide Supabase client.
- Models are `Codable`/`Identifiable`; related data fetched via PostgREST embedded selects (`select("*, slot:slots(*, facility:facilities(*))")`).
- Critical multi-step operations (host, cancel, payment fulfillment, admin actions) are **server-side RPCs / Edge Functions** for atomicity + RLS enforcement.
- **Pure logic types** (ranking, badges, guidance, deep links, rebooking, streaks) are stateless, side-effect-free, and fully unit-tested.

### Directory layout
```
Game Finded/Game Finded/
  Config/        SupabaseConfig.swift, StripeConfig.swift
  Models/        Facility (+FacilityStatus), Field, Slot, Match, Profile, GameStat, FieldBlackout,
                 HostApplication, MatchGuidance, FacilityDashboard, FacilityDraft (+FieldDraft/RuleDraft),
                 MatchRanker, HostReputation, PlayerStreaks, RebookSuggestion, PaymentRecord,
                 ReconciliationFinding, DeepLink
  Services/      *Service.swift + *Servicing.swift protocols, SupabaseManager, SessionProvider, HealthManager, AdminService
  ViewModels/    Auth, Games, Profile, Stats, FacilityHome, FacilityHub, FacilityOnboarding,
                 PlayerOnboarding, PaymentHistory, Reconciliation
  Views/         feature screens + shared components
  Theme.swift    design system   Haptics.swift  BrandMark.swift  ConfettiView.swift
Game Finded/Game FindedTests/   Swift Testing specs + Mocks.swift + Fixtures
supabase/        migrations + Edge Functions (functions/)
seed_facilities.sql, seed_games.sql   local seed data
```

---

## App Entry & Navigation

- **`Game_FindedApp.swift`** — `@main`; creates `AuthViewModel` once, configures Stripe SDK, pins light color scheme, handles incoming deep links.
- **`ContentView.swift`** — routes on `AuthViewModel.sessionState`: `.loading` → spinner, `.signedOut` → `AuthView`, `.signedIn` → `MainTabView`.
- **`MainTabView.swift`** — 5 tabs: **Games** (feed), **Nearby** (`DiscoveryView` map), **My Games**, **Stats**, **Profile**. A single shared `GamesViewModel` spans Games/Nearby/My Games and stays live via Realtime. First-time sign-in launches the `OnboardingFlowView` first-run experience.

---

## Models

| Model | Represents |
|-------|-----------|
| **Facility** | Partner venue: name, address, city, lat/lng, contact, photos, `status` (**FacilityStatus** enum `draft`/`active`/`archived`; only `active` surfaces in discovery). Optional nav aids: `entrancePhotoURL`, `gateCode`, parking lat/lng + note (nullable, hidden until populated). |
| **Field** / **AvailabilityRule** | A playable field (size `5v5`–`8v8`, surface, default price, `isActive` on/off switch) + recurring weekly slot-generation rules. |
| **FacilityDashboard** | Operator metrics row from the `facility_dashboard` RPC: `upcomingOpenSlots`, `claimedMatchesUpcoming`, `confirmedPlayers7d`, `fillRate7d`. |
| **FacilityDraft** / **FieldDraft** / **RuleDraft** | `Encodable` value types mirroring the `create_facility_full` jsonb payload (facility basics + nav aids + nested fields + rules). Built up by the onboarding wizard. |
| **Slot** | Bookable field time window: start/end, `fieldSize`, `basePrice` (total field fee), `status` open/claimed/cancelled. Embeds `facility`. |
| **Match** | The core game entity — a host claims a slot and sets `skillLevel`, `genderMix`, `playerCap`, `minPlayers`, `description`, `status`. Embeds `slot` + `reservations` ([`RosterEntry`]). Player price is the immutable server snapshot (`pricePerPlayerCents`, snapshot ID/version); the app never derives retail from slot wholesale. Rich computed roster math includes `joinedCount`, `waitlistCount`, `spotsLeft`, `isFull`, `meetsMinimum`, `isPaid`, and reservation helpers. |
| **RosterEntry** | One RSVP: `playerId`, `status` confirmed/waitlist, `createdAt`, `position` any/goalkeeper/outfield, `note`. |
| **Profile** / **PlayerProfile** | Current user (name, position, `avatarPreset`, legacy `avatarURL`, skill, `isHost`, `hostRating`, `isAdmin`, `bio`, `gamesPlayed`) vs. lightweight roster view of others. |
| **PresetAvatar** | The curated avatar catalog — 10 emblems, one hue each, each an SVG imageset under `Assets.xcassets/Avatars/`. Pure and side-effect-free: `all`, `resolve(slug)`, `assetName`. **The slug set is a published contract** shared by three places — `PresetAvatar.all`, the `profiles.avatar_preset` CHECK constraint, and the kickr-web renderer. Changing it means changing all three; `PresetAvatarTests` pins the set so a change shows up as a visible test diff. |
| **GameStat** | Per-game log: goals, assists, result W/D/L, selfRating 1–10, cleanSheet. |
| **FieldBlackout** | Field closure window (blocks slot generation). |
| **HostApplication** | Player request to become a host: message + status pending/approved/rejected. |
| **MatchGuidance** | Pure, stateless detail-page logic: `WhatToBring` checklist, `RefundPolicy` tiers (full >24h, none within 24h), `Tenure` social-proof badges. Fully unit-tested. |
| **MatchRanker** | Pure relevance scoring for the games feed — weights proximity, facility favoriting, "all levels" openness, fill urgency, timing sweet spot (1–3 days), preferred weekdays/times, and goalkeeper need. **Never scores on player skill.** |
| **HostReputation** | Pure host trust badges (games hosted, star rating, or "New host" fallback), ordered experience→rating; provides badge arrays + one-line summaries for pre-payment confidence. |
| **PlayerStreaks** | Pure attendance-reward badges/streaks: weekly consecutive-weeks streak (one-week grace), games-played milestones (1/5/10/25), position/facility versatility, hat-trick/clean-sheet extras. Private to the player; powers the Stats hub. |
| **RebookSuggestion** | Pure "same time next week?" matcher — given a finished match, finds the soonest future joinable game with identical facility, weekday, clock time, and field size; nil hides the CTA. |
| **PaymentRecord** | Ledger row (id, amount, currency, status, refund) + embedded game ref (facility name + kickoff only); computes paid/refunded/failed `outcome` + display labels for `PaymentHistoryView`. |
| **ReconciliationFinding** | Admin-safe Stripe ↔ Supabase exception projection. Customer, ledger, and PaymentIntent identifiers remain server-side; the app selects only operational display fields. |
| **DeepLink** | Parses universal links (`https://getkickr.com/match/{id}`) and custom scheme (`kickr://match/{id}`) into a `.match(UUID)` case; also generates canonical shareable match URLs. Side-effect-free. |

---

## Services

All behind protocols for DI.

- **MatchService** (`MatchServicing`) — `fetchOpenMatches`, `hostMatch` (RPC `host_match`), `join`/`leave`, `cancelMatch` (RPC `cancel_match`), `updateMatch`. Roster/waitlist logic is server-side.
- **SlotService** (`SlotServicing`) — read open upcoming slots.
- **ProfileService** (`ProfileServicing`) — profile read/write (name, position, `avatarPreset`), batch `fetchPlayers`, `rateHost`, host applications. **There is no avatar upload.** Players pick from `PresetAvatar`; the Storage write policy on the `avatars` bucket is revoked server-side, so no player image can land at all.
- **StatsService** (`StatsServicing`) — fetch/upsert per-game stat lines; `fetchLoggedMatchIds`.
- **FacilityService** (`FacilityServicing`) — operator CRUD for fields/rules/blackouts/slots; `generateSlots` (RPC `generate_slots`, 14-day lookahead). Facility-hub additions: `createFacilityFull` (RPC), `publishFacility` (RPC), `updateFacility`, `uploadFacilityPhoto`/`uploadEntrancePhoto` (Storage `facility-photos` bucket, cache-busted URL), `updateField`, `setFieldActive`, `updateSlotPrice` (RPC), `regenerateSlots` (RPC), `fetchDashboard` (RPC).
- **PaymentService** (`PaymentServicing`) — `payAndJoin`: sends the last-displayed snapshot ID/version/cents → `create-join-payment` verifies the immutable server quote → Stripe `PaymentSheet` (Apple Pay) → `confirm-join`. Stale quotes require refresh; `PaymentError.cancelled` is benign. Also fetches the payment ledger for history.
- **LocationService** (`LocationProviding`) — one-shot when-in-use location for distance sort; nil on missing key/denied.
- **NotificationService** (`NotificationScheduling`) — local reminders plus APNs registration; returning authorized users refresh their token without another prompt.
- **PushDeviceService** (`PushDeviceServicing`) — sends the current opaque APNs token to authenticated Supabase RPCs and disables it before sign-out. Tokens are memory-only on device.
- **ReconciliationService** (`ReconciliationServicing`) — admin-only exception reads plus the narrow `resolve_reconciliation_finding` RPC.
- **CalendarService** (`CalendarWriting`) — add game to Apple Calendar (write-only on iOS 17+).
- **HealthManager** (`@Observable`) — weekly soccer workouts, calories, distance, resting HR, steps.
- **AdminService** — RLS-protected RPCs: `admin_set_host`, `admin_create_facility`, `admin_add_manager`, `admin_review_host_application`.
- **SupabaseManager** / **SessionProvider** (`SessionProviding`) — client singleton + current user ID.

---

## ViewModels

- **AuthViewModel** — session state machine, email/password + Sign in with Apple, deep-link routing.
- **GamesViewModel** — shared across Games/Nearby/My Games; loads/filters/Realtime-syncs matches; join/leave/cancel; game reminders, calendar add, Apple Pay paths; distance sort + radius filter.
- **ProfileViewModel** — profile read/write, host application.
- **StatsViewModel** — week + all-time aggregates, streaks/badges, recent games.
- **FacilityHomeViewModel** — facilities you manage + role-gated "Add facility".
- **FacilityHubViewModel** — single-facility home (dashboard, fields, playtimes, pricing, blackouts, managers); regenerate-after-mutation contract; slot-price error surfacing.
- **FacilityOnboardingViewModel** — 5-step create-facility wizard: step gating + submit payload/failure.
- **PlayerOnboardingViewModel** — first-run setup (welcome→name/avatar→position→permissions→done): step-gated validation, `avatarPreset` selection (no I/O), best-effort location/notification priming (skippable), persists profile + prefs + onboarding flag; haptics on validation error/success.
- **PaymentHistoryViewModel** — loads the signed-in player's payment ledger (loading/loaded/error).
- **ReconciliationViewModel** — open/all exception filters, revenue-assurance counts, and resolve/reopen mutations.

---

## Views

- **Auth / onboarding:** `AuthView` (email/password toggle + Sign in with Apple), `OnboardingFlowView` (premium first-run: BrandLockup welcome, name + `AvatarPickerGrid`, position chip grid, permission primers, confetti finish; animated progress header, spring transitions, haptics; prefills name from Apple Sign-in; no skill question anywhere).
- **Discovery:** `GamesView` (day-grouped feed, skill/gender/spots/distance filters, host `+`), `DiscoveryView` (MapKit soccer-ball pins color-coded green/orange/red by availability; nearby games collapse into count-badge clusters that zoom-to-fit on tap; tapping a pin raises a floating `MatchCard` preview with quick-join over a still-interactive map, tapping through to `MatchDetailView`; shared `GameFilterBar` chips + `.searchable` narrow what's plotted — all on the shared `GamesViewModel`), `MatchCard` (shared card), `MatchDetailView` (hero, min-to-run confidence bar, host bio, roster, where/when/what-to-bring, directions, sticky join/leave, post-game stat + rate sheets).
- **Hosting:** `HostSlotPickerSheet`, `HostGameSheet`, `EditGameSheet`.
- **Joining:** `JoinGameSheet` (position, note, confirm; Apple Pay fee split for paid games).
- **Host application:** `ApplyHostSheet`.
- **Profile:** profile card in `MainTabView`, `ProfileEditView` (name/position/avatar via `AvatarPickerGrid`), `PaymentHistoryView` (ledger card list: facility, date, amount, status tinted by outcome; loading/error/empty states; reached from Profile → Payment History).
- **Facility mgmt (operators):** `FacilityHomeView` (facilities you manage + role-gated "Add facility") → **`FacilityHubView`** (the single home for one facility: overview dashboard, fields, playtimes, pricing w/ inline slot price override, blackouts, details/photos, admin-only managers) driven by **`FacilityHubViewModel`**; **`FacilityOnboardingWizard`** (5-step create flow: basics→location→fields→playtimes→review, publish → celebration + confetti) driven by **`FacilityOnboardingViewModel`**. Shared input sheets `AddFieldSheet`/`RuleSheet`/`AddBlackoutSheet`/`AddSlotSheet` live in `FacilityManagerSheets.swift`. `RuleSummaryFormatter` (pure) turns rules into "Mon–Fri 6–10pm" lines. (Replaced the old `FacilityManageView`/`FieldManageView`.)
- **Admin (owners):** `AdminView` (review host apps, grant host, create facility, assign manager).
- **Admin operations:** `ReconciliationView` (Stripe ↔ Supabase exception queue with open, critical, and auto-recovered summaries).
- **Stats:** `StatsView` (week + all-time aggregates, streaks/badges, recent games), `StatsLogSheet`.
- **Post-game:** `RateHostSheet` (1–5 stars).

---

## Design System & UX

- **`Theme.swift`** — single source of truth. `Brand` palette: Pitch Green `#1CA861` primary, green→teal accent gradient, warm beige background, white cards. `.card()` = 22pt-radius squircle + `.softCardShadow()` (contact + ambient). Components: `TagChip`, `FilterChip`, `PressableCardStyle` (0.97 press), `PulsingGlow` (CTA), `PulsingDot` (live sync), `SkeletonCard`, `InitialsAvatar`, `AvatarStack` (+N overflow). `InitialsAvatar` resolves **preset → legacy uploaded URL → initials**; `AvatarPickerGrid` (in `Views/`) is the chooser.
- **`Haptics.swift`** — standard `success()`/`warning()`/`tap()` + custom CoreHaptics `HapticEngine.playJoin()` ("you're in") and `playCelebration()` ("game is on!"), with graceful fallback on non-haptic devices.
- **`BrandMark.swift`** — Canvas-drawn `kickr` logo (`KickrMark`, `BrandMark`, `BrandLockup`), pixel-consistent with shipped assets.
- **`ConfettiView.swift`** — 45-piece burst on reaching min players; self-dismissing, non-interactive.

Realtime: `GamesViewModel` subscribes to `reservations` changes → reloads → all tabs stay in sync.

---

## Backend (Supabase)

- **Config:** `SupabaseConfig` (project URL `xrduhifwueagtlwibhme`, anon key — safe to ship, protected by RLS). `StripeConfig` (publishable key, merchant `merchant.Soccer.Game-Finded`, display name "kickr", US).
- **Tables:** `profiles` (+ `avatar_preset`, CHECK-constrained to the 10 `PresetAvatar` slugs), `facilities` (+ `status` `facility_status` enum), `fields` (+ `is_active`), `availability_rules`, `slots`, `matches`, `reservations`, `profiles`, `game_stats`, `field_blackouts`, `host_applications`, `payments` (ledger), `reconciliation_log` (admin-only payment exceptions), `facility_managers` (`user_id`,`facility_id` — who manages what).
- **Key RPCs:** `host_match`, `cancel_match`, `generate_slots`, the `admin_*` functions, and the facility-hub set: `create_facility_full(payload jsonb)`, `publish_facility(id)`, `update_slot_price(p_slot_id,p_new_price)`, `regenerate_slots(p_field_id)`, `facility_dashboard(p_facility_id)` — all `SECURITY DEFINER` + `search_path=public`, guarded by `assert_can_manage_facility` (manager-or-admin). `can_manage_facility`/`can_manage_field`/`is_admin` are non-raising boolean helpers used in RLS policies.
- **Migrations** (`supabase/migrations/`): `..._payments.sql` (payments ledger + RLS; reservations insert restricted to free games; `match_is_free()`), `..._detail_context.sql` (facility nav columns, profile `bio`/`gamesPlayed`, `recompute_games_played()` via pg_cron + trigger), `..._facility_field_lifecycle.sql` (`facilities.status` enum + `fields.is_active`, backfill active), `..._slot_management_functions.sql` (`update_slot_price` + `regenerate_slots` + `assert_can_manage_facility`), `..._facility_provisioning.sql` (`create_facility_full` + `publish_facility`), `..._facility_dashboard.sql` (`facility_dashboard`), `..._preset_avatars.sql` (`profiles.avatar_preset` + CHECK; **revokes INSERT/UPDATE on the `avatars` Storage bucket** so no player image can be uploaded — SELECT is left intact so pre-existing photos keep rendering; `facility-photos` policies untouched), `..._facility_manager_rls.sql` (manager UPDATE on facilities/fields/slots, INSERT/UPDATE/DELETE on rules/blackouts, admins full; slots editable only while open+unreserved; payments/reservations policies untouched).
- **Edge Functions** (`supabase/functions/`): `create-join-payment` (Stripe PaymentIntent), `confirm-join` (verify + confirm reservation), `stripe-webhook` (payment lifecycle backstop), `reconcile-payments` (nightly Stripe ↔ ledger audit and safe reservation recovery), `dispatch-push` (Vault-authenticated APNs outbox delivery), `_shared/` pricing, refunds, reconciliation, APNs, and clients.

### Payment flow
Client `payAndJoin` → `create-join-payment` (server reads the immutable retail
snapshot and rejects stale client expectations) → `PaymentSheet` (Apple Pay/card)
→ `confirm-join` (verify amount/snapshot and confirm the reserved spot). The
webhook is the backstop if the app dies mid-flow.

---

## Capabilities / Entitlements

- **HealthKit** (`com.apple.developer.healthkit`), **Apple Pay** (`in-app-payments`, merchant `merchant.Soccer.Game-Finded`).
- Info.plist usage keys (set via **Build Settings**, not by editing pbxproj): `NSLocationWhenInUseUsageDescription`, `NSHealthShareUsageDescription`, calendar write-only usage. Notifications via `UNUserNotificationCenter`.
- **Sign in with Apple** needs Supabase configured with Bundle ID `Soccer.Game-Finded` and a paid dev account.
- **Deep links:** universal `getkickr.com/match/{id}` + custom scheme `kickr://match/{id}` (parsed by `DeepLink`, routed via `AuthViewModel`).

---

## Testing

- **Swift Testing** framework. Specs: `GamesViewModelTests` (load/join/leave/cancel, reminders, calendar, Apple Pay paths, distance sort + radius filter), `ProfileViewModelTests`, `FacilityHubViewModelTests` (load fan-out, regenerate-after-mutation contract, slot-price error surfacing), `FacilityOnboardingViewModelTests` (step gating, submit payload/failure), `PlayerOnboardingViewModelTests`, `PaymentHistoryViewModelTests`, `FacilityModelsTests` (FacilityStatus + FacilityDashboard decode), `FacilityHubFormattingTests` (RuleSummaryFormatter + per-head preview), `MatchGuidanceTests` (bring/refund/tenure), `MatchRankerTests`, `HostReputationTests`, `PlayerStreaksTests`, `RebookSuggestionTests`, `DeepLinkTests`, `PresetAvatarTests` (pins the avatar slug contract), `EmailValidationTests`, `AppleSignInTests`, `PlayerPrefsTests`, `BrandPaletteTests` (color tokens pinned to brand guide).
- **`Mocks.swift`** — recording mocks for every service protocol + a `Fixtures` factory (`match()`, `slot()`, `profile()`, …). Mocks record call counts/args for assertions.

---

## Testing Conventions

### TDD Workflow
- Always write failing tests BEFORE implementation
- Use AAA pattern: Arrange-Act-Assert
- One assertion per test when possible
- Test names describe behavior: "should_return_empty_when_no_items"

### Test-First Rules
- When I ask for a feature, write tests first
- Tests should FAIL initially (no implementation exists)
- Only after tests are written, implement minimal code to pass

---

## Working conventions (important)

- **Do NOT edit `project.pbxproj`.** Files live in **synchronized folders** (`Game Finded/Game Finded/…`, `Game Finded/Game FindedTests/…`) — new files are picked up automatically. Set Info.plist keys via **Build Settings**. Test module is `Game_Finded`.
- Use the **xcode-tools MCP** for build/test/docs (`BuildProject`, `RunSomeTests`, `XcodeRefreshCodeIssuesInFile`, `DocumentationSearch`) rather than shell `ls`/`find`.
- **New/changed code must follow MVVM + protocol DI + Swift Testing.** Do an impact analysis first; present work as Plan / Implementation / Tests / QA.
- Prefer Swift **async/await** over Combine.
- Style: PascalCase types, camelCase members, 4-space indent, no force-unwrapping, comments for non-obvious logic.
- Search Apple docs for unfamiliar/new APIs (Liquid Glass, FoundationModels, latest SwiftUI) — don't assume.
