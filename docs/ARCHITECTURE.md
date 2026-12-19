# Architecture

CryptoTracker is a single-module SwiftUI app organised into four layers with one-way
dependencies. This document explains where each kind of code goes and — more usefully —
*why*, so the boundaries survive contact with the next feature.

---

## The layers

```text
┌──────────────────────────────────────────────────────────────┐
│  Feature          SwiftUI views + @Observable view models    │
│                   Knows: Domain. Never: Data, Core/Network.  │
├──────────────────────────────────────────────────────────────┤
│  Domain           Models · Repository protocols · Use cases  │
│                   Knows: nothing. Pure Swift, Sendable.      │
├──────────────────────────────────────────────────────────────┤
│  Data             Repository implementations · Mappers       │
│                   Knows: Domain, Core. Implements protocols. │
├──────────────────────────────────────────────────────────────┤
│  Core             DesignSystem · Navigation · Networking ·   │
│                   Prices · Persistence · Storage · Common    │
└──────────────────────────────────────────────────────────────┘
                    DI/AppEnvironment wires them together
```

The rule that keeps this honest: **the domain layer owns the repository protocols.** Data
implements them. So the dependency arrow points inward even though the data flows outward.

---

## Data flow

```text
       ┌─────────────────────────────────────────────────────┐
       │                    SwiftUI View                     │
       └───────────────┬─────────────────────▲───────────────┘
                       │ intent               │ state
                       ▼                      │
       ┌─────────────────────────────────────────────────────┐
       │        @Observable ViewModel  (@MainActor)          │
       │  owns Combine subscriptions in Set<AnyCancellable>  │
       └───────────────┬─────────────────────▲───────────────┘
                       │ call                 │ publisher / value
                       ▼                      │
       ┌─────────────────────────────────────────────────────┐
       │                      UseCase                        │
       └───────────────┬─────────────────────▲───────────────┘
                       ▼                      │
       ┌─────────────────────────────────────────────────────┐
       │            Repository (protocol → impl)             │
       └───────┬───────────────┬──────────────┬──────────────┘
               ▼               ▼              ▼
        APIMarketService   PriceTicker    SwiftData
        (URLSession, 7A)   (stream 7B,    (@Model)
                           poll fallback)
```

Since Phase 7A there is a second path for the account's data, and it never feeds a screen
directly:

```text
  screen ──save──▶ SwiftData row (pending) ──publisher──▶ screen       (instant, offline too)
                          │
                          └─ onLocalChange ──▶ SyncEngine (debounced 400 ms)
                                                 │ push: stars, drags, transactions, settings
                                                 │ pull: watchlist, every transaction page, settings
                                                 ▼
                                          APIAccountService ──▶ APIClient ──▶ /v1/me/…
                                                 │
                          SwiftData row (synced) ◀┘ ──publisher──▶ screen
```

SwiftData stays the single source of truth for the UI. The server is a place to send
changes and to pull other devices' changes from; a screen can't tell whether the row it
shows was written by the person or by a sync.

### The live stream (Phase 7B)

Prices arrive over one WebSocket (`GET /v1/ws`), behind the same `CurrentValueSubject` the
screens have read since Phase 3. No screen knows the socket exists:

```text
  URLSessionWebSocketTask ─▶ AsyncStream<StreamEvent> ─▶ MarketStream (@MainActor, one loop)
                                                            │  hello → subscribe {all, throttleMs}, auth {token}
                                                            │  snapshot / quotes → StreamBatch
                                                            │  alert → AlertsRepository.fired → banner
                                                            ▼
                     REST poll (only while Reconnecting / gave up) ─▶ PriceTicker ─▶ CurrentValueSubject ─▶ screens
```

- **One actor, no locks.** Socket events arrive through an ordered `AsyncStream` and are
  handled on the main actor one at a time, with "the interval changed" and "the token
  changed". The connection's state (hello seen, what it was told) is never touched by two
  threads.
- **The server remembers nothing.** After every (re)connect the phone sends its subscription
  and token again; the snapshot that answers makes every price right again.
- **Reconnects are spread out.** `closing.retryMs` is the server's own wait; `null` means don't
  retry by yourself (status *gave up*, prices by REST); a plain drop backs off 1 s, 2 s, 4 s … 30 s
  with equal jitter. Silence for 2 × the heartbeat counts as a dead connection.
- **Paused = connected, unsubscribed**, so alerts still arrive; the background closes the socket.
- `LiveStatus` (the Market's chip) joins the socket's state with the prices: Live becomes
  *Delayed* when more than half the quotes are stale.

### Alerts are online only

Price alerts and notifications live on the server, because the server is what watches prices
while the phone sleeps. `AlertsRepository` holds them for the screens but never queues a change
offline: an alert saved on a phone with no network would be an alert nobody watches. The
phone-made id still makes a retry safe. A fired alert can reach the phone twice (the stream,
then a push); `claimForDisplay(id)` lets only the first one show.

Two directions of travel, deliberately different:

- **One-shot loads** (the initial coin seed) go down as `async` calls and come back as
  values. `try await service.coins()`.
- **Continuous streams** (prices, watchlist contents, holdings) come back as Combine
  publishers that the view model subscribes to for the lifetime of the screen.

Reaching for Combine when a single value would do, or `async` when the value changes over
time, is the mistake this split exists to prevent.

---

## Why Combine *and* async/await

They solve different problems, and the app uses each where it fits:

| Need | Tool | Where |
|---|---|---|
| Load the seed once, handle failure | `async`/`await` | `MarketService.coins()` |
| A value that keeps changing | Combine publisher | `PriceTicker.quotes` |
| Several inputs, one derived output | `CombineLatest4` | market list derivation |
| Coalesce rapid keystrokes | `debounce` | search |
| Compare each value to the previous | `scan` | price direction / flash |
| Accumulate a stream's history | `scan` | the coin-detail chart buffer |
| Broadcast a stored change | `CurrentValueSubject` | `WatchlistRepository` |
| Write to a local store | synchronous `throws` | `toggle(_:)`, `move(…)` |
| Broadcast a preference | `CurrentValueSubject` | `UserDefaultsSettingsStore` |
| Hold view state SwiftUI renders | `@Observable` | every view model |

Persisted state is not special: the watchlist arrives as a publisher and the market pipeline
treats it exactly like the price stream. Tapping a star writes to the store, the store
republishes, and every screen that depends on watch state re-derives. Nothing updates a row
in place, which is what makes it impossible for two screens to disagree.

The bridge between them is deliberate and always in the same shape: **view models own
Combine subscriptions and publish results into `@Observable` state.** Views never see a
publisher.

```swift
@MainActor @Observable final class MarketViewModel {
    private(set) var state: MarketState = .loading
    private var cancellables = Set<AnyCancellable>()
}
```

The `Set<AnyCancellable>` is the lifetime: when the view model deallocates, the set empties,
the subscriptions cancel and the ticker loses its subscriber. Nothing has to remember to
tear down.

Every pipeline is documented, with marble diagrams and the reasoning behind each operator
choice, in [COMBINE_PIPELINES.md](COMBINE_PIPELINES.md).

---

## Model separation

Four kinds of "coin" exist, on purpose:

| Type | Layer | Shape | Lives as long as |
|---|---|---|---|
| `CoinDTO` | Core/Networking | `Codable`, mirrors the JSON | The decode call |
| `WatchItem`, `HoldingRecord` | Core/Persistence | `@Model`, mirrors the store | The `ModelContext` |
| `Coin`, `Quote`, `MarketCoin` | Domain | `Sendable` struct, mirrors the *problem* | The app |
| `CoinRowModel` | DesignSystem | Pre-formatted strings, mirrors the *pixels* | One render |

Mappers sit between them. It looks like duplication until the JSON changes shape, or
SwiftData needs a migration, or a designer asks for a different price format — at which
point exactly one type moves.

The cheapest demonstration is `CoinDTO.iconName`: the payload advertises artwork the app
does not ship, because glyphs are generated from the coin identifier. The DTO keeps the
field, because a DTO's job is to describe the payload truthfully. `CoinMapper` drops it,
because deciding what the app needs is the mapper's job. Neither type is wrong; they answer
different questions.

`Coin` and `Quote` are split for the same reason from the other direction: one changes on
every tick and the other never does. Phase 3's ticker publishes `[CoinID: Quote]`
snapshots, and bundling the name and supply figures into that would mean re-sending static
data forty times a second.

`CoinRowModel` in particular takes `priceText: String`, not `price: Decimal`. That keeps
currency and locale decisions in the view model, and lets the design system be reviewed
in a gallery with no data layer behind it.

### Money on the wire

`coins_seed.json` transports prices as decimal **strings** — `"67240.50"`, not `67240.50`.
A JSON number is an IEEE-754 double and cannot hold `0.1`, so decoding money through one
bakes in error before the app has done anything. Real exchange APIs do the same.

`CoinMapper` is therefore the only place that parses money, and it parses strictly, because
`Decimal(string:)` has two failure modes that are silent rather than loud: it is
locale-sensitive (`"67240.50"` → `6724050` under a comma separator), and it returns any
valid *prefix* rather than `nil` (`"1,234.5 USD"` → `1`). The mapper validates the shape,
then parses with `en_US_POSIX` pinned.

---

## Navigation

`Router` holds one `[Route]` per tab, plus one optional sheet:

```swift
@MainActor @Observable final class Router {
    var selectedTab: AppTab = .market
    var marketPath: [Route] = []
    var watchlistPath: [Route] = []
    var presentedSheet: SheetRoute?
    // …
}
```

- Each tab keeps its own history, which is what a tab bar means to users.
- `Route` is `Hashable` data, so navigation state is testable without rendering.
- All destinations resolve in one `switch` in `RootView`; a screen pushing `.coinDetail`
  never learns which view answers it.
- Re-selecting the active tab pops it to root, matching platform behaviour.
- Sheets are a separate enum: a modal has no stack, no back button and no per-tab history,
  and one optional means two cannot be presented at once.

---

## Dependency injection

One composition root, `AppEnvironment`, constructed once in `CryptoTrackerApp` and injected
with `.environment(...)`. No singletons, no service locator, no third-party container.

```swift
@main struct CryptoTrackerApp: App {
    @State private var environment: AppEnvironment? = CryptoTrackerApp.isHostingTests ? nil : .live()
}
```

The `isHostingTests` guard matters more than it looks: a unit-test bundle is hosted inside
the app process, so `@main` runs before the first test. Once Phase 4 adds SwiftData, an
eagerly-built graph would open the real on-disk store in a process whose tests build their
own in-memory container.

Every phase adds **one** layer to `AppEnvironment` and nothing anywhere else:

```text
APIMarketService  ──▶ DefaultMarketRepository ──▶ LoadMarket / ObserveCoins / ObserveQuotes
PriceTicker       ──┘          (7A: was FakeMarketService)
ModelContainer    ──▶ SwiftDataWatchlistRepository ──▶ watchlist use cases
                  ├─▶ SwiftDataPortfolioRepository ──▶ transaction use cases (7A: the ledger)
                  └─▶ SwiftDataFxRepository        ──▶ ObserveDisplayCurrency (7A)
UserDefaults      ──▶ UserDefaultsSettingsStore    ──▶ settings use cases
Keychain          ──▶ AuthSession ──▶ APIClient ──▶ APIAccountService ──▶ SyncEngine, AuthRepository (7A)
```

**7A's defaults are the safe ones.** `AppEnvironment.init` defaults to an in-memory token
store, an in-memory account store and a throwaway sync-book suite; only `live()` passes the
Keychain and `UserDefaults.standard`. A test or a preview that builds an environment can
never read or overwrite a real sign-in.

Each phase added exactly one row to that table and nothing else. Phase 6's settings store
was the last, and adding it changed one line in each view model that formats money —
currency had been a pipeline input since Phase 3, so only its source moved.

View models are built here too, via `makeMarketViewModel()` and friends, so a screen
receives its dependencies rather than reaching for them. `RootView` calls those factories
when it builds a tab root; each screen stores the result in `@State`, so an instance
created on a later body pass is discarded rather than replacing the live one.

---

## Concurrency

Swift 6 language mode, strict concurrency, and `SWIFT_DEFAULT_ACTOR_ISOLATION = nonisolated`.

That last setting is a choice. Xcode 26 defaults new projects to MainActor-by-default,
which makes unannotated types implicitly main-actor isolated. Turning it off means
isolation has to be stated:

- **`@MainActor`** — `Router`, `AppEnvironment`, every view model, and the whole Combine
  surface: `PriceTicker`, `MarketRepository`, the use cases. Since 7A also `APIClient`,
  `AuthSession` and `SyncEngine`: one actor means a token refresh and a sync run are
  serialised by construction (`refreshTask`, `currentRun`), with no locks.
- **`Sendable`** — `Coin`, `Quote`, `QuoteSnapshot`, `PriceDirection`, `CoinRowModel`,
  `Route`, `AppTab`. Anything that crosses an isolation boundary.
- **`nonisolated`** — pure functions: `buildRows`, `render`, `sorted`, `matches`, and
  value-type namespaces such as `MoneyFormatter`.

### Why Combine is main-actor isolated

Combine predates `Sendable`. `CurrentValueSubject`, `AnyPublisher` and `AnyCancellable`
carry no concurrency annotations, so a nonisolated ticker would need `@unchecked Sendable`
and a lock around its state. Isolating the whole streaming surface to the main actor is
simpler and truthful: it exists to drive UI at a one-to-five second cadence over a few dozen
coins. The work that would actually benefit from a background thread — decoding and mapping
the seed — stays nonisolated behind `MarketService`.

Two consequences worth knowing:

- **`receive(on:)` is not decoration.** The `sink` closure touches main-actor state. Because
  `sink(receiveValue:)` takes a non-`@Sendable` closure, one formed in a `@MainActor` method
  inherits that isolation and compiles — but the compiler cannot prove which thread the
  publisher delivers on. `.receive(on:)` is what makes the assumption true.
- **`@MainActor` on a type isolates its static members too.** That is why the pure
  derivation functions are explicitly `nonisolated`: without it they could not be called
  from a background scheduler, or from a synchronous test.

---

## Design system

`Core/DesignSystem` is app-specific rather than generic — it contains `CoinRow`, not
`GenericListRow`. What it does *not* contain is data-layer knowledge:

- Colours come from the asset catalog, so light and dark are defined together and no view
  hardcodes a hex value.
- Sizes, spacing, radii, type and motion are tokens in `Theme`. A raw number in a view is
  a review finding.
- Components take display models (`CoinRowModel`), never domain or persistence types.
- Presentation mappings for domain enums live here as extensions
  (`PriceDirection+Theme`), keeping SwiftUI out of the domain layer.

The in-app **Design System gallery** (Settings → Design system) renders the whole set on a
real device, at the user's real Dynamic Type size, in the real appearance. That is where
spacing and contrast problems actually surface — an Xcode preview shows one component in
isolation and hides exactly the crowding bugs that matter.

---

## State modelling

Every async surface models its states explicitly, as an enum rather than a set of booleans:

```swift
enum MarketState: Equatable {
    case loading
    case empty
    case loaded([MarketCoin])
    case error(String)
}
```

`isLoading` + `items` + `errorMessage` makes "loading with a stale error" representable.
An enum does not.

---

## Testing seams

The architecture is arranged so tests never need a running app:

| Seam | What it enables |
|---|---|
| Repository protocols in the domain layer | Fakes with no network or store |
| `Router` as plain observable state | Navigation assertions with no view |
| `AppEnvironment.preview()` | A different graph for previews and tests |
| Injectable `Locale` on formatters | Deterministic formatting in CI |
| Combine publishers as the streaming interface | Values collected and asserted |
| In-memory `ModelContainer` per test | Isolated SwiftData with no disk |

See [TESTING.md](TESTING.md).
