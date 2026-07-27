# kickr (Game Finded)

A premium iOS SwiftUI app for discovering, hosting, and joining indoor **pickup soccer** games.
Players browse a live feed of nearby games, RSVP (free or paid via Apple Pay), track stats, and rate hosts.
Approved hosts claim open facility time slots and run games; facility operators manage fields/availability;
owners run an admin panel.

**Product bar:** best-in-class haptics, animation, and feel — beat GoodRec. Every interaction gets haptic + motion feedback.
**Design principle:** the app matches players on *reliability and logistics, never skill level*.

---

## Stack

- **SwiftUI**, iOS 17+ — `@Observable`, `@MainActor`, async/await, `NavigationStack`, MapKit
- **Supabase** — Postgres, Auth (email/password + Sign in with Apple), Realtime, Storage, Edge Functions (Deno/TS)
- **Stripe** — `PaymentSheet` with Apple Pay
- **CoreHaptics** + `UINotificationFeedbackGenerator` — custom haptic patterns
- **MapKit** (discovery), **HealthKit** (soccer metrics), **EventKit** (calendar), **UserNotifications** (reminders), **PhotosUI** (avatars)
- **Swift Testing** (NOT XCTest) for unit tests; **XCUIAutomation** for UI tests
- Deps: Supabase, Stripe, swift-concurrency-extras, swift-clocks, swift-crypto, xctest-dynamic-overlay

## Architecture — MVVM + protocol-driven DI (mandatory on all new/changed code)

- Each service exposes a `*Servicing` **protocol**; the concrete `*Service` conforms to it.
- **ViewModels** depend on protocols, injected via `init` params defaulting to production implementations.
- **Tests** inject recording mocks (`Mocks.swift`) — no live network.
- `SupabaseManager.shared.client` is the single app-wide client.
- Models are `Codable`/`Identifiable`; related data via PostgREST embedded selects.
- Critical multi-step ops (host, cancel, payment, admin) run as **server-side RPCs / Edge Functions** for atomicity + RLS.
- **Pure logic types** (ranking, badges, guidance, deep links, rebooking) are stateless and fully unit-tested.

---

## App entry & navigation

| File | Role |
|------|------|
| `Game_FindedApp.swift` | `@main`; creates `AuthViewModel` once, configures Stripe, pins light color scheme, handles deep links |
| `ContentView.swift` | Root router on `AuthViewModel` session state: loading → spinner, signed-out → `AuthView`, signed-in → `MainTabView` |
| `MainTabView.swift` | 5 tabs: **Games** (feed), **Nearby** (`DiscoveryView` map), **My Games**, **Stats**, **Profile**. One shared `GamesViewModel` spans the game tabs, kept live via Realtime. First sign-in triggers the onboarding flow |

---

## Models

| Model | Represents |
|-------|-----------|
| **Facility** (`FacilityStatus` draft/active/archived) | Partner venue: name, address, city, lat/lng, contact, photos; nav aids (entrance photo, gate code, parking). Only `active` surfaces in discovery |
| **Field** / **AvailabilityRule** | Playable field (size 5v5–8v8, surface, default price, `isActive`) + recurring weekly slot-generation rules |
| **Slot** | Bookable field window: start/end, `fieldSize`, `basePrice`, `status` open/claimed/cancelled; embeds `facility` |
| **Match** | Core game entity: host claims a slot, sets skill/gender/cap/min/description/status; embeds slot + reservations. Rich roster math (`joinedCount`, `spotsLeft`, `isFull`, `meetsMinimum`, `perHeadFee`, `isJoined/Hosted/Waitlisted`, `waitlistPosition`) |
| **RosterEntry** | One RSVP: playerId, status confirmed/waitlist, position, note, createdAt |
| **Profile** / **PlayerProfile** | Current user (name, position, avatar, `isHost`, `hostRating`, `isAdmin`, bio, gamesPlayed) vs. lightweight roster view |
| **GameStat** | Per-game log: goals, assists, W/D/L, selfRating 1–10, cleanSheet |
| **FieldBlackout** | Field closure window (blocks slot generation) |
| **HostApplication** | Player request to become a host: message + pending/approved/rejected |
| **FacilityDashboard** | Operator metrics from `facility_dashboard` RPC: open slots, claimed matches, confirmed players 7d, fill rate 7d |
| **FacilityDraft** / **FieldDraft** / **RuleDraft** | `Encodable` payload types mirroring `create_facility_full` jsonb; built by the onboarding wizard |
| **MatchGuidance** | Pure detail-page logic: what-to-bring checklist, refund tiers (full >24h, none within 24h), tenure badges |
| **MatchRanker** | Pure feed relevance scoring: proximity, favorited facility, "all levels" openness, fill urgency, timing sweet spot, preferred weekdays/times, goalkeeper need. **Never scores on skill** |
| **HostReputation** | Pure trust badges for hosts (games hosted, star rating, or "New host" fallback), ordered experience→rating; powers pre-payment confidence |
| **PlayerStreaks** | Pure attendance-reward badges: weekly consecutive-week streak (1-week grace), games-played milestones, position/facility versatility, hat-trick/clean-sheet extras. Private to the player |
| **RebookSuggestion** | Pure "same time next week?" matcher — finds soonest future joinable game with identical facility/weekday/time/size; nil hides the CTA |
| **PaymentRecord** | Ledger row (amount, currency, status, refund) + embedded game ref; computes paid/refunded/failed `outcome` + display labels |
| **ReconciliationFinding** | Admin-safe Stripe ↔ Supabase exception projection; customer and payment identifiers remain server-side |
| **DeepLink** | Parses `https://getkickr.com/match/{id}` and `kickr://match/{id}` into `.match(UUID)`; also generates canonical shareable URLs |

---

## Services (all behind protocols for DI)

- **MatchService** (`MatchServicing`) — `fetchOpenMatches`, `hostMatch` (RPC), `join`/`leave`, `cancelMatch` (RPC), `updateMatch`. Roster/waitlist server-side
- **SlotService** (`SlotServicing`) — read open upcoming slots
- **ProfileService** (`ProfileServicing`) — profile read/write, avatar upload (cache-busted), `fetchPlayers`, `rateHost`, host applications
- **StatsService** (`StatsServicing`) — fetch/upsert per-game stat lines; `fetchLoggedMatchIds`
- **FacilityService** (`FacilityServicing`) — operator CRUD for fields/rules/blackouts/slots; `generateSlots`; `createFacilityFull`, `publishFacility`, `updateFacility`, photo uploads, `updateSlotPrice`, `regenerateSlots`, `fetchDashboard` (all RPCs)
- **PaymentService** (`PaymentServicing`) — `payAndJoin`: Edge fn `create-join-payment` → Stripe `PaymentSheet` → Edge fn `confirm-join`. `PaymentError.cancelled` is benign. Also fetches the payment ledger
- **LocationService** (`LocationProviding`) — one-shot when-in-use location for distance sort; nil on missing key/denied
- **NotificationService** (`NotificationScheduling`) — local reminders plus APNs registration; device tokens are synced only to the authenticated Supabase account
- **PushDeviceService** (`PushDeviceServicing`) — registers/unregisters the current APNs token through guarded Supabase RPCs; no token or customer record is bundled or persisted locally
- **ReconciliationService** (`ReconciliationServicing`) — RLS-protected admin exception queue plus narrow resolve/reopen RPC
- **CalendarService** (`CalendarWriting`) — add game to Apple Calendar (write-only, iOS 17+)
- **HealthManager** (`@Observable`) — weekly soccer workouts, calories, distance, resting HR, steps
- **AdminService** — RLS-protected RPCs: `admin_set_host`, `admin_create_facility`, `admin_add_manager`, `admin_review_host_application`
- **SupabaseManager** / **SessionProvider** (`SessionProviding`) — client singleton + current user ID

---

## ViewModels

- **AuthViewModel** — session state, email/password + Apple sign-in, deep-link routing
- **GamesViewModel** — shared across Games/Nearby/My Games; loads + filters + Realtime-syncs matches; join/leave/cancel; reminders, calendar, Apple Pay paths; distance sort + radius filter
- **ProfileViewModel** — profile read/write, avatar, host application
- **StatsViewModel** — week + all-time aggregates, streaks/badges, recent games
- **FacilityHomeViewModel** — facilities you manage + role-gated "Add facility"
- **FacilityHubViewModel** — single-facility home (dashboard, fields, playtimes, pricing, blackouts, managers); regenerate-after-mutation contract
- **FacilityOnboardingViewModel** — 5-step create-facility wizard: step gating + submit payload
- **PlayerOnboardingViewModel** — first-run: welcome→name/avatar→position→permissions→done; step-gated validation, avatar upload, best-effort location/notification priming, persists profile + prefs + onboarding flag; haptics on error/success
- **PaymentHistoryViewModel** — loads signed-in player's payment ledger (loading/loaded/error)
- **ReconciliationViewModel** — loads, filters, resolves, and reopens revenue-assurance exceptions

---

## Views

- **Auth / onboarding:** `AuthView` (email/password + Sign in with Apple), `OnboardingFlowView` (premium first-run: BrandLockup welcome, name + photo, position grid, permission primers, confetti finish; no skill question)
- **Discovery:** `GamesView` (day-grouped feed, skill/gender/spots/distance filters, host `+`), `DiscoveryView` (MapKit soccer-ball pins color-coded by availability → `MatchDetailView`), `MatchCard` (shared), `MatchDetailView` (hero, min-to-run confidence bar, host bio, roster, where/when/what-to-bring, directions, sticky join/leave, post-game stat + rate sheets)
- **Hosting:** `HostSlotPickerSheet`, `HostGameSheet`, `EditGameSheet`
- **Joining:** `JoinGameSheet` (position, note, one server-authoritative all-in total; Apple Pay for paid games)
- **Host application:** `ApplyHostSheet`
- **Profile:** profile card in `MainTabView`, `ProfileEditView`, `PaymentHistoryView` (ledger cards tinted by outcome)
- **Facility mgmt (operators):** `FacilityHomeView` → `FacilityHubView` (overview/fields/playtimes/pricing/blackouts/details/managers) + `FacilityOnboardingWizard` (create→publish→confetti). Input sheets in `FacilityManagerSheets.swift`; `RuleSummaryFormatter` (pure) renders rules as "Mon–Fri 6–10pm"
- **Admin (owners):** `AdminView` (review host apps, grant host, create facility, assign manager)
- **Admin operations:** `ReconciliationView` (open, critical, and auto-recovered payment exception queue)
- **Stats:** `StatsView` (week + all-time, streaks/badges, recent games), `StatsLogSheet`
- **Post-game:** `RateHostSheet` (1–5 stars)

## Design system & UX

- **`Theme.swift`** — source of truth. `Brand` palette: Pitch Green `#1CA861`, green→teal accent, warm beige bg, white cards. `.card()` = 22pt squircle + `.softCardShadow()`. Components: `TagChip`, `FilterChip`, `PressableCardStyle`, `PulsingGlow`, `PulsingDot`, `SkeletonCard`, `InitialsAvatar`, `AvatarStack`
- **`Haptics.swift`** — `success()`/`warning()`/`tap()` + custom CoreHaptics `playJoin()` and `playCelebration()`, graceful fallback
- **`BrandMark.swift`** — Canvas-drawn `kickr` logo (`KickrMark`, `BrandMark`, `BrandLockup`)
- **`ConfettiView.swift`** — 45-piece burst on reaching min players; self-dismissing
- **Realtime:** `GamesViewModel` subscribes to `reservations` changes → reloads → all tabs stay in sync

---

## Backend (Supabase)

- **Config:** `SupabaseConfig` (project `xrduhifwueagtlwibhme`, anon key ships safely under RLS). `StripeConfig` (publishable key, merchant `merchant.Soccer.Game-Finded`, "kickr", US)
- **Tables:** `facilities` (`status` enum), `fields` (`is_active`), `availability_rules`, `slots`, `matches`, `reservations`, `profiles`, `game_stats`, `field_blackouts`, `host_applications`, `payments`, `reconciliation_log`, `facility_managers`
- **Key RPCs:** `host_match`, `cancel_match`, `generate_slots`, `admin_*`, `create_facility_full`, `publish_facility`, `update_slot_price`, `regenerate_slots`, `facility_dashboard` — all `SECURITY DEFINER` + `search_path=public`, guarded by `assert_can_manage_facility`. Boolean RLS helpers: `can_manage_facility`/`can_manage_field`/`is_admin`
- **Edge Functions:** `create-join-payment` (Stripe PaymentIntent), `confirm-join` (verify + confirm reservation), `stripe-webhook` (payment backstop), `reconcile-payments` (nightly Stripe ↔ ledger audit and safe recovery), `dispatch-push` (Vault-authenticated APNs outbox delivery), `_shared/` pricing, refunds, reconciliation, APNs, and clients
- **Payment flow:** client `payAndJoin` sends the displayed snapshot/version/cents → `create-join-payment` reads the immutable server retail price and rejects stale quotes → `PaymentSheet` → `confirm-join` verifies the same quote. The webhook is the backstop if the app dies mid-flow

## Capabilities / Entitlements

- **HealthKit**, **Apple Pay** (`in-app-payments`, merchant `merchant.Soccer.Game-Finded`)
- Info.plist usage keys set via **Build Settings** (not pbxproj): `NSLocationWhenInUseUsageDescription`, `NSHealthShareUsageDescription`, calendar write-only
- **Sign in with Apple** needs Supabase configured with Bundle ID `Soccer.Game-Finded` + paid dev account
- Deep links: `getkickr.com/match/{id}` (universal) and `kickr://match/{id}`

---

## Testing

- **Swift Testing** (not XCTest). Specs cover GamesViewModel, ProfileViewModel, FacilityHub/Onboarding VMs, Facility models & formatting, MatchGuidance, MatchRanker, HostReputation, PlayerStreaks, RebookSuggestion, DeepLink, EmailValidation, AppleSignIn, PlayerOnboarding VM, PaymentHistory VM, PlayerPrefs, BrandPalette
- **`Mocks.swift`** — recording mocks for every service protocol + a `Fixtures` factory (`match()`, `slot()`, `profile()`, …) recording call counts/args

## Working conventions (important)

- **Do NOT edit `project.pbxproj`.** Files live in synchronized folders — new files are picked up automatically. Set Info.plist keys via **Build Settings**. Test module is `Game_Finded`
- Use the **xcode-tools MCP** (`BuildProject`, `RunSomeTests`, `XcodeRefreshCodeIssuesInFile`, `DocumentationSearch`) over shell `ls`/`find`
- New/changed code must follow **MVVM + protocol DI + Swift Testing**. Do impact analysis first; present work as **Plan / Implementation / Tests / QA**
- Prefer async/await over Combine. PascalCase types, camelCase members, 4-space indent, no force-unwrapping
- Search Apple docs for unfamiliar/new APIs (Liquid Glass, FoundationModels, latest SwiftUI) — don't assume

## Engineering workflow

- Run Edge Function gates with `./scripts/check-edge-functions.sh`.
- Run migration filename checks with `./scripts/check-migrations.sh`.
- Run the iOS build and unit tests with `./scripts/test-ios.sh`.
- Use [`docs/ENGINEERING_BASELINE.md`](docs/ENGINEERING_BASELINE.md) to track
  stabilization evidence.
- Follow
  [`docs/DATABASE_BASELINE_RECOVERY.md`](docs/DATABASE_BASELINE_RECOVERY.md)
  before changing migration history or attempting a fresh database replay.
- Use
  [`docs/WORKTREE_STABILIZATION_INVENTORY.md`](docs/WORKTREE_STABILIZATION_INVENTORY.md)
  to split the current mixed worktree into dependency-ordered changes.
- Copy [`docs/RELEASE_CHECKLIST.md`](docs/RELEASE_CHECKLIST.md) into every
  release pull request.
