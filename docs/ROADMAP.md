# Roadmap

CryptoTracker was built in six phases, one commit each, then connected to its API in 7A/7B.
A phase ships only when the project compiles, its tests pass, and its summary document is
written.

---

## ✅ Phase 1 — Foundation

`feat(app): setup cryptotracker foundation`

Project configuration (iOS 17, Swift 6, strict concurrency, unit-test target), the design
system, `Route` + `Router`, `AppEnvironment`, the four-tab shell with placeholder screens,
and an in-app design-system gallery.

→ [PHASE_1_SUMMARY.md](PHASE_1_SUMMARY.md)

---

## ✅ Phase 2 — Models, fake seed, static market

`feat(market): implement market list with fake data`

- Domain models: `Coin`, `Quote`, `MarketCoin`, `MarketSeed`, `Currency`, `SortOption`
- `CoinDTO` + `CoinMapper`, bundled `coins_seed.json` (32 coins, money as decimal strings)
- `MarketService` protocol, `FakeMarketService` with simulated latency and an error toggle
- `MarketRepository` (domain-owned protocol), `DefaultMarketRepository`, `LoadMarketUseCase`
- `MarketViewModel` rendering a **static** list with loading / empty / error states, a sort
  menu and `.searchable`
- 40 new tests: seed decoding, mapping, service and repository behaviour, derivation

New concepts: `async`/`await`, cancellation vs failure, `Codable` with explicit
`CodingKeys`, strict `Decimal` parsing, protocol-based fakes, explicit UI state enums,
`nonisolated` pure functions on a `@MainActor` type.

→ [PHASE_2_SUMMARY.md](PHASE_2_SUMMARY.md)

---

## ✅ Phase 3 — Live prices with Combine ★ the showcase

`feat(prices): implement live price streams with combine`

- `PriceTicker` — a `CurrentValueSubject` of `[CoinID: Quote]` nudged on an interval, with
  mean reversion, per-coin volatility, and a 24h figure recomputed from a baseline
- `Publishers.CombineLatest4(quotes, debouncedSearch, sort, currency)` deriving the list
- `scan` comparing each snapshot to the previous to emit a `PriceDirection` per coin
- Green/red row flashes and `.contentTransition(.numericText())` roll-overs
- Ticker start/stop tied to `scenePhase`; `TickInterval` ready for the Phase 6 picker
- 34 new tests: ticker emissions and lifetime, `scan` directions, debounce coalescing,
  whole-pipeline re-derivation on every input
- **[`docs/COMBINE_PIPELINES.md`](COMBINE_PIPELINES.md)** — a marble-style explanation of
  every pipeline

New concepts: Combine publishers and operators, `Set<AnyCancellable>` lifetime, scheduler
and clock injection, the Combine ↔ Observation bridge, isolating Combine under Swift 6.

→ [PHASE_3_SUMMARY.md](PHASE_3_SUMMARY.md)

---

## ✅ Phase 4 — Watchlist + coin detail + charts

`feat(watchlist): add watchlist and coin detail charts`

- SwiftData `WatchItem` and `PersistenceController`; `WatchlistRepository` holding its
  container alongside its context and republishing after every mutation
- Star/unstar from Market and Coin Detail, both through the store — no local copies
- Watchlist screen sharing `CoinRow` with Market: the user's own order, swipe to unwatch,
  drag to reorder, persisted
- Coin detail: live header, stat grid, and a Swift Charts price chart fed from a bounded
  60-tick buffer, with a seeded 7-day range beside it
- The coin catalogue moved into `MarketRepository`, loaded once for all three screens
- 43 new tests: SwiftData against a fresh in-memory container per test, reorder semantics,
  buffer bounds, and watch state reaching every pipeline

New concepts: SwiftData `@Model`, `ModelContainer`/`ModelContext` lifetime, `#Predicate`,
Swift Charts, publishing store changes into a Combine pipeline, accumulating stream history
with `scan`.

→ [PHASE_4_SUMMARY.md](PHASE_4_SUMMARY.md) · [DATA_MODEL.md](DATA_MODEL.md)

---

## ✅ Phase 5 — Portfolio with live valuation

`feat(portfolio): implement portfolio with live valuation`

- SwiftData `HoldingRecord`, `PortfolioRepository`, add/edit/remove sheet
- `CombineLatest4(coins, quotes, holdings, currency)` producing a `PortfolioValuation`
- Live total value, weighted 24h change, per-position P/L, allocation donut (`SectorMark`)
- `SheetRoute` + `Router.presentedSheet`; "Add to portfolio" from Coin Detail
- `DecimalInput` — locale-aware, strict parsing of numbers a person typed
- 67 new tests: valuation maths including zero cost basis and impossible 24h figures,
  SwiftData CRUD, input parsing across locales, and the pipeline end to end

New concepts: joining a stream to a store, `Decimal` arithmetic under continuous updates,
sheet routing as data, `SectorMark`, validation at the form and at the boundary.

→ [PHASE_5_SUMMARY.md](PHASE_5_SUMMARY.md)

---

## ✅ Phase 6 — Settings, documentation, CI

`docs(project): finalize cryptotracker documentation and CI setup`

- `AppSettings`, `AppearanceMode`, `SettingsRepository` and a `UserDefaults`-backed store
  that publishes changes and ignores no-op writes
- Fiat currency reformats every price live, the tick interval drives the ticker (including
  pausing it), appearance switches the whole app — each written once and consumed by
  pipelines that already treated it as an input
- Finalised `README` and every document; a complete real screenshot set for every screen in
  both appearances
- 16 new tests: store persistence and fallbacks, and each setting's effect end to end

New concepts: `UserDefaults` behind a store rather than `@AppStorage`, treating persisted
preferences as untrusted input, and driving live pipelines from user settings.

→ [PHASE_6_SUMMARY.md](PHASE_6_SUMMARY.md)

---

## ✅ Phase 7A — The real API (branch `feature/api-binding`)

`feat(api): connect cryptotracker to the real API`

The six phases ran on a fake market. 7A connects the app to the CryptoTracker API
(`cryptotracker-api`, the 10th backend), with the Android app as the spec:

- The market (catalogue, prices, charts per range, ECB exchange rates) from the server, no
  account needed; `PriceTicker` polls `/v1/market/quotes` behind the same
  `CurrentValueSubject`, and never goes back to an older `seq`
- Real currency conversion, falling back to dollars (and saying so) until a rate is known
- Holdings become a ledger of transactions (Buy / Sell / Transfer in, fee, currency, date,
  note), valued with FIFO digit for digit like the server (312 server-made ledgers checked)
- "Sign in to sync": tokens in the Keychain, a two-way `SyncEngine` over SwiftData (merge
  at the first sign-in, push, pull), drag-to-reorder sent as the server's
  `move {afterCoinId}`
- The server URL from an untracked `Config/Local.xcconfig`

→ [PHASE_7A_SUMMARY.md](PHASE_7A_SUMMARY.md)

---

## ✅ Phase 7B — Live stream, alerts and push (branch `feature/api-binding`)

`feat(api): live stream, price alerts and push (Phase 7B)`

- The WebSocket (`URLSessionWebSocketTask`) behind the same `CurrentValueSubject`: one
  connection loop, subscription and token sent again after every hello, the server's
  `retryMs` or a jittered backoff, a heartbeat watchdog; REST polling only while it can't
  deliver; a Live / Reconnecting / Delayed / Paused chip
- Price alerts (above / below a price in any currency, up / down % in 24 h, once or repeating,
  pause, delete, 50 per account), the notifications list with unread dots and paging, the
  Market's bell with its count, an in-app banner on any screen
- Push handling (`UNUserNotificationCenterDelegate`): a tap opens the coin and marks it read;
  the device registered once a day with `pushToken: null` (no APNs without a paid developer
  account); checked with `simctl push`

→ [PHASE_7B_SUMMARY.md](PHASE_7B_SUMMARY.md)

---

## Beyond the six phases

Ideas that would extend the app rather than complete it:

- ~~**Price alerts**~~: done in Phase 7B, watched by the server (no `BGTaskScheduler` needed).
- **Real push** — an APNs key (paid developer account) and Firebase Messaging behind
  `PushTokenSource`; nothing else changes.
- **Widgets** — a WidgetKit extension showing watchlist prices.
- ~~**Real API**~~: done in Phase 7A (and the WebSocket stream in 7B).
- **Snapshot tests** for the design system.
- **Localisation** via a string catalog — the formatters are already locale-aware.
- **Local SPM package** for the design system, turning its "no domain imports" convention
  into a compiler-enforced boundary.
