# Phase 3 — Live Prices with Combine

> Commit: `feat(prices): implement live price streams with combine`

This is the phase the whole project exists for.

---

## Phase Goal

Phase 2 built a market that loads once and sits still. That was the control group. This
phase replaces one input with a stream and the screen comes alive — without the list, the
search, the sort or the view being rewritten.

The point is not "the app uses Combine". It is **where** Combine is used and where it is
not. A one-shot seed load stays `async`/`await`. A market that will not sit still is a
stream, and so is everything derived from it. Reaching for the wrong tool in either
direction is the mistake the architecture is arranged to prevent.

---

## What Was Implemented

**The ticker** (`Core/Prices/PriceTicker.swift`)

- A `CurrentValueSubject<[CoinID: Quote], Never>` driven by a run-loop timer in `.common`
  mode, so ticks keep arriving while the market list is being scrolled.
- A mean-reverting random walk whose volatility follows each coin's own 24h move.
- 24h change **recomputed** from a baseline derived at seed time, never accumulated.
- Injectable tick publisher and drift generator, so tests drive time and randomness by hand.

**The direction stream** (`Domain/Model/QuoteSnapshot.swift`,
`Domain/UseCase/ObserveQuotesUseCase.swift`)

- `scan` carries the previous snapshot forward; `QuoteSnapshot.advanced(to:)` is the pure
  comparison it calls.

**The market pipeline** (`Feature/Market/MarketViewModel.swift`)

- `CombineLatest4` over five inputs: coins, quotes-with-directions, debounced search,
  sort order and currency.
- 300 ms `debounce` + `removeDuplicates` on search.
- `derive → render` as two pure `nonisolated` functions inside one `map`.

**Lifecycle**

- `TickInterval` (fast / standard / relaxed / paused) as a domain type.
- `RootView` watches `scenePhase`; the market stops in the background and resumes on return.
- A pulsing **Live** badge, so a paused ticker and a flat market are distinguishable.

**Tests** — 34 new, 110 total across 18 suites.

**Docs** — [`COMBINE_PIPELINES.md`](COMBINE_PIPELINES.md), a marble-diagram walkthrough of
every stream in the app.

---

## What the pipeline replaced

Phase 2 derived rows from a property setter:

```swift
var searchText: String {
    get { storedSearchText }
    set { storedSearchText = newValue; rebuild() }   // Phase 2
}
```

That works for two inputs on a static list. It does not survive a third input arriving on a
timer — every input has to remember to call `rebuild()`, and the ordering between "a tick
arrived" and "the user typed" becomes something you hope about rather than something you
declare.

The pipeline deleted all of that plumbing. **`buildRows` did not change.** That is the best
evidence the derivation was factored correctly in the first place: the reactive rewrite
touched the wiring and left the logic alone.

---

## iOS / Swift Concepts Demonstrated

**`CurrentValueSubject` vs `PassthroughSubject`**
A screen appearing mid-session must not wait five seconds for its first price.
`CurrentValueSubject` replays its current value on subscription. This is also what makes
pausing free: on return, the latest snapshot replays immediately.

**`combineLatest` — and why not `merge` or `zip`**

| Operator | Behaviour | Why it is wrong here |
|---|---|---|
| `merge` | Interleaves values of one type | The inputs have four types, and each is a *current setting*, not an event |
| `zip` | Pairs the *n*th value of each | One tick would consume one search value; type once and the market freezes |
| `combineLatest` | Latest of each, whenever any changes | ✅ "Derive from the current state of everything" |

`CombineLatest4` is the widest arity Combine offers, so coins and quotes — which always
travel together — are paired first. Five real inputs, four operator slots.

**`scan` for change detection**
`scan` is `reduce` that emits at every step. The accumulator is the whole previous
snapshot, so "which way did this move?" — a fact about *two* values — becomes answerable in
a stream of one.

**`debounce` vs `throttle`**
`debounce` waits for a pause and emits the last value; `throttle` emits at most once per
window regardless. Search wants the former: a fast typist should not have a query fired
mid-word. `removeDuplicates` then drops edits that end up where they started.

**Scheduler injection**
The debounce scheduler and interval are constructor parameters. Production uses
`DispatchQueue.main` and 300 ms; tests use a window they can wait out in milliseconds. A
suite that sleeps for real debounce windows is slow *and* flaky.

**`Set<AnyCancellable>` as lifetime**
When the view model deallocates, the set empties, the subscriptions cancel and the ticker
loses its subscriber. Nothing has to remember to tear down. `sink { [weak self] … }` is weak
because the subscription is stored *on* the object it references — a strong capture is a
retain cycle that keeps a live timer alive forever.

**The Combine ↔ Observation bridge**
View models own subscriptions in a `Set<AnyCancellable>` and publish results into
`@Observable` state. Views never see a publisher. This is the honest division: Combine for
values over time, Observation for current view state.

**`receive(on:)` is not decoration**
The `sink` closure touches main-actor state. Because `sink(receiveValue:)` takes a
non-`@Sendable` closure, a closure formed in a `@MainActor` method inherits that isolation
and compiles — but the compiler cannot prove which thread the publisher delivers on.
`.receive(on:)` is what makes the assumption true rather than merely unchecked.

**Isolating Combine under Swift 6**
Combine predates `Sendable`: `CurrentValueSubject` and `AnyPublisher` carry no concurrency
annotations. Rather than wrap them in `@unchecked Sendable` boxes with a lock, the whole
streaming surface — ticker, repository, use cases — is `@MainActor`. The work that would
actually benefit from a background thread stays nonisolated behind `MarketService`.

---

## Three modelling decisions worth defending

**24h change is recomputed, not accumulated.** The obvious implementation adds each tick's
drift to the running percentage — the spec sketch does exactly that. It looks right for a
minute and then reports Bitcoin up 300 %, because a percentage of a moving base is not
additive. The ticker instead derives the implied price 24 hours ago once, at seed time:

```text
baseline  = seedPrice ÷ (1 + seedChange / 100)
change24h = (price ÷ baseline − 1) × 100
```

`change24hUsesBaseline` pins the difference: seeded at 100 with +10 %, a +10 % tick reports
21 %, not 20 %.

**The walk reverts toward its anchor.** A pure random walk has unbounded variance. Left
running overnight it puts Bitcoin at four dollars or four million. Each tick adds a small
pull back toward the seeded price.

**Volatility is per coin.** The first simulator run had USDT at $0.9972 — a stablecoin
visibly wobbling, which reads as broken to anyone who knows what a stablecoin is. Drift now
scales with each coin's own 24h move, so quiet coins stay quiet and Solana still moves.

---

## Data Flow

```text
                       ┌──────────────────────────┐
   scenePhase ────────▶│       PriceTicker        │  Timer → random walk
                       │  CurrentValueSubject     │
                       └────────────┬─────────────┘
                                    │ [CoinID: Quote]
                                    ▼
                        ObserveQuotesUseCase
                            .scan(previous)
                                    │ QuoteSnapshot (quotes + directions)
                                    ▼
 coins ──────────── CombineLatest ──┤
                                    ├── CombineLatest4 ── map ── receive(on:) ── sink
 searchText ─ debounce ─ dedupe ────┤          │                                  │
 sortOption ─ dedupe ───────────────┤   derive → render                           ▼
 currency ─── dedupe ───────────────┘                                     @Observable state
                                                                                  │
                                                                                  ▼
                                                                        SwiftUI renders rows
                                                                        FlashingPriceText pulses
```

---

## Important Files Added

| Path | Purpose |
|---|---|
| `Core/Prices/PriceTicker.swift` | The simulated market — the app's only source of live truth |
| `Domain/Model/QuoteSnapshot.swift` | Quotes plus directions; the pure `advanced(to:)` the `scan` calls |
| `Domain/Model/TickInterval.swift` | Fast / standard / relaxed / paused |
| `Domain/UseCase/ObserveQuotesUseCase.swift` | Wraps the raw stream in scan-derived directions |
| `CryptoTrackerTests/Support/AsyncTestSupport.swift` | `waitUntil`, `settle`, `PublisherProbe` |
| `CryptoTrackerTests/PriceTickerTests.swift` | Emission, walk, 24h maths, lifecycle |
| `CryptoTrackerTests/CombinePipelineTests.swift` | `scan` directions, debounce coalescing |
| `docs/COMBINE_PIPELINES.md` | Marble-diagram walkthrough of every stream |

## Important Types Added

| Type | Kind | Responsibility | Why it lives there |
|---|---|---|---|
| `PriceTicker` | `@MainActor final class` | Simulates the market and publishes snapshots | Core/Prices — infrastructure, swappable for a WebSocket |
| `QuoteSnapshot` | `struct: Sendable` | Quotes + directions, and the comparison between two ticks | Domain — direction is a market fact; the green/red mapping is not here |
| `TickInterval` | `enum: CaseIterable` | Cadence, including paused | Domain — Phase 6's setting operates on it |
| `ObserveQuotesUseCase` | `@MainActor struct` | Applies `scan` to the raw stream | Domain/UseCase — three screens need the same rule |
| `PublisherProbe` | `@MainActor final class` (tests) | Records emissions so *counts* can be asserted | Test support — the only way to prove debounce coalesced |

---

## Folder Structure Changes

```text
CryptoTracker/
└── Core/
    └── Prices/                NEW  PriceTicker
CryptoTrackerTests/
└── Support/                        AsyncTestSupport joins TestFixtures
```

---

## Interview Notes

**When do you reach for Combine over `async`/`await`?**
When the value keeps arriving. Loading the seed is one value that can fail — `async`
throws. Prices, debounced search, and everything derived from them are values over time —
Combine. Using a publisher for a one-shot load buys nothing and costs a subscription to
manage; using `async` for a stream means writing the buffering and cancellation yourself.

**Why `combineLatest` rather than `merge` or `zip`?**
The four inputs have different types and each represents a *current setting*, not an event.
`merge` requires one type. `zip` pairs values positionally, so one tick would consume one
search value — type once and the market would freeze until you typed again.
`combineLatest` means "recompute from the current state of everything", which is the
semantics of a derived list.

**What does `scan` give you that `map` cannot?**
Memory of the previous value. Direction is a fact about two snapshots; `map` sees one at a
time. `scan` threads an accumulator through the stream and emits at every step — `reduce`
that reports as it goes.

**How do you test a debounced pipeline without making the suite slow?**
Inject the scheduler and the interval. Production uses `DispatchQueue.main` and 300 ms;
tests use a window they can wait out. `PublisherProbe` records every emission so the *count*
can be asserted — which is the only way to prove three keystrokes produced one derivation.

**How do you test a timer-driven publisher?**
Don't use a timer. `PriceTicker` takes a `TickPublisherFactory`; tests inject one returning
a `PassthroughSubject` and send pulses by hand. The whole ticker suite runs in milliseconds
and never flakes.

**What's the retain-cycle risk in a Combine view model?**
`sink { self.state = … }` stores a closure that strongly captures `self`, in a
`Set<AnyCancellable>` that `self` owns. The cycle keeps the view model alive forever — and
with it a live subscription to a timer. `[weak self]` breaks it, and the set is what
cancels everything when the object does go away.

**Why is every Combine surface `@MainActor`?**
Combine predates `Sendable`, so its subjects and publishers carry no concurrency
annotations. A nonisolated ticker would need `@unchecked Sendable` and a lock. Main-actor
isolation is simpler and truthful — this stream exists to drive UI at a one-to-five second
cadence over a few dozen coins. The decoding and mapping that would benefit from a
background thread stay nonisolated behind `MarketService`.

**Your rows re-derive on every tick. Isn't that wasteful?**
Thirty-two rows, a filter, a sort and a format, once or twice a second — microseconds. The
alternative is diffing snapshots to patch individual rows, which is more code, more state
and more ways to be wrong. If the market were thousands of coins the answer would change,
and the place to change it is the one `map`.

---

## Learning Checklist

- ✅ `CurrentValueSubject` for replay-on-subscribe streams
- ✅ `combineLatest` for multi-input derivation, and why not `merge` / `zip`
- ✅ `scan` for change detection against the previous value
- ✅ `debounce` + `removeDuplicates`, and why not `throttle`
- ✅ Scheduler and clock injection for deterministic stream tests
- ✅ `Set<AnyCancellable>` as subscription lifetime; `[weak self]` in sinks
- ✅ Bridging Combine into `@Observable` view state
- ✅ `receive(on:)` and what the compiler can and cannot verify
- ✅ Isolating Combine under Swift 6 strict concurrency
- ✅ Driving a stream from `scenePhase`
- ⬜ SwiftData `@Model` and observing a store as a stream (Phase 4)
- ⬜ Swift Charts from an accumulated tick buffer (Phase 4)
- ⬜ `CombineLatest(quotes, holdings)` for live valuation (Phase 5)

---

## Future Improvements

- **The sparkline is still the seed's 7-day series.** It does not move with the ticker.
  Phase 4 accumulates real ticks into a bounded buffer for the coin-detail chart; the row
  sparkline could follow.
- **Reordering is unanimated.** Sorting by price or 24h change with a live market makes rows
  swap places instantly. Animating the moves would look better; done naively across 32 rows
  it also janks, so it needs measuring rather than guessing.
- **A failed refresh is silent.** It now keeps the live list instead of blanking it, which
  is right, but the user is told nothing. A `.stale` state with a banner is the full answer.
- **Currency is fixed to USD.** The pipeline treats it as a live input and
  `currencyRederives` proves it works; Phase 6 supplies the picker.
- **The interval is fixed to `.standard`.** `TickInterval` and
  `AppEnvironment.setTickInterval(_:)` exist and are tested; Phase 6 exposes them.
- **One shared ticker, one subscription per screen.** Fine at this size. If many screens
  subscribed at once, a `share()` or `multicast` upstream would avoid duplicating the scan.
