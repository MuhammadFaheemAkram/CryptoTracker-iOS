# Phase 4 — Watchlist, Coin Detail and Charts

> Commit: `feat(watchlist): add watchlist and coin detail charts`

---

## Phase Goal

Everything so far has been derived from data the app fetched. This phase adds the first
data the app *owns*: a watchlist the user builds, that survives relaunch.

That introduces a question the previous phases did not have to answer — how does stored
state reach a screen that is already being driven by a price stream? The answer here is the
same one the rest of the app uses: it becomes another input to the pipeline. Tapping a star
does not update the row. It writes to the store, the store republishes, and every derivation
that depends on watch state recomputes.

The second half of the phase is Coin Detail, where the accumulated tick history finally has
somewhere to go: a Swift Charts price chart that grows while you watch it.

---

## What Was Implemented

**Persistence** (`Core/Persistence/`)

- `WatchItem` — a `@Model` holding a coin id, a timestamp and a sort index. Nothing else.
- `PersistenceController` — one schema, in-memory support for tests, and a documented
  fallback if the on-disk store cannot be opened.

**Watchlist** (`Domain/`, `Data/`, `Feature/Watchlist/`)

- `Watchlist` — a domain value carrying both the user's order and O(1) membership.
- `WatchlistRepository` protocol; `SwiftDataWatchlistRepository` implementing it, holding
  its container alongside its context and republishing after every mutation.
- Use cases: `ObserveWatchlistUseCase`, `ToggleWatchUseCase`, `RemoveFromWatchlistUseCase`,
  `ReorderWatchlistUseCase`.
- `WatchlistViewModel` + `WatchlistView`: live rows in the user's own order, swipe to
  unwatch, drag to reorder, and the empty state Phase 1 designed.

**Market**

- The catalogue moved from `MarketViewModel` into `MarketRepository`, so Market, Watchlist
  and Coin Detail all read one copy loaded once.
- The pipeline gained a sixth input: `CombineLatest3(coins, quotes, watchlist)` feeding the
  existing `CombineLatest4`.
- The star in `CoinRow` is wired up.

**Coin Detail** (`Feature/CoinDetail/`)

- `TickHistory` — a bounded, value-type ring of `PricePoint`s.
- `CoinDetailViewModel` — a second `scan`, this one accumulating one coin's prices into the
  buffer, joined with the catalogue and watch state.
- `CoinDetailView` — live header, a segmented Live / 7D chart, market stats, star toggle.
- `PriceChartView` — Swift Charts line + gradient area, with a padded y-domain.

**Other**

- `Array.reordered(fromOffsets:toOffset:)` — SwiftUI's `onMove` semantics without importing
  SwiftUI into the data layer.

**Tests** — 43 new, 156 total across 25 suites.

**Docs** — [`DATA_MODEL.md`](DATA_MODEL.md).

---

## iOS / Swift Concepts Demonstrated

**SwiftData `@Model` and `ModelContainer`**

```swift
@Model final class WatchItem {
    @Attribute(.unique) var coinID: String
    var addedAt: Date
    var sortIndex: Int
}
```

The container is built once in `AppEnvironment`; the repository takes it by injection. Tests
build their own in-memory one per test — no disk, no shared state, no ordering between them.

**The container-retention trap**

A `ModelContext` does **not** retain its `ModelContainer`. `mainContext` is owned by the
container, so a type holding only the context leaves the container unreferenced; it
deallocates, the context dangles, and the next fetch traps inside SwiftData with no message.
Storing both is the rule:

```swift
private let container: ModelContainer   // REQUIRED
private let context: ModelContext
```

It is the classic "works in the app, crashes in tests" bug, because the app survives by
accident — the composition root holds the container.

**`#Predicate` instead of fetch-then-filter**

```swift
var descriptor = FetchDescriptor<WatchItem>(predicate: #Predicate { $0.coinID == coinID })
descriptor.fetchLimit = 1
```

Compile-time-checked, and the store can use its index rather than materialising every row.

**Swift Charts**

`LineMark` + `AreaMark` with `.monotone` interpolation, a custom `chartYScale` domain, and
styled axis marks. The y-domain is padded by hand for the same reason the row sparkline has
a flatness floor: left to itself the chart fits the data exactly, so a nearly-flat series
becomes a full-height mess and the line touches both edges.

Worth noting where Swift Charts is *not* used: the 46×24pt row sparkline is a hand-drawn
`Path`, because at that size the framework's axes, scales and accessibility tree are pure
overhead in a scrolling list.

**A second `scan`, for a different reason**

Phase 3's `scan` compares consecutive snapshots to derive direction. This one accumulates:

```swift
observeQuotes.execute()
    .scan((snapshot: QuoteSnapshot.empty, history: TickHistory(capacity: capacity))) { state, snapshot in
        guard let quote = snapshot.quotes[coinID] else { return (snapshot, state.history) }
        return (snapshot, state.history.appending(PricePoint(date: quote.updatedAt, price: quote.price)))
    }
```

Both exist because the interesting value is a function of the stream's history, not of any
one element.

**One accumulator, not two subscriptions.** Deriving the buffer in a separate chain off the
same publisher would make `CombineLatest` fire twice per tick — once for the quote, once for
the buffer — leaving a frame where the chart is one point behind the header. Carrying both
through a single `scan` keeps them in step by construction.

**Writes go through the store, not around it**

```swift
func toggleStar(_ coinID: String) {
    try toggleWatch.execute(coinID)     // store → publisher → pipeline → every row
}
```

The row does not update itself. The round trip costs microseconds and is what stops Market,
Watchlist and Coin Detail from ever disagreeing about a star — there is one source of truth
and three subscribers, not three copies.

**A Button inside a NavigationLink**

`List` gives buttons priority over the row's own tap, so the star toggles instead of
pushing. Outside a `List` this arrangement does not work and needs a different structure —
worth knowing before it bites.

---

## Data Flow

```text
  ┌───────────── the user taps a star ─────────────┐
  ▼                                                │
ToggleWatchUseCase                                 │
  │                                                │
  ▼                                                │
SwiftDataWatchlistRepository                       │
  │  insert / delete → save                        │
  ▼                                                │
CurrentValueSubject<Watchlist>                     │
  │                                                │
  ├──────────────┬───────────────┬─────────────────┘
  ▼              ▼               ▼
Market        Watchlist      Coin Detail
pipeline      pipeline        pipeline
  │              │               │
  ▼              ▼               ▼
rows redraw   list redraws   star fills
with filled                  in the toolbar
stars
```

And on Coin Detail, the chart:

```text
PriceTicker ──▶ ObserveQuotesUseCase ──▶ scan ──▶ TickHistory ──▶ PriceChartView
   tick             (direction)        (accumulate)   bounded        Swift Charts
```

---

## Important Files Added

| Path | Purpose |
|---|---|
| `Core/Persistence/Model/WatchItem.swift` | The stored watchlist entry |
| `Core/Persistence/PersistenceController.swift` | Schema and container construction |
| `Domain/Model/Watchlist.swift` | Order + membership as one value |
| `Domain/Model/TickHistory.swift` | `PricePoint` and the bounded buffer |
| `Domain/Repository/WatchlistRepository.swift` | Domain-owned contract |
| `Domain/UseCase/WatchlistUseCases.swift` | Observe / toggle / remove / reorder |
| `Domain/UseCase/ObserveCoinsUseCase.swift` | The shared catalogue |
| `Data/Repository/SwiftDataWatchlistRepository.swift` | The SwiftData implementation |
| `Core/DesignSystem/Charts/PriceChartView.swift` | Swift Charts line + area |
| `Core/Common/Extensions/Array+Reorder.swift` | `onMove` semantics, no SwiftUI import |
| `Feature/Watchlist/WatchlistViewModel.swift` | Watchlist pipeline |
| `Feature/CoinDetail/CoinDetailViewModel.swift` | Detail pipeline + tick accumulation |
| `CryptoTrackerTests/WatchlistTests.swift` | SwiftData, reordering, the watchlist screen |
| `CryptoTrackerTests/CoinDetailTests.swift` | Buffer bounds, weekly points, detail states |

---

## Important Types Added

| Type | Kind | Responsibility | Why it lives there |
|---|---|---|---|
| `WatchItem` | `@Model final class` | One starred coin on disk | Core/Persistence — never leaves the data layer |
| `Watchlist` | `struct: Sendable` | The user's list, ordered and searchable | Domain — what the app reasons about |
| `TickHistory` | `struct: Sendable` | A bounded window of prices | Domain — a value type so `scan` can thread it |
| `PricePoint` | `struct: Identifiable` | One price at one time | Domain — the chart's unit |
| `WatchlistRepository` | `@MainActor protocol` | Read as a stream, write synchronously | **Domain** — the consumer owns the contract |
| `SwiftDataWatchlistRepository` | `@MainActor final class` | The store, and the only writer to it | Data — holds container *and* context |
| `PersistenceController` | `enum` (namespace) | Schema and container construction | Core/Persistence — one place to add a model |
| `CoinDetail` | `struct: Equatable` | Everything the detail screen renders | Feature — a screen's view state |
| `ChartRange` | `enum: CaseIterable` | Live ticks or seeded week | Feature — a display choice, not a market fact |
| `PriceChartView` | `View` | The full-size chart | DesignSystem/Charts — takes points, knows no domain |

---

## Folder Structure Changes

```text
CryptoTracker/
├── Core/
│   ├── Persistence/           NEW
│   │   └── Model/             NEW  WatchItem
│   └── DesignSystem/
│       └── Charts/            NEW  PriceChartView
└── Feature/
    ├── Watchlist/                  gained a view model
    └── CoinDetail/                 gained a view model
```

---

## Interview Notes

**How does a stored value reach a screen that is already driven by a stream?**
It becomes another input. `WatchlistRepository` exposes a publisher, and the market
pipeline's `CombineLatest3(coins, quotes, watchlist)` treats it exactly like the price
stream. Tapping a star writes to the store; the store republishes; every derivation that
depends on watch state recomputes. Three screens stay in agreement without any of them
telling the others.

**Why not update the row in place — it would be faster?**
It would be faster and it would be two sources of truth. The moment Coin Detail can also
star a coin, "faster" means "the market list is now wrong until something reloads it". The
round trip through the store costs microseconds at this size.

**SwiftData has no publisher. How did you observe it?**
The repository republishes after each mutation it performs, through a
`CurrentValueSubject`. That is sound because it is the only writer — no app extension, no
background sync, no second context. I documented that assumption, because an app with more
than one writer would have to observe the store instead, and that file is where the change
would go.

**What's the SwiftData bug that costs a day?**
A `ModelContext` does not retain its `ModelContainer`. `mainContext` is owned by the
container, so a type holding only the context leaves the container unreferenced; it
deallocates and the context dangles, then traps with no error message. It passes in the app
— the composition root holds the container — and crashes in tests, where the container is
often a local. The rule is: any type storing a context stores the container too.

**Why does `WatchItem` only store an id?**
Because everything else about a coin belongs to the market catalogue. Copying the name or
price into the store would give you a watchlist that goes stale the moment the seed changes,
and a migration to write when it does.

**Why is `Watchlist` a struct with both an array and a set?**
The screen needs order; every market row needs membership. Thirty-two rows asking
`Array.contains` on every tick is O(n·m) for no reason, and building a `Set` at each call
site is the same waste spread out. One value type carries both.

**Why Swift Charts here and a hand-drawn `Path` in the row?**
Size. At 46×24 points the framework's axes, scales and accessibility tree are overhead for
eight line segments in a scrolling list. At 220 points tall it is exactly what you want:
real axis labels, an adaptive scale, and a chart VoiceOver can describe.

**Your chart's y-axis is manual. Why not let Swift Charts pick?**
Left to itself it fits the data exactly, so the line touches the top and bottom edges and a
nearly-flat series is rendered as a full-height mess. The domain is padded by 12 %, with a
minimum span for a series that barely moves — the same problem the row sparkline solves with
its flatness floor.

**Why a second `scan`?**
Different job, same reason. The first compares consecutive snapshots to derive direction;
this one accumulates one coin's prices into a bounded buffer. Both exist because the
interesting value is a function of the stream's history rather than of any single element.

**Why one accumulator instead of two subscriptions?**
Deriving the buffer separately off the same publisher makes `CombineLatest` fire twice per
tick — once for the quote, once for the buffer — so there is a frame where the chart is one
point behind the header. A single `scan` carrying both keeps them in step by construction.

---

## Learning Checklist

- ✅ SwiftData `@Model`, `ModelContainer`, `ModelContext`, `FetchDescriptor`, `#Predicate`
- ✅ Holding the container alongside the context, and why
- ✅ In-memory containers, one per test
- ✅ Keeping `@Model` objects inside the data layer
- ✅ Publishing store changes into a Combine pipeline
- ✅ Swift Charts: `LineMark`, `AreaMark`, custom scales and axis marks
- ✅ Accumulating stream history in a bounded value type via `scan`
- ✅ `List` reordering, swipe actions, and buttons inside navigation links
- ⬜ `CombineLatest(quotes, holdings)` for live valuation (Phase 5)
- ⬜ Swift Charts `SectorMark` for the allocation donut (Phase 5)
- ⬜ `@AppStorage` behind a settings store (Phase 6)

---

## Future Improvements

- **"Add to portfolio" is absent from Coin Detail.** The spec lists it; Phase 5 builds the
  sheet it opens. Shipping a disabled button now would be worse than shipping nothing.
- **The live chart starts nearly empty.** It is honest — the buffer begins when the screen
  opens — and the 7D range is one tap away, but seeding the live range from recent history
  would be friendlier.
- **The watchlist has no sort options.** It is the user's order or nothing. `addedAt` is
  stored precisely so "recently added" can be offered later.
- **No undo on unwatch.** A swipe is destructive and immediate. An undo snackbar would be
  the usual answer.
- **The store has one writer, by assumption.** Documented in `DATA_MODEL.md`. A widget or an
  app extension would need real store observation.
- **Chart interaction.** No scrubbing or tap-to-inspect. Swift Charts supports it; it is a
  screen's worth of work rather than a line's.
