# Data Model

Every type that represents a coin, a price or a preference — where it lives, what it is
for, and what changes when the world does.

---

## The four kinds of model

CryptoTracker keeps wire, storage, domain and display types separate. It looks like
duplication until something changes; then it is the reason only one file moves.

```text
   JSON payload            SwiftData store           the problem            the pixels
        │                        │                        │                      │
     CoinDTO           WatchItem, HoldingRecord   Coin, Quote, Watchlist    CoinRowModel
        │                        │                        │                      │
        └──── CoinMapper ────────┴──── repositories ──────┴──── render() ────────┘
```

| Layer | Types | Mirrors | Lives as long as |
|---|---|---|---|
| Wire | `CoinDTO`, `MarketSeedDTO` | The payload, exactly | The decode call |
| Storage | `WatchItem`, `HoldingRecord` | The store's schema | Its `ModelContext` |
| Domain | `Coin`, `Quote`, `QuoteSnapshot`, `MarketCoin`, `Watchlist`, `TickHistory`, `Holding`, `PortfolioPosition`, `PortfolioValuation`, `Currency`, `SortOption`, `TickInterval`, `PriceDirection` | The problem | The app |
| Display | `CoinRowModel`, `CoinDetail`, `AllocationSlice` | The screen | One render |

The clearest single example is `CoinDTO.iconName`: the payload advertises artwork the app
does not ship, because glyphs are generated from the coin identifier. The DTO keeps the
field — a DTO's job is to describe the payload truthfully. `CoinMapper` drops it — deciding
what the app needs is the mapper's job.

---

## Domain models

### `Coin` — identity and facts that do not tick

```swift
struct Coin: Identifiable, Sendable, Equatable {
    let id: String            // "bitcoin"
    let symbol: String        // "btc", lower-cased as the payload sends it
    let name: String
    let rank: Int             // market-cap rank, 1-based
    let marketCap: Decimal
    let volume24h: Decimal
    let circulatingSupply: Decimal
    let totalSupply: Decimal
    let allTimeHigh: Decimal
    let sparkline: [Double]   // 24 seeded points over 7 days
}
```

`sparkline` is `[Double]`, not `[Decimal]`, because those numbers are only ever plotted —
never summed, compared for equality, or shown as money.

### `Quote` — one price at one moment

```swift
struct Quote: Sendable, Equatable, Identifiable {
    let coinID: String
    let price: Decimal
    let change24hPct: Double
    let updatedAt: Date
}
```

Split from `Coin` because one of them changes and the other does not. The ticker publishes
`[CoinID: Quote]` snapshots every second or two; if price lived on `Coin`, every tick would
re-send forty coins' worth of names and supply figures, and every consumer would have to
diff them to find what actually moved.

### `QuoteSnapshot` — the market, plus which way it moved

```swift
struct QuoteSnapshot: Sendable, Equatable {
    let quotes: [String: Quote]
    let directions: [String: PriceDirection]
    func advanced(to next: [String: Quote]) -> QuoteSnapshot
}
```

Direction is a fact about *two* snapshots, which is why `advanced(to:)` exists and why a
Combine `scan` calls it. Keeping the comparison in a pure function means the reactive
behaviour is testable without subscribing to anything.

### `Watchlist` — order and membership together

```swift
struct Watchlist: Sendable, Equatable {
    let coinIDs: [String]            // the user's own order
    func contains(_ coinID: String) -> Bool
}
```

Both representations, because the app needs both constantly: the Watchlist screen renders
the order, and every market row asks `contains(_:)` to decide whether its star is filled.
Rebuilding a `Set` at each call site — thirty-two times per tick — is quiet waste.

### `TickHistory` — a bounded window of prices

```swift
struct TickHistory: Sendable, Equatable {
    private(set) var points: [PricePoint]
    let capacity: Int                       // 60
    func appending(_ point: PricePoint) -> TickHistory
}
```

Bounded because an hour of one-second ticks is 3,600 points re-plotted on every tick, for a
chart 350 points wide. A value type with a pure `appending(_:)` so it can be threaded
through a Combine `scan` — and tested without one.

### Money is `Decimal`, everywhere

Binary floating point cannot represent `0.1`. A portfolio total that drifts by cents is a
bug users notice. `Decimal` is base-10 and exact for the values money takes; `doubleValue`
exists only for chart plotting, percentages and the ticker's random walk.

---

## Persistence

### Schema

```swift
@Model final class WatchItem {
    @Attribute(.unique) var coinID: String
    var addedAt: Date
    var sortIndex: Int
    var syncStateRaw: String = "pendingAdd"   // 7A
    var movedAt: Date?                        // 7A: a drag not sent yet
}

@Model final class TransactionRecord {        // 7A: the ledger
    @Attribute(.unique) var id: UUID          // made on the phone, kept by the server
    var coinID: String
    var type: String                          // BUY / SELL / TRANSFER_IN
    var amount: Decimal
    var price: Decimal
    var fee: Decimal
    var currency: String                      // USD / EUR / GBP / JPY
    var executedAt: Date
    var note: String?
    var usdRate: Decimal?                     // the server's, once synced
    var rateDay: String?
    var syncStateRaw: String
    var changedAt: Date                       // "was it edited while on its way?"
}

@Model final class FxRateRecord {             // 7A: ECB rates, by day
    @Attribute(.unique) var key: String       // "2026-12-11|EUR"
    var day: String
    var currency: String
    var rate: Decimal                         // 1 USD = rate × currency
}

@Model final class HoldingRecord { … }        // Phase 5; kept only so 7A can move its rows
```

The schema is declared once, in `PersistenceController`, and every model shares one
container.

**Phase 7A's migration is lightweight.** New models, and new properties with defaults, are
what SwiftData migrates by itself. The one real change, holdings becoming transactions, is
done in code by `LegacyHoldingsMigration` at launch: each `HoldingRecord` becomes a `BUY`
`TransactionRecord` with the same UUID, in USD (what the old app's numbers always were),
marked `pendingCreate`, and the holding is deleted, all in one save. Keeping the UUID makes
it safe to run twice, or after a crash halfway: a transaction with that id already exists.

**Sync states.** Stars: `pendingAdd`, `synced`, `pendingRemove` (hidden, removed on the
server at the next sync), plus `movedAt` for a drag. Transactions: `pendingCreate`,
`pendingUpdate`, `pendingDelete`, `synced`. A row that never reached the server is simply
deleted, never tombstoned: a tombstone would delete the account's copy at the first sign-in.

`HoldingRecord` stores `Decimal`, not `Double` — this is the number a user typed and expects
to see again exactly. It is named `HoldingRecord` because the domain owns the name
`Holding`; same split as `WatchItem` and `Watchlist`.

`WatchItem` is deliberately thin. It stores an identifier and two pieces of bookkeeping —
never a name or a price. Duplicating market data into the store would mean a watchlist that
goes stale the moment the seed changes.

`@Attribute(.unique)` is a backstop, not the logic: the repository checks before inserting,
because a constraint violation surfaces as a save failure rather than as something a caller
can reason about.

### `@Model` objects never leave the data layer

`SwiftDataWatchlistRepository` returns a `Watchlist` value. Nothing above it holds a managed
object, so nothing above it can hold a reference into a context that has gone away.

### Publishing changes

SwiftData has no publisher of its own. The repository republishes after each mutation it
performs:

```text
toggle(_:) ──▶ context.insert/delete ──▶ save() ──▶ refresh() ──▶ CurrentValueSubject
                                                                        │
                              ┌─────────────────────────────────────────┤
                              ▼                    ▼                    ▼
                        Market rows          Watchlist screen      Coin Detail
```

That is sound **because this repository is the only writer**. The store is not shared with
an app extension, a background sync, or a second context. An app with more than one writer
would have to observe the store rather than assume it, and this is the file that would
change.

### The trap that costs a day

A `ModelContext` does **not** retain its `ModelContainer`. `mainContext` is owned *by* the
container, so any type holding only the context leaves the container unreferenced; it
deallocates, the context dangles, and the next fetch traps inside SwiftData with no error
message at all.

```swift
final class SwiftDataWatchlistRepository {
    private let container: ModelContainer   // REQUIRED
    private let context: ModelContext

    init(container: ModelContainer) {
        self.container = container
        self.context = container.mainContext
    }
}
```

The app usually survives this by accident, because the composition root holds the container
in a `let`. A test that builds one as a local does not — which is why it shows up as "passes
in the app, crashes in tests". See [TESTING.md](TESTING.md).

---

## SwiftData → Core Data

SwiftData is a Swift-native layer over the same Core Data stack:

| SwiftData | Core Data |
|---|---|
| `@Model class` | `NSManagedObject` subclass + entity in the model |
| `ModelContainer` | `NSPersistentContainer` |
| `ModelContext` | `NSManagedObjectContext` |
| `@Query` | `NSFetchRequest` + `NSFetchedResultsController` |
| `FetchDescriptor` | `NSFetchRequest` |
| `#Predicate` | `NSPredicate` (compile-time checked instead of stringly typed) |
| `@Attribute(.unique)` | A unique constraint on the entity |
| `context.save()` | `context.save()` |

Because the persistence types stay behind repository protocols, porting to Core Data — for
an iOS 16 deployment target, say — means rewriting one folder rather than the app.
`WatchlistRepository` is the seam: its methods say nothing about how storage works.

---

## The seed file

`Core/Networking/Resources/coins_seed.json` — 32 coins.

```json
{
  "coins": [
    {
      "id": "bitcoin",
      "symbol": "btc",
      "name": "Bitcoin",
      "market_cap_rank": 1,
      "icon_name": "bitcoin",
      "current_price": "67240.50",
      "price_change_percentage_24h": 2.41,
      "market_cap": "1324500000000",
      "total_volume": "42180000000",
      "circulating_supply": "19710000",
      "total_supply": "21000000",
      "all_time_high": "73750.07",
      "sparkline_7d": [66299.1, 65675.2, …]
    }
  ]
}
```

**Money is transported as strings.** A JSON number is an IEEE-754 double and cannot hold
`67240.50` exactly. Coinbase and Kraken send decimal quantities as strings for the same
reason. `CoinDTO` holds `String`; `CoinMapper` parses to `Decimal` — strictly, with
`en_US_POSIX` pinned and the shape validated, because `Decimal(string:)` is both
locale-sensitive and willing to return any valid prefix.

**Keys are spelled out in `CodingKeys`.** `.convertFromSnakeCase` capitalises after digit
groups, turning `price_change_percentage_24h` into `priceChangePercentage24H` — a runtime
`keyNotFound` naming the key you thought you had.

**Sparklines are generated, not hand-written.** A seeded AR(1) walk per coin, ending exactly
at its current price and drifting in agreement with its 24h change, so the trend line in a
row never contradicts the badge beside it.

---

## Alerts are not stored on the phone (Phase 7B)

`PriceAlert` and `AppNotification` are plain value types held by `AlertsRepository` in a
`CurrentValueSubject`, never written to SwiftData. The server is the only place an alert is
watched, so a local copy would only be a chance to show something the server doesn't have.
The list is `nil` (not loaded, a spinner) until the first answer, which is not the same as `[]`
(no alerts), and it goes back to `nil` the moment the account changes.

Prices on an alert are `Decimal` and travel as the server's money text (`Ledger.text`, plain
digits, at most 20 before the point and 18 after); a percentage is a `Double` kept to 2
decimals, as the server keeps it.

## What each phase added

| Phase | Models |
|---|---|
| 1 | `PriceDirection`, `CoinRowModel` |
| 2 | `CoinDTO`, `Coin`, `Quote`, `MarketCoin`, `MarketSeed`, `Currency`, `SortOption` |
| 3 | `QuoteSnapshot`, `TickInterval` |
| 4 | `WatchItem` (`@Model`), `Watchlist`, `TickHistory`, `PricePoint`, `CoinDetail` |
| 5 | `HoldingRecord` (`@Model`), `Holding`, `PortfolioPosition`, `PortfolioValuation`, `AllocationSlice`, `SheetRoute` |
| 6 | Settings-backed preferences |
| 7B | `PriceAlert`, `AlertKind`, `AlertStatus`, `AlertDraft`, `AlertRules`, `AppNotification`, `NotificationsPage`, `StreamStatus`, `StreamBatch`, `LiveStatus`, `AlertPush`; the stream messages (`ServerMessage`, `ClientMessage`) and the alert/notification/device DTOs. No new `@Model`: alerts are online only |
| 7A | `TransactionRecord`, `FxRateRecord` (`@Model`), `SyncState`, `Transaction`, `TransactionType`, `ExchangeRates`, `DisplayCurrency`, `ChartRange`, `Ledger` (`Entry`, `Lot`, `Position`, `Oversold`), `PortfolioPosition` per coin, `ClosedPosition`, `Account`, `SessionState`, `AuthTokens`, `SyncStatus`; the API DTOs; `Holding` removed |
