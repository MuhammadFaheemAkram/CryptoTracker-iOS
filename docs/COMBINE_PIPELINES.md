# Combine Pipelines

Every reactive stream in CryptoTracker, what flows through it, and why it is a stream at
all.

The rule the whole app follows: **Combine for values that keep arriving, `async`/`await`
for values that arrive once.** Loading the market seed is a call that returns or throws —
that is `async`. A market that will not sit still is a stream — that is Combine.

---

## Contents

1. [The price ticker](#1-the-price-ticker) — the source
2. [Direction via `scan`](#2-direction-via-scan) — comparing each tick with the last
3. [The market derivation](#3-the-market-derivation) — `CombineLatest4` over six inputs
4. [Search debounce](#4-search-debounce) — coalescing keystrokes
4b. [The chart buffer](#4b-the-chart-buffer--scan-again-accumulating) — `scan` accumulating
5. [The price flash](#5-the-price-flash) — where the stream becomes pixels
6. [Combine ↔ Observation](#6-combine--observation) — the bridge
7. [Isolation and Swift 6](#7-isolation-and-swift-6) — why this is all `@MainActor`
8. [Testing streams](#8-testing-streams)
9. [The portfolio valuation](#9-the-portfolio-valuation) — a stream joined to a store

---

## 1. The price ticker

`Core/Prices/PriceTicker.swift`

The single source of live truth. There is no second place a price can change.

```text
Timer.publish(every:on:in:.common)
        │
        │  tick        tick        tick
        ▼               ▼           ▼
    ┌───────────────────────────────────────┐
    │  random walk + mean reversion         │   per coin
    │  24h % recomputed from the baseline   │
    └───────────────────────────────────────┘
        │
        ▼
CurrentValueSubject<[CoinID: Quote], Never>
        │
   ─────┴──[snapshot]──[snapshot]──[snapshot]──▶
        ▲
        └── a new subscriber gets the current snapshot *immediately*
```

**Why `CurrentValueSubject` and not `PassthroughSubject`.** A screen that appears
mid-session must not wait up to five seconds for its first price. `CurrentValueSubject`
replays its current value on subscription; a `PassthroughSubject` would leave Coin Detail
blank until the next tick.

**Why `.common` run-loop mode.** In `.default` mode a run-loop timer stops firing while the
user drags a scroll view. A market that freezes whenever you scroll it is exactly the bug
this mode exists to prevent.

**Two details that make the simulation hold up:**

- *Mean reversion.* A pure random walk has unbounded variance. Left running overnight it
  puts Bitcoin at four dollars or four million. Each tick adds a small pull back toward the
  seeded price, so the walk wanders around a plausible number.
- *The 24h figure is recomputed, never accumulated.* The obvious implementation adds each
  tick's drift to the running percentage. It looks right for a minute and then reports
  Bitcoin up 300 %, because a percentage of a moving base is not additive. Instead the
  ticker derives the implied price 24 hours ago once, from the seed's own change value:

  ```text
  baseline = seedPrice ÷ (1 + seedChange / 100)
  change24h = (price ÷ baseline − 1) × 100
  ```

**Lifecycle.** `RootView` watches `scenePhase` and calls `stop()` on background,
`start()` on active. A timer that keeps firing behind a locked screen spends battery
computing prices nobody can see, and nothing is lost by stopping — the subject replays the
latest snapshot the moment the user returns.

---

## 2. Direction via `scan`

`Domain/UseCase/ObserveQuotesUseCase.swift` · `Domain/Model/QuoteSnapshot.swift`

"Which way did this price move?" is a fact about **two** snapshots, not one. A raw
`[CoinID: Quote]` cannot answer it. `scan` is the operator that carries the previous value
forward:

```text
ticker.quotes   ──[BTC 67240]──[BTC 67290]──[BTC 67260]──[SOL joins]──▶
                       │             │            │            │
                     scan          scan         scan         scan
                (prev: —)     (prev: 67240) (prev: 67290) (prev: 67260)
                       │             │            │            │
                       ▼             ▼            ▼            ▼
QuoteSnapshot   ──[BTC .flat]──[BTC .up  ]──[BTC .down]──[SOL .flat]──▶
```

```swift
repository.quotes
    .scan(QuoteSnapshot.empty) { previous, next in
        previous.advanced(to: next)
    }
```

`scan` is `reduce` that emits at every step instead of only at the end. The accumulator
here is the whole previous snapshot, so the comparison has everything it needs.

**The comparison lives in a pure function**, `QuoteSnapshot.advanced(to:)`, not inside the
operator closure. That is what lets the entire behaviour be tested without subscribing to
anything — `QuoteSnapshotTests` never touches Combine.

**A coin appearing for the first time is `.flat`, not `.up`.** There is no previous price
for it to have risen from, and flashing every row green on the first tick is a lie users
notice immediately.

**Why the use case and not the view model.** Market, Watchlist and Coin Detail all flash on
the same rule. Deriving it once, upstream, means one place defines "moved up" and one
subscription's worth of work no matter how many screens are open.

---

## 3. The market derivation

`Feature/Market/MarketViewModel.swift`

The rows on screen are a derivation of **six** inputs. Nothing appends to or filters a
stored array; when any input changes, the list is recomputed from scratch.

```text
 coins ────────────────────┐
 (loaded once)             │
                           ├── CombineLatest3 ─┐
 ticker.quotes ─ scan ─────┤                   │
 (every tick)              │                   │
                           │                   │
 watchlist (SwiftData) ────┘                   │
 (every star)                                  │
                                               ├── CombineLatest4 ── map ── receive(on:) ── sink
 searchText ─ debounce(300ms) ─ removeDup ─────┤          │                                  │
                                               │     derive → render                         ▼
 sortOption ─ removeDuplicates ────────────────┤          │                             state = …
                                               │          │
 currency ─── removeDuplicates ────────────────┘          │
                                                          ▼
                                            buildRows(coins, quotes, directions,
                                                      watchlist, query, sort)  ← pure, nonisolated
                                            render(rows, currency)             ← pure, nonisolated
```

```swift
let market = Publishers.CombineLatest3(
    observeCoins.execute(),
    observeQuotes.execute(),
    observeWatchlist.execute()
)

let query = searchSubject
    .debounce(for: debounceInterval, scheduler: scheduler)
    .removeDuplicates()

Publishers.CombineLatest4(market, query, sortSubject.removeDuplicates(), currencySubject.removeDuplicates())
    .map { market, query, sort, currency -> MarketState in
        let (coins, snapshot, watchlist) = market
        let rows = Self.buildRows(coins: coins, quotes: snapshot.quotes,
                                  directions: snapshot.directions, watchlist: watchlist,
                                  query: query, sort: sort)
        return rows.isEmpty ? .empty : .loaded(Self.render(rows, currency: currency))
    }
    .receive(on: scheduler)
    .sink { [weak self] state in self?.state = state }
    .store(in: &cancellables)
```

**Why `CombineLatest` and not `merge` or `zip`.**

| Operator | Behaviour | Why it is wrong here |
|---|---|---|
| `merge` | Interleaves values of the same type | The inputs have four different types, and each is a *current setting*, not an event |
| `zip` | Pairs the *n*th value of each | One tick would consume one search value; type once and the market freezes until you type again |
| `combineLatest` | Emits the latest of each whenever any changes | ✅ Exactly the semantics of "derive from the current state of everything" |

**Why the inputs are nested.** `CombineLatest4` is the widest arity Combine provides.
Grouping the three that describe *the market itself* — the catalogue, the live prices and
which coins are starred — keeps the outer operator at four while feeding it six real inputs.

**A stored value is just another input.** The watchlist comes from SwiftData, not from a
timer, and the pipeline cannot tell the difference. Tapping a star writes to the store; the
store republishes; every row re-derives with its new `isWatched`. Nothing updates a row in
place, which is why Market, Watchlist and Coin Detail can never disagree about a star.

**Why `removeDuplicates` on sort and currency.** SwiftUI can write the same value to a
binding more than once. Without it, re-selecting the sort order you are already on would
re-derive and re-render 32 rows for nothing.

**What Phase 2 looked like.** The same `buildRows` function, called from a property setter:

```swift
var searchText: String {
    get { storedSearchText }
    set { storedSearchText = newValue; rebuild() }   // Phase 2
}
```

That works for two inputs on a static list. It does not survive a third input arriving on a
timer: every input would need to know to call `rebuild()`, and ordering bugs follow. The
pipeline deleted the plumbing and left the derivation function untouched — which is the
best evidence that the derivation was factored correctly in the first place.

---

## 4. Search debounce

```text
keystrokes   ──b──bi─bit─bitc──────────────────────▶
                                 │ 300 ms of quiet
                                 ▼
debounced    ─────────────────[bitc]────────────────▶     one derivation, not four
```

```swift
searchSubject
    .debounce(for: .milliseconds(300), scheduler: scheduler)
    .removeDuplicates()
```

`debounce` waits for a pause: it emits only the most recent value once the stream has been
quiet for the interval. Typing "bitc" costs one derivation instead of four.

`removeDuplicates` then drops the edits that survive debouncing but change nothing — typing
a character and deleting it again produces the same query, and re-filtering 32 rows to
reach an identical answer is pure waste.

The scheduler and the interval are **injected**, which is what makes this testable at all:
production uses `DispatchQueue.main` and 300 ms, and tests use a window they can wait out in
milliseconds. A suite that sleeps for real debounce windows is slow *and* flaky.

> `throttle` is the operator people reach for by mistake here. It emits the first (or
> latest) value in each fixed window regardless of whether typing stopped, so a fast typist
> gets a search fired mid-word. Debounce is "wait for a pause"; throttle is "at most this
> often".

---

## 4b. The chart buffer — `scan` again, accumulating

`Feature/CoinDetail/CoinDetailViewModel.swift`

The second `scan` in the app, for a different reason. The first compares consecutive
snapshots; this one **accumulates** one coin's prices into a bounded buffer:

```text
quotes  ──[snapshot]──[snapshot]──[snapshot]──[snapshot]──▶
              │            │           │           │
            scan         scan        scan        scan
              ▼            ▼           ▼           ▼
          [1 point]   [2 points]  [3 points]  [4 points]     the chart grows as you watch
```

```swift
observeQuotes.execute()
    .scan((snapshot: QuoteSnapshot.empty, history: TickHistory(capacity: capacity))) { state, snapshot in
        guard let quote = snapshot.quotes[coinID] else { return (snapshot, state.history) }
        let point = PricePoint(date: quote.updatedAt, price: quote.price)
        return (snapshot, state.history.appending(point))
    }
```

**One accumulator, not two subscriptions.** Deriving the buffer in a separate chain off the
same publisher would make `CombineLatest` fire twice per tick — once for the new quote, once
for the new buffer — leaving a frame where the chart is one point behind the header.
Carrying both through a single accumulator keeps them in step by construction.

**Bounded, because sessions are long.** An hour of one-second ticks is 3,600 points,
re-plotted on every tick, for a chart 350 points wide. `TickHistory` holds sixty.

**The state is a value type.** `TickHistory.appending(_:)` returns a new history rather than
mutating one, which is what lets it be threaded through `scan` at all — and what lets
`TickHistoryTests` pin its whole contract without a stream, a chart or a clock.

---

## 5. The price flash

`Core/DesignSystem/Components/FlashingPriceText.swift`

The stream ends in pixels. The pipeline decides *what* changed and in which direction; the
view decides how that reads.

```text
MarketState.loaded([CoinRowModel])
        │  each row carries priceText + direction
        ▼
FlashingPriceText
        │
        ├── .contentTransition(.numericText())   digits roll rather than swap
        └── onChange(of: text) ─▶ flash = direction ─▶ task: sleep 0.5 s ─▶ flash = nil
                                        │
                                        ▼
                              green / red wash behind the digits
```

The flash state lives in the component, not in the view model. A list of forty rows would
otherwise push forty pieces of transient animation state up into state that also drives
sorting and filtering.

A change is identified by a **monotonic token**, not by the direction alone: two consecutive
upticks must restart the flash, and comparing `.up` to `.up` would not.

---

## 6. Combine ↔ Observation

The honest division of labour, and the reason the app uses both:

```text
Combine                          │  Observation
─────────────────────────────────┼────────────────────────────────
values over time                 │  current view state
publishers, operators, cancellables │  @Observable, @State, @Environment
lives inside the view model      │  crosses into SwiftUI
```

View models own their subscriptions in a `Set<AnyCancellable>` and publish results into
`@Observable` properties that SwiftUI renders. **Views never see a publisher.**

```swift
@MainActor @Observable final class MarketViewModel {
    private(set) var state: MarketState = .loading      // Observation renders this
    private var cancellables = Set<AnyCancellable>()    // Combine feeds it
}
```

The `Set<AnyCancellable>` is the lifetime: when the view model deallocates, the set empties,
the subscriptions cancel, and the ticker loses its subscriber. Nothing has to remember to
tear down.

`sink { [weak self] … }` uses a weak capture because the subscription is stored *on* the
object it references. A strong capture makes a retain cycle that keeps the view model — and
its subscription to a live timer — alive forever.

---

## 7. Isolation and Swift 6

Every Combine surface in this app is `@MainActor`. That is a decision, not an accident.

Combine predates `Sendable`. `CurrentValueSubject`, `AnyPublisher` and `AnyCancellable`
carry no concurrency annotations, so a nonisolated ticker would need `@unchecked Sendable`
and a lock around its state. Isolating the whole stream to the main actor is simpler and
truthful: this publisher exists to drive UI at a one-to-five second cadence over a few dozen
coins, which is nothing. The work that would actually benefit from a background thread —
decoding and mapping the seed — stays nonisolated behind `MarketService`.

**`receive(on:)` is not optional.** The `sink` closure touches main-actor state. Because
`sink(receiveValue:)` takes a non-`@Sendable` closure, a closure formed inside a
`@MainActor` method inherits that isolation and compiles — but the compiler cannot prove
which thread the publisher actually delivers on. `.receive(on:)` is what makes the
assumption true rather than merely unchecked.

**Pure functions are `nonisolated`.** `buildRows`, `render`, `matches` and `sorted` are
static, pure and explicitly nonisolated. `@MainActor` on a class isolates its static members
too, which would make them uncallable from a background scheduler — and from a synchronous
test. Marking them nonisolated says they depend on nothing but their arguments.

---

## 8. Testing streams

| What | How | Where |
|---|---|---|
| Ticker emissions | Inject the tick publisher; a `PassthroughSubject` plays the clock | `PriceTickerTests` |
| The random walk | Inject the drift generator; return a fixed number instead of `Double.random` | `PriceTickerTests` |
| `scan` directions | Call `QuoteSnapshot.advanced(to:)` directly — no subscription at all | `QuoteSnapshotTests` |
| Debounce coalescing | `PublisherProbe` records every emission, so the *count* can be asserted | `SearchDebounceTests` |
| Whole-pipeline behaviour | `StubMarketRepository.emit(_:)` stands in for a tick | `MarketViewModelTests` |
| The chart buffer | Call `TickHistory.appending(_:)` directly — no stream needed | `TickHistoryTests` |
| A store feeding a pipeline | A real in-memory SwiftData container, one per test | `WatchlistViewModelTests` |
| Valuation arithmetic | Call the pure `value(coins:snapshot:holdings:)` directly | `PortfolioValuationTests` |

Two rules the suite follows:

**Nothing waits on a real timer.** `PriceTicker` takes a `TickPublisherFactory`, so tests
send pulses by hand and the whole suite runs in milliseconds.

**Every wait is bounded.** An unbounded `await` on a stream that never fires turns a bug
into a hung suite with no output, which costs far more to diagnose than a failed assertion.
`waitUntil(timeout:)` returns `false` on timeout so the assertion fails loudly instead.

```swift
#expect(await waitUntil { model.state.rows.first?.direction == .down })
```

---

## 9. The portfolio valuation

`Feature/Portfolio/PortfolioViewModel.swift`

The pipeline the rest of the app was building toward: a stream that never stops joined to
state the user owns.

```text
coins ────────────────────┐
                          │
ticker.quotes ─ scan ─────┤
                          ├── CombineLatest4 ── map ── receive(on:) ── sink
holdings (SwiftData) ─────┤          │                                  │
                          │   PortfolioViewModel.value(…)               ▼
currency ─────────────────┘          │                          PortfolioValuation
                                     ▼                         totals computed in init
                            positions, sorted by value
```

```swift
Publishers.CombineLatest4(
    observeCoins.execute(),
    observeQuotes.execute(),
    observeHoldings.execute(),
    currencySubject.removeDuplicates()
)
.map { coins, snapshot, holdings, _ in
    let valuation = Self.value(coins: coins, snapshot: snapshot, holdings: holdings)
    return valuation.isEmpty ? .empty : .loaded(valuation)
}
```

**Four sources, four cadences, one treatment.** The catalogue loads once, prices arrive on a
timer, holdings change when the user edits one, and currency changes when they pick another.
The pipeline cannot tell them apart, which is exactly why adding holdings in Phase 5 needed
no new machinery — the watchlist had already proved a store is just another publisher.

**Recompute, do not patch.** Every tick rebuilds every position. Patching only the changed
one means the total and the rows are updated in two places, and eventually they disagree —
the classic portfolio bug. `PortfolioValuation` computes its totals in `init` from the
positions it was handed, so a valuation whose header contradicts its rows cannot be
constructed.

**The maths is a pure function.** `PortfolioViewModel.value(coins:snapshot:holdings:)` is
`nonisolated static`, so `PortfolioValuationTests` exercises the arithmetic — zero cost
bases, weighted 24h change, a coin reported down 100 % — with no store, no stream and no
clock anywhere in sight.

---

## Coming in Phase 6

Currency and tick interval move from view-model subjects to a `SettingsStore`. Both are
already inputs to these pipelines, so the change is a different publisher feeding the same
operators — which is the test of whether the seams were drawn in the right places.
