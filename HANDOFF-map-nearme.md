# HANDOFF — Next task: Map / Near-Me discovery

New chat, same project (Xcode + Claude Code). Your persistent memories already carry the
**engineering standards**, **haptics/feel priority**, and **Apple-sign-in** notes — follow them.
This doc adds the task spec + environment gotchas not in memory.

## Task: Map / Near-Me
Let players discover games by proximity. Deliver, to standard (MVVM + protocol DI + Swift Testing):

1. **`LocationProviding` protocol + `LocationService`** wrapping `CLLocationManager`
   (request when-in-use auth; one-shot current `CLLocationCoordinate2D?`). Guard a missing
   `NSLocationWhenInUseUsageDescription` and denied/failed auth → return nil, never crash
   (mirror `CalendarService`/`HealthManager` guarding). Ship a recording mock.
2. **Distance sort + "within X mi" filter** on the Games feed, computed from the user to each
   `match.slot?.facility` coordinate via `CLLocation.distance(from:)` (show miles). No-coordinate games sort last.
3. **Map view**: MapKit map of upcoming games as tappable pins → push existing `MatchDetailView`.
   Add a list/map toggle on the Games tab; keep the card feed intact.
4. Inject `LocationProviding` (production default). Decide: extend the already-DI'd `GamesViewModel`
   (add `userLocation` + distance helpers) vs. a new `DiscoveryViewModel` consuming shared matches.
   Justify in the Plan. Views stay I/O-free.
5. **Tests** (`Game FindedTests/`, Swift Testing): distance sort correctness, radius filter
   (inclusive boundary + empty), no-coordinate handling, location-denied path (feed still works),
   any new VM load/state. Run the FULL suite green (currently **32 pass**).

**Confirm with the user before coding:** (a) surface — list/map toggle on Games tab vs. new tab;
(b) default sort — soonest-first vs. nearest-first once granted; (c) filter UI — a "within N mi"
control beside the existing Skill/Type/Spots filters.

**User setup (give click steps):** add `NSLocationWhenInUseUsageDescription` via
Target → Build Settings → search "Location When In Use" → set value → Cmd+S → clean build.
No capability needed for when-in-use.

## No schema change needed
`Facility` already has `latitude`/`longitude` (Double?), `city`, `address`, `photoURL`. Games carry it
via `match.slot?.facility`. **`MatchDetailView.swift` already renders a MapKit `Map(initialPosition:)`
with a `Marker` and builds `CLLocationCoordinate2D` from the facility — reuse that exact pattern.**

## Patterns to match (already in the codebase)
- Services = structs conforming to a `*Servicing` protocol, wrapping `SupabaseManager.shared.client`.
  See `MatchServicing`, `SlotServicing`, `ProfileServicing`, `StatsServicing`, `FacilityServicing`,
  `SessionProviding`, `NotificationScheduling`, `CalendarWriting`.
- `GamesViewModel` is fully DI'd (7 injected protocols w/ production defaults) — the model for how to
  add `LocationProviding`. Realtime is in `startRealtime()` (uses client directly; untested — known debt).
- Design system in `Views/Theme.swift`: `Brand.primary`, `.card()`, `TagChip`, `InitialsAvatar`,
  `AvatarStack`, `PressableCardStyle`, shimmer/skeleton. Haptics via `Haptics`/`HapticEngine` +
  `.sensoryFeedback`. Add feedback + motion to every new interaction.
- Tests: `@testable import Game_Finded`; recording mocks + `Fixtures` factory in `Mocks.swift`.

## Environment gotchas (will cost time if ignored)
- **NEVER edit `project.pbxproj`** (Xcode open; a steering hook blocks it). Targets/capabilities/Info
  keys = user does in Xcode UI (give click steps).
- **Info.plist keys via Build Settings** (`GENERATE_INFOPLIST_FILE=YES`, `INFOPLIST_KEY_*`), not a plist
  file. The Info *tab* was flaky; Build Settings worked reliably.
- **Synchronized folders:** new app files → `<repo>/Game Finded/Game Finded/...`; new tests →
  `<repo>/Game Finded/Game FindedTests/...`. Both auto-add to their targets. Verify on disk after writing
  (there are two similarly named "Game FindedTests" folders — use the one under the inner `Game Finded/`).
- **Build/test** with `xcode-tools` MCP (`BuildProject`, `RunAllTests`) — actually run them; don't infer.
- **Swift Testing concurrency gotcha:** don't call `@MainActor` mock `init()`s in nonisolated
  default-parameter values — default params to `nil`, construct inside the `@MainActor` test body.
- Apple Developer enrollment pending → Apple sign-in off (use email). Haptics/HealthKit need a device.
  CoreLocation works in the Simulator via Features → Location (set a custom coordinate near a seeded
  facility, e.g. Castle Rock/Littleton/Lakewood, to see near-me results).

## First message to send
"Read HANDOFF-map-nearme.md at the repo root, then build Map / Near-Me. Start with the Plan & impact
analysis and confirm the 3 surface/sort/filter decisions before implementing; then ship
LocationProviding + distance sort/filter + map view + tests and run the full suite."
