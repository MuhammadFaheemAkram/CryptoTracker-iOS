# CryptoTracker

A live crypto market, watchlist and portfolio for iOS — built as a **Combine showcase**.

![Swift](https://img.shields.io/badge/Swift-6.0-orange.svg)
![Platform](https://img.shields.io/badge/iOS-17.0%2B-blue.svg)
![UI](https://img.shields.io/badge/UI-SwiftUI-purple.svg)
![License](https://img.shields.io/badge/license-MIT-green.svg)

---

## The Combine story

Most portfolio apps load a list once and call it reactive. CryptoTracker is built around a
market that will not sit still, because that is the only honest reason to reach for
Combine: **a stream of values over time**.

```text
                       ┌───────────────────────┐
                       │      PriceTicker      │  simulated market, ticks on an interval
                       │  CurrentValueSubject  │
                       └───────────┬───────────┘
                                   │ [CoinID: Quote]
        ┌──────────────────────────┼──────────────────────────┐
        │                          │                          │
        ▼                          ▼                          ▼
  CombineLatest4            scan(previous)             CombineLatest
 quotes · search ·       → PriceDirection            quotes · holdings
  sort · currency          (flash green/red)                  │
        │                          │                          ▼
        ▼                          ▼                 PortfolioValuation
   [MarketCoin]              row animation            total · P/L · %
        │                                                     │
        └──────────────────► @Observable state ◄──────────────┘
                                   │
                                   ▼
                              SwiftUI views
```

Combine handles the streams. `async`/`await` handles one-shot work such as the initial
seed load. `@Observable` holds the resulting view state. Each tool does the job it is
actually good at, and `docs/COMBINE_PIPELINES.md` explains every pipeline marble by
marble.

Because there is no backend, "live" prices come from a **simulated ticker** — a Combine
publisher that nudges every price on an interval, seeded from bundled JSON. That is
deliberate, and it is the heart of the demo.

---

## Project status

Built in strict phases, one commit each. **All six are complete**, and Phases 7A and 7B
(branch `feature/api-binding`) connect the app to its real backend, the CryptoTracker API.

| Phase | Scope | Status |
|------:|-------|--------|
| 1 | Foundation — project config, design system, navigation, DI, app shell | ✅ Done |
| 2 | Domain models, bundled seed, fake service, static market list | ✅ Done |
| 3 | **Live prices with Combine** — ticker, `CombineLatest4`, `scan` flashes | ✅ Done |
| 4 | Watchlist (SwiftData) + coin detail with Swift Charts | ✅ Done |
| 5 | Portfolio with live valuation + allocation donut | ✅ Done |
| 6 | Settings, documentation, CI polish | ✅ Done |
| 7A | **The real API** — market, FX, a FIFO transaction ledger, sign-in and two-way sync | ✅ Done |
| 7B | **Live WebSocket stream**, price alerts, notifications, an in-app banner, push handling | ✅ Done |

See [`docs/ROADMAP.md`](docs/ROADMAP.md) for what each phase delivered, and each
`PHASE_N_SUMMARY.md` for a write-up including the mistakes that phase caught.

**The market is live, and real.** Prices come from the API over a WebSocket (7B), falling back
to REST polling only while the stream can't deliver; a chip says Live, Reconnecting, Delayed
or Paused. Rows flash green and red as they change,
search is debounced, and sorting, watch state and currency all re-derive the list reactively
through one `CombineLatest4`. Every pipeline is documented marble by marble in
[`docs/COMBINE_PIPELINES.md`](docs/COMBINE_PIPELINES.md).

---

## Features

- **Market** — every coin with a live price, a 24h change badge and a sparkline. Rows
  flash green or red as prices move.
- **Search & sort** — debounced search and four sort orders, both re-deriving the list
  through one Combine pipeline rather than mutating a cached array.
- **Watchlist** — star coins; the list persists in SwiftData and updates against the same
  price stream.
- **Coin detail** — live header, market stats and a Swift Charts price chart built from
  accumulated ticks, so it grows while you watch it.
- **Portfolio** — a ledger of Buy / Sell / Transfer-in transactions (fee, currency, date,
  note) valued with FIFO exactly as the server does: one row per coin, realised and
  unrealised profit, a "Sold" section, and an allocation donut chart.
- **Settings** — fiat currency (real ECB rates since 7A), tick interval, appearance, and
  **Sign in to sync**: watchlist, portfolio and two settings follow your account, and
  everything still works offline.
- **Price alerts** (7B, signed in) — "Bitcoin above €65,000", "Solana down 10 % in 24 h",
  once or repeating, pause and delete; the server watches them while the phone sleeps. A
  notifications list with unread dots, a bell with the count on the Market, an in-app banner
  on any screen, and a tapped notification opening its coin.

---

## Tech stack

| Area | Choice |
|---|---|
| Language | Swift 6, strict concurrency, `SWIFT_DEFAULT_ACTOR_ISOLATION = nonisolated` |
| Minimum OS | iOS 17.0 · Xcode 26 |
| UI | SwiftUI only |
| View state | Observation (`@Observable`, `@State`, `@Environment`) |
| Streams | **Combine** — ticker, debounce, `combineLatest`, `scan` |
| One-shot async | `async`/`await`, `Task` |
| Networking | `URLSession` (7A), tokens in the Keychain, one shared refresh; `URLSessionWebSocketTask` (7B) |
| Notifications | `UserNotifications` (7B): the delegate for taps, permission after the first alert |
| Persistence | SwiftData (`@Model`), the source of truth for every screen |
| Preferences | `@AppStorage` behind a settings store |
| Charts | Swift Charts (detail + allocation); hand-drawn `Path` for sparklines |
| DI | Protocol-based constructor injection, one composition root |
| Tests | Swift Testing (`@Test`, `#expect`) with protocol fakes |
| Dependencies | None. First-party frameworks only. |

---

## Architecture

Unidirectional, with a strict layer boundary at every arrow:

```text
SwiftUI View
    │  intents (method calls)
    ▼
@Observable ViewModel ──── owns Combine subscriptions (Set<AnyCancellable>)
    │
    ▼
UseCase  (one verb each: LoadMarket, ToggleWatch, AddHolding…)
    │
    ▼
Repository protocol  (domain layer owns the protocol)
    │
    ▼
Data layer ── FakeMarketService (bundled JSON) · PriceTicker · SwiftData · SettingsStore
    │
    └──────── mappers ────────► domain models (Sendable structs)
                                        │
                                        ▼
                              back up to the view as state
```

Rules that are enforced rather than aspirational:

1. Views are stateless; they render state and send intents.
2. View models expose read-only state and receive intents as methods.
3. Repositories hide their data source behind a protocol defined in the domain layer.
4. DTO, `@Model`, domain model and UI model are separate types with mappers between them.
5. The network layer never drives the UI — offline-capable data is observed from SwiftData.
6. Navigation is type-safe data (`Route` enum + `navigationDestination`).
7. Every async surface models loading / success / empty / error explicitly.
8. UI-facing types are `@MainActor`; shared value types are `Sendable`.

Full write-up in [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md).

---

## Folder structure

```text
CryptoTracker/
├── App/              CryptoTrackerApp, RootView
├── Core/
│   ├── Common/       AppError, MoneyFormatter, PercentFormatter, extensions
│   ├── DesignSystem/ Theme + components (CoinRow, Sparkline, CTButton, …)
│   ├── Navigation/   AppTab, Route, SheetRoute, Router
│   ├── Networking/   MarketService protocol, FakeMarketService, DTOs, JSON seed
│   ├── Prices/       PriceTicker — the Combine price engine
│   ├── Persistence/  ModelContainer, @Model types (WatchItem, HoldingRecord)
│   └── Storage/      UserDefaultsSettingsStore
├── Domain/
│   ├── Model/        Coin, Quote, MarketCoin, PortfolioPosition, PriceDirection…
│   ├── Repository/   protocols
│   └── UseCase/      one type per verb
├── Data/             Mapper/, Repository/
├── Feature/
│   ├── Market/       MarketView + ViewModel + State
│   ├── CoinDetail/   detail + price chart
│   ├── Watchlist/    starred coins
│   ├── Portfolio/    holdings + valuation
│   ├── Settings/     preferences
│   └── DesignSystemGallery/   in-app style guide
└── DI/               AppEnvironment — the composition root
```

Folders appear as their phase lands, so the tree always matches what actually builds.

---

## How to run

Requires Xcode 26 or later.

```bash
open CryptoTracker.xcodeproj
```

Pick any iOS 17+ simulator and run. Since 7A the app talks to the CryptoTracker API
(`cryptotracker-api`): start its Compose stack (`docker compose up`, nginx on port 8096).
The simulator reaches it at `http://127.0.0.1:8096/v1/`, which is the default.

To point the app elsewhere (a phone on your Wi-Fi, a deployed server), copy
`Config/Local.xcconfig.example` to `Config/Local.xcconfig` (git-ignored) and set:

```text
CRYPTOTRACKER_API_BASE_URL = http:/$()/192.168.1.20:8096/v1/
```

(`/$()/` is how an `.xcconfig` writes `//`.) The value reaches the app through
`Info.plist`; `APIConfiguration` reads it, and an environment variable of the same name
overrides it for a test run. No account is needed for the market; "Sign in to sync" in
Settings uses the API's demo account or one you create.

From the command line:

```bash
xcodebuild build -scheme CryptoTracker -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

---

## How the demo data works

> **Since Phase 7A** the market comes from the API through `APIMarketService`, behind the
> same `MarketService` protocol. `FakeMarketService` and its bundled seed remain for SwiftUI
> previews and tests. The text below describes the six original phases.

There was no backend. The data layer is shaped exactly as it would be against a real API,
then backed by a fake:

```swift
protocol MarketService: Sendable {
    func coins() async throws -> [CoinDTO]
}

final class FakeMarketService: MarketService {
    private let shouldThrowError: Bool            // flip to exercise the error state

    func coins() async throws -> [CoinDTO] {
        try await Task.sleep(for: latency)              // simulated latency
        if shouldThrowError { throw AppError.network }
        return try Self.decode(resourceName, from: bundle)   // bundled JSON
    }
}
```

Swapping in a real `URLSession` implementation is a one-line change in `AppEnvironment`;
no caller knows the difference. From the seed onward, the `PriceTicker` takes over and
generates the movement.

**Money travels as strings.** `coins_seed.json` sends prices as `"67240.50"`, not
`67240.50`. A JSON number is an IEEE-754 double and cannot hold `0.1` exactly, so decoding
money through one bakes in error — which is why Coinbase and Kraken transport decimal
quantities as strings too. `CoinDTO` holds `String`, `CoinMapper` parses to `Decimal`, and
money never passes through binary floating point.

The mapper parses strictly, for two reasons that are easy to get wrong:
`Decimal(string:)` is locale-sensitive (`"67240.50"` becomes `6724050` under a comma
separator) and it accepts any valid *prefix* (`"1,234.5 USD"` returns `1`, not `nil`).

---

## How local persistence works

The watchlist, the transactions and the exchange rates live in **SwiftData**. Repositories
expose domain structs, never `@Model` objects, so persistence stays an implementation detail.

Since 7A every row also carries a **sync state**: a change is saved locally first (the
screen updates at once, online or not), and `SyncEngine` sends it when it can, then pulls
the account's copy. Holdings saved by an older build become `BUY` transactions at the first
launch (`LegacyHoldingsMigration`).

> **SwiftData → Core Data note.** SwiftData is a Swift-native layer over the same Core
> Data stack. A `@Model` class maps to an `NSManagedObject` entity, `ModelContainer` to
> `NSPersistentContainer`, `ModelContext` to `NSManagedObjectContext`, and `@Query` to an
> `NSFetchRequest` with a `FetchedResultsController`. Because this project keeps the
> persistence types behind repository protocols, porting to Core Data — for an iOS 16
> deployment target, say — means rewriting one folder rather than the app.
>
> One trap worth knowing: a `ModelContext` does **not** retain its `ModelContainer`. Any
> type holding a context must hold the container too, or the context dangles and SwiftData
> traps with no error message. See [`docs/TESTING.md`](docs/TESTING.md).

---

## Testing

[Swift Testing](https://developer.apple.com/documentation/testing) with protocol fakes.

```bash
xcodebuild test -scheme CryptoTracker -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

**422 tests across 61 suites** today: navigation, formatting, seed decoding, mapping,
service and repository behaviour, the market derivation, the Combine pipelines — ticker
emissions, `scan` directions, debounce coalescing, whole-pipeline re-derivation — and
SwiftData persistence against a fresh in-memory container per test, and the
portfolio valuation arithmetic. Phase 7A added the server's own 312 FIFO ledgers replayed
digit for digit, the API's contract examples, the token refresh against a stubbed
`URLProtocol`, and the sync engine against an in-memory fake server. Phase 7B added the
stream's frames against the API's fixtures, the connection rules on a fake socket and a
clock the test moves by hand, and alerts, notifications, the banner and push handling.

No test waits on a real timer: `PriceTicker` takes an injectable tick publisher, so a
`PassthroughSubject` plays the clock and the suite runs in under half a second. Every wait
is bounded, so a stalled stream fails loudly instead of hanging. Details in
[`docs/TESTING.md`](docs/TESTING.md).

---

## Documentation

| Document | What's in it |
|---|---|
| [ARCHITECTURE.md](docs/ARCHITECTURE.md) | Layers, boundaries, data flow, the decisions behind them |
| [TESTING.md](docs/TESTING.md) | Strategy, fakes, and the SwiftData/Swift Testing traps |
| [ROADMAP.md](docs/ROADMAP.md) | What each phase delivers |
| [LEARNING_NOTES.md](docs/LEARNING_NOTES.md) | Every iOS/Swift concept the app demonstrates |
| [INTERVIEW_NOTES.md](docs/INTERVIEW_NOTES.md) | Q&A tailored to this codebase |
| **[COMBINE_PIPELINES.md](docs/COMBINE_PIPELINES.md)** | **Every stream, with marble diagrams and the operator choices behind them** |
| [SCREENSHOTS.md](docs/SCREENSHOTS.md) | Screens as they land |
| [PHASE_1_SUMMARY.md](docs/PHASE_1_SUMMARY.md) | Foundation phase write-up |
| [PHASE_2_SUMMARY.md](docs/PHASE_2_SUMMARY.md) | Models, seed and the static market list |
| [DATA_MODEL.md](docs/DATA_MODEL.md) | Every model type, the seed format, and the SwiftData schema |
| [PHASE_3_SUMMARY.md](docs/PHASE_3_SUMMARY.md) | Live prices, and what the pipeline replaced |
| [PHASE_4_SUMMARY.md](docs/PHASE_4_SUMMARY.md) | Watchlist persistence and the coin detail chart |
| [PHASE_5_SUMMARY.md](docs/PHASE_5_SUMMARY.md) | Live portfolio valuation, and the four ways the maths goes wrong |
| [PHASE_6_SUMMARY.md](docs/PHASE_6_SUMMARY.md) | Settings, and what it cost to add them |

Learning notes and interview notes are finalised at the end of the project; both grow one
section per phase.

---

## Screenshots

| Market | Coin detail | Portfolio |
|---|---|---|
| ![Live market](docs/screenshots/market-dark.png) | ![Coin detail](docs/screenshots/detail-live-light.png) | ![Portfolio](docs/screenshots/portfolio-dark.png) |

| Watchlist | Add holding | Settings |
|---|---|---|
| ![Watchlist](docs/screenshots/watchlist-light.png) | ![Add holding](docs/screenshots/holding-editor-dark.png) | ![Settings](docs/screenshots/settings-light.png) |

The tinted washes behind the prices are live flashes — green where the last tick raised the
price, red where it lowered it. The chart in the second frame is built from ticks
accumulated since that screen opened. Every screen, in both appearances, is in
[`docs/SCREENSHOTS.md`](docs/SCREENSHOTS.md).

More, including both appearances, in [`docs/SCREENSHOTS.md`](docs/SCREENSHOTS.md).

---

## Contributing

Issues and pull requests are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md) and the
[Code of Conduct](CODE_OF_CONDUCT.md).

## License

MIT — see [LICENSE](LICENSE).
