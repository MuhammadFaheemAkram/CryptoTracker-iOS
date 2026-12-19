# Changelog

All notable changes to this project are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this
project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [Unreleased]

Ideas beyond the six phases are in [`docs/ROADMAP.md`](docs/ROADMAP.md#beyond-the-six-phases).

---

## [1.2.0] — 2026-12-19 — Phase 7B: Live stream, alerts and push (branch `feature/api-binding`)

Prices arrive over a WebSocket, and price alerts reach the phone: 422 tests in 61 suites.

### Added

**The live stream**
- `MarketStream` over `URLSessionWebSocketTask` (`GET /v1/ws`, protocol v1) behind the same
  `CurrentValueSubject`: subscription and token sent after every hello, only changes after
  that; the server's `retryMs`, `retryMs: null` = gave up, otherwise a 1 s … 30 s backoff with
  jitter; a connection silent for 2 × the heartbeat is dropped
- `PriceTicker` takes its prices from the stream and polls REST only while the stream is
  reconnecting or gave up; Paused stays connected but unsubscribed (alerts still arrive);
  the background closes the socket
- The Market's chip: Live, Connecting, Reconnecting, Delayed (more than half the prices stale,
  or gave up) and Paused

**Alerts and notifications** (signed in)
- Price alerts: above / below a price in any currency, up / down % in 24 h, once or
  repeating; pause, resume, delete (with a confirmation); 50 per account; the server's
  limits checked in the editor with the same messages as Android
- "Set price alert" on Coin Detail, Price alerts and Notifications in Settings, and a bell
  with the unread count on the Market (a guest is offered sign-in)
- The notifications list: unread dots, paging, mark all read; tapping opens the coin
- An in-app banner on any screen when an alert fires while the app is open; View opens the
  coin and marks it read, without stacking a second copy of a coin already on top

**Push**
- `UNUserNotificationCenterDelegate` (completion-handler variants, on the main thread): a push
  the stream already showed isn't shown twice; a tap opens the coin (or the list for "several
  alerts") and marks it read, also when the tap launched the app
- Notification permission asked once, right after the first alert is saved
- `PushRegistrar`: `PUT /v1/me/devices/{installationId}` on sign-in and on return to the app,
  at most once a day unless something changed; `pushToken: null` until a push service is
  added behind `PushTokenSource`

### Changed
- Settings explains that Paused stops prices, not alerts

---

## [1.1.0] — 2026-12-19 — Phase 7A: The real API (branch `feature/api-binding`)

The app now runs on the CryptoTracker API: 339 tests in 51 suites.

### Added

**Networking and accounts**
- `APIClient` (`URLSession`): JSON and form requests, one shared token refresh for any
  number of requests failing at once, a refused refresh ending the session as "expired"
  (the app remembers whose data it holds), server errors as one readable sentence with the
  Retry-After wait, and no URL cache answering for the server
- Tokens in the Keychain (`KeychainTokenStore`), the account in `UserDefaults`, an
  installation id sent at login
- `APIConfiguration`: the server URL from `Config/CryptoTracker.xcconfig`, overridable in
  the git-ignored `Config/Local.xcconfig`
- Sign in / Sign up sheet, and an Account section in Settings (status, Sync now, sign out with a confirmation that names unsent changes)

**Market**
- `APIMarketService` behind the existing `MarketService` protocol; the catalogue,
  quotes, charts and exchange rates come from `/v1/market` and `/v1/fx`
- `PriceTicker` polls `/v1/market/quotes` at the Settings interval behind the same
  `CurrentValueSubject`; an older `seq` or an older quote is never applied
- Coin Detail ranges from the server (Live, 1D, 7D, 1M, 1Y), a stale-price label, and
  "You hold …" with Add transaction
- Real currency conversion at ECB rates, falling back to dollars, and saying so, until a
  rate is known

**Portfolio**
- A ledger of transactions (Buy / Sell / Transfer in; fee, currency, date, note) with an
  editor that checks every server rule first, including "you held only … then"
- `Ledger`: the server's FIFO replay, half-even, 18 places; one row per coin, realised and
  unrealised profit, a Sold section, a coin's history screen
- `LegacyHoldingsMigration`: existing holdings become USD purchases at the first launch

**Sync**
- Sync states on stars and transactions; `SyncEngine`: merge at the first sign-in, push
  (stars at the end, drags as `move {afterCoinId}`, creates in replay order, deletes
  reversed, settings per field), then pull; refusals undone with a message
- Whose data is it: a first sign-in merges, the same person keeps unsent changes, someone
  else starts clean

**Tests**
- 99 new tests and 12 suites rewritten or added (339 total, 51 suites): the server's 312
  FIFO ledgers replayed on the phone, the API's contract examples, the refresh against a
  stubbed `URLProtocol`, the sync engine and sign-in against an in-memory fake server

### Changed
- `PriceTicker` polls instead of simulating a random walk
- The portfolio is per coin, from transactions, instead of one row per holding
- Currency changes convert at real rates instead of relabelling dollar amounts

### Removed
- `Holding`, `HoldingEditorView(Model)` (replaced by `Transaction` and the transaction
  editor); `HoldingRecord` stays only for the migration

### Fixed
- A sync requested in the instant a run was finishing could be lost (caught by a test)
- Refusal messages ended with ".." (the server's sentence already has a full stop)

---

## [1.0.0] — 2026-08-17 — Phase 6: Settings, Documentation and CI

All six phases complete: 239 tests in 37 suites, running in about a second.

### Added

**Settings**
- `AppSettings` (currency, tick interval, appearance) and `AppearanceMode`
- `SettingsRepository` protocol and `UserDefaultsSettingsStore` — the same defaults keys
  `@AppStorage` would use, exposed as a publisher so non-view code can subscribe
- `ObserveSettingsUseCase`, `UpdateCurrencyUseCase`, `UpdateIntervalUseCase`,
  `UpdateThemeUseCase`
- Settings screen with currency, live-update interval and appearance pickers

**Wiring**
- Currency now comes from the settings stream in Market, Watchlist, Portfolio, Coin Detail
  and the holding editor — one line per view model; no pipeline changed shape
- The composition root drives the ticker's interval and mirrors appearance for `RootView`
- A paused market stays paused across backgrounding

**Tests**
- 16 new (239 total, 37 suites): store persistence, fallbacks for unrecognised stored
  values, no-op write suppression, and each setting's effect end to end

**Documentation**
- `docs/PHASE_6_SUMMARY.md`, and a final pass over every other document
- A complete real screenshot set — every screen, both appearances, captured from the
  running app

---

## [0.5.0] — 2026-08-17 — Phase 5: Portfolio with Live Valuation

### Added

**Persistence**
- `HoldingRecord` `@Model` with `Decimal` amount and buy price, a stable `UUID` and a
  timestamp; the schema now carries both models in one container
- `SwiftDataPortfolioRepository` — container held alongside context, `@Model` objects never
  leaving the file, republishing on every mutation

**Domain**
- `Holding` (what the user entered), `PortfolioPosition` (valued at the current price),
  `PortfolioValuation` (positions plus totals computed in `init`), `AllocationSlice`
- `ObserveHoldingsUseCase`, `AddHoldingUseCase`, `UpdateHoldingUseCase`,
  `RemoveHoldingUseCase`, each validating at the boundary

**Portfolio screen**
- `CombineLatest4(coins, quotes, holdings, currency)` producing a valuation on every tick
  and every edit
- Hero header with total value, profit and loss, and a value-weighted 24h change
- Allocation donut (Swift Charts `SectorMark`) coloured from `CoinGlyphPalette`, with a
  legend; wedges aggregate per coin while rows stay per holding
- Position rows with live value, P/L and share of portfolio; swipe to delete, tap to edit

**Add / edit sheet**
- `SheetRoute` and `Router.presentedSheet`, presented from `RootView` so "Add to portfolio"
  works from Coin Detail on any tab
- `DecimalInput` — locale-aware, strict parsing of numbers a person typed
- Live validation, a live current price, "use current price", and a live "worth now" preview

**Tests**
- 67 new (223 total, 32 suites): valuation arithmetic including zero cost bases and a coin
  reported down 100 %, SwiftData CRUD with exact `Decimal` round-trips, decimal input across
  locales, and the pipeline revaluing on both ticks and edits

**Documentation**
- `docs/PHASE_5_SUMMARY.md`, including the four ways portfolio arithmetic goes wrong

### Changed

- `AppError` gained a `validation(String)` case, whose message is written for the user

---

## [0.4.0] — 2026-08-16 — Phase 4: Watchlist, Coin Detail and Charts

### Added

**Persistence**
- `WatchItem` `@Model` — coin id, timestamp and sort index, and nothing else
- `PersistenceController` — one schema, in-memory support for tests, documented fallback
- `SwiftDataWatchlistRepository` holding its `ModelContainer` alongside its `ModelContext`,
  and republishing the watchlist through a `CurrentValueSubject` after every mutation

**Watchlist**
- `Watchlist` domain value carrying both the user's order and O(1) membership
- `ObserveWatchlistUseCase`, `ToggleWatchUseCase`, `RemoveFromWatchlistUseCase`,
  `ReorderWatchlistUseCase`
- Watchlist screen: live rows in the user's order, swipe to unwatch, drag to reorder
- The star in `CoinRow` wired up in Market and Coin Detail — both write to the store and
  learn the result from the stream, so the three screens cannot disagree

**Coin detail**
- `TickHistory` / `PricePoint` — a bounded, value-type buffer threaded through a `scan`
- `CoinDetailViewModel` with a `CombineLatest4` over catalogue, quotes-plus-history,
  watch state and currency
- `PriceChartView` — Swift Charts line and gradient area with a padded y-domain
- Live / 7D range picker, market stat grid, star toggle

**Other**
- The coin catalogue moved into `MarketRepository`, loaded once and shared
- `Array.reordered(fromOffsets:toOffset:)` — `onMove` semantics without importing SwiftUI
  into the data layer

**Tests**
- 43 new (156 total, 25 suites): SwiftData against a fresh in-memory container per test,
  duplicate and ordering rules, reorder persistence, buffer bounds, weekly point mapping,
  detail states, and watch state reaching the market rows

**Documentation**
- `docs/DATA_MODEL.md` — every model type, the seed format, the SwiftData schema, and the
  SwiftData → Core Data mapping

---

## [0.3.0] — 2026-08-16 — Phase 3: Live Prices with Combine

### Added

**The price stream**
- `PriceTicker` — a `CurrentValueSubject<[CoinID: Quote], Never>` driven by a run-loop timer
  in `.common` mode, so ticks keep arriving while the list is being scrolled
- A mean-reverting random walk whose volatility follows each coin's own 24h move, so
  stablecoins stay flat and Solana still moves
- 24h change recomputed from a baseline derived at seed time, never accumulated
- Injectable tick publisher and drift generator, so tests drive time and randomness by hand
- `TickInterval` (fast / standard / relaxed / paused) as a domain type

**Reactive derivation**
- `QuoteSnapshot` with a pure `advanced(to:)`, and `ObserveQuotesUseCase` applying `scan`
  to turn the raw stream into one that knows which way each price moved
- `MarketViewModel` rebuilt as `CombineLatest4` over five inputs — coins, quotes with
  directions, debounced search, sort order and currency
- 300 ms `debounce` + `removeDuplicates` on search, with the scheduler and interval injected
- `MarketRepository` extended with the streaming half of the contract

**App**
- Ticker start/stop driven by `scenePhase`
- A pulsing "Live" badge, so a paused ticker and a flat market are distinguishable

**Tests**
- 34 new (113 total, 18 suites): ticker emission, walk behaviour, 24h maths, start/stop,
  `scan` directions, debounce coalescing, and re-derivation on every pipeline input
- `AsyncTestSupport`: bounded `waitUntil`, `settle`, and a `PublisherProbe` that records
  emissions so counts can be asserted

**Documentation**
- `docs/COMBINE_PIPELINES.md` — marble diagrams and operator rationale for every stream

### Changed

- `MarketState.loaded` now carries `[CoinRowModel]` rather than `[MarketCoin]`, so currency
  is a genuine pipeline input rather than something the view reapplies on each render
- `MarketViewModel.buildRows` gained a `directions` parameter; the derivation logic itself
  is unchanged from Phase 2

### Fixed

- A failed refresh no longer blanks a live list — `load()` only shows the skeleton when
  there is nothing to show
- `PriceChangeBadge` derives its arrow from the *rendered* percentage, so a change of
  -0.0004 % no longer shows a red down arrow beside "0.00%"
- `MoneyFormatter` compares the rounded magnitude against its threshold, so USDT at 1.0002
  and USDC at 0.9999 both render as `$1.00` instead of `$1.00` and `$1.0000`
- The "Live" toolbar badge no longer truncates to an ellipsis

---

## [0.2.0] — 2026-08-16 — Phase 2: Models, Fake Seed, Static Market

### Added

**Data**
- Bundled `coins_seed.json` with 32 coins — money transported as decimal strings, and a
  smoothed 24-point sparkline walk per coin that agrees with its 24h change
- `MarketService` protocol and `FakeMarketService` with injectable latency, an error
  toggle, and an injectable resource name and bundle
- `CoinDTO` / `MarketSeedDTO` with explicit `CodingKeys`
- `CoinMapper` — DTO to domain, with strict locale-independent decimal parsing
- `DefaultMarketRepository`

**Domain**
- `Coin`, `Quote`, `MarketCoin`, `MarketSeed`, `Currency`, `SortOption`
- `MarketRepository` protocol (owned by the domain layer) and `LoadMarketUseCase`

**Market feature**
- `MarketState` with explicit loading / empty / loaded / error cases
- `MarketViewModel` with a pure, `nonisolated`, static row derivation
- `MarketView`: list, `.searchable`, sort menu, pull-to-refresh, navigation to coin detail

**Design system**
- `SortMenu` component and the `MarketCoin` → `CoinRowModel` presentation mapping
- Curated brand colours for all 32 seeded coins, with the hashed palette as the fallback

**Tests**
- 40 new tests (76 total, 13 suites): seed decoding, key mapping, mapper failure modes,
  service and repository behaviour, filtering, sorting and view-model state transitions

### Fixed

- `JSONDecoder.keyDecodingStrategy = .convertFromSnakeCase` converts
  `price_change_percentage_24h` to `priceChangePercentage24H` and `sparkline_7d` to
  `sparkline7D` — capitalising after digit groups — so the seed failed to decode. Replaced
  with explicit `CodingKeys`.
- `Decimal(string:)` returns any valid prefix rather than `nil`, so `"1,234.5 USD"` parsed
  as `1`. `CoinMapper` now validates the shape before parsing and pins `en_US_POSIX`.
- `Sparkline` seed data used independent per-point noise, which rendered stablecoins as
  volatile. Replaced with an AR(1) walk whose deviation scales with each coin's own 24h
  move.

---

## [0.1.0] — 2026-08-16 — Phase 1: Foundation

### Added

**Project**
- iOS 17.0 deployment target, Swift 6 language mode with strict concurrency
- `SWIFT_DEFAULT_ACTOR_ISOLATION = nonisolated`, so actor isolation is stated explicitly
- `CryptoTrackerTests` unit-test target and a shared scheme for command-line and CI runs
- Generated app icon with light, dark and tinted variants

**Design system**
- `Theme`: semantic colour roles, 4-point spacing scale, radii, component sizes, a
  Dynamic-Type-based type ramp, elevation and named animations
- 17 asset-catalog colour sets with explicit light and dark values
- Components: `CoinRow`, `CoinRowSkeleton`, `FlashingPriceText`, `PriceChangeBadge`,
  `Sparkline`, `CoinGlyph`, `CTButton`, `HeroCard`, `StatTile`, `SectionHeader`,
  `LoadingView`, `BrandSpinner`, `CoinListSkeleton`, `EmptyStateView`, `ErrorView`
- Modifiers: `ctCard`, `shimmering`, `screenBackground`, `cardShadow`, `brandGlow`,
  `hairlineBorder`
- In-app design-system gallery, reachable from Settings

**App**
- `AppTab`, `Route` and `Router` with one navigation stack per tab
- `AppEnvironment` composition root with `live()` and `preview()` factories
- Four-tab shell with placeholder Market, Watchlist, Portfolio and Settings screens, and a
  Coin Detail destination

**Core**
- `AppError` — the single error type that reaches the UI
- `MoneyFormatter` with magnitude-adaptive fraction digits, compact suffixes and signed
  values; `PercentFormatter`; `Decimal` and `View` extensions
- `PriceDirection` domain enum with a design-system presentation extension

**Tests**
- 36 tests across 8 suites: router behaviour, currency and percent formatting, decimal
  helpers, price direction, sparkline geometry, glyph palette determinism

**Documentation**
- README, CONTRIBUTING, CODE_OF_CONDUCT, SECURITY, LICENSE (MIT)
- `docs/`: ARCHITECTURE, TESTING, ROADMAP, LEARNING_NOTES, INTERVIEW_NOTES, SCREENSHOTS,
  PHASE_1_SUMMARY
- GitHub issue and pull-request templates, and an `ios-ci.yml` workflow
