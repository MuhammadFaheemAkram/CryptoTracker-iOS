# Interview Notes

Questions this codebase invites, with answers grounded in the actual code.

**Complete: all six phases.**

---

## Architecture

**Walk me through the architecture.**
Four layers with inward-pointing dependencies. Feature (SwiftUI views + `@Observable` view
models) depends on Domain. Domain is pure Swift — models, repository *protocols*, use
cases — and depends on nothing. Data implements those protocols and maps between DTOs,
`@Model` types and domain structs. Core holds cross-cutting infrastructure: design system,
navigation, networking, the price ticker, persistence. `AppEnvironment` wires it together
in one place.

The detail that keeps it honest is that the domain layer owns the repository protocols. So
even though data flows outward, the dependency arrow points inward.

**Why does the domain own the protocols instead of the data layer?**
Otherwise the domain has to import the data layer to know what it is calling, and the
dependency inverts. With the protocol in the domain, a use case depends only on a
description of what it needs; the implementation is a detail chosen at the composition
root. That is also what makes tests trivial — a fake conforms to the same protocol.

**Isn't four model types for one coin over-engineering?**
It looks that way until something changes. `CoinDTO` mirrors the JSON, `@Model` types
mirror the store, domain structs mirror the problem, and `CoinRowModel` mirrors the pixels.
When the API renames a field, one mapper changes. When SwiftData needs a migration, the
domain does not move. When a designer changes the price format, only the display model
does. The cost is a mapper function; the alternative is a change that touches everything.

**How would you swap the fake service for a real API?**
`AppEnvironment.live()` constructs `FakeMarketService`. A `URLSessionMarketService`
conforming to the same `MarketService` protocol replaces it on that one line. Nothing above
the repository changes, and the tests keep their own fake. The fake was written with that
constraint deliberately — simulated latency, an error toggle, decoding from bundled JSON —
so the shape matches a real implementation.

---

## Concurrency

**What does Swift 6 language mode actually change for you?**
Strict concurrency checking is on, so data races become compile errors instead of runtime
mysteries. Every type that crosses an isolation boundary has to be `Sendable`, and anything
touching UI state has to be main-actor isolated. The compiler checks the reasoning you
would otherwise be doing in your head.

**You disabled MainActor-by-default. Why?**
Xcode 26 defaults new projects to `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, which makes
every unannotated type implicitly main-actor. It is a reasonable default for a simple app,
but it hides the thing this project is trying to demonstrate. With `nonisolated`, isolation
has to be stated: `@MainActor` on view models and the router, `Sendable` on value types
crossing boundaries. When Phase 3 adds a timer-driven publisher, the compiler enforces that
its values reach the main actor safely — which is the whole exercise.

**Where does `@MainActor` belong, and where doesn't it?**
On UI-facing types: view models, `Router`, `AppEnvironment`. Not on pure value types or
namespaces like `MoneyFormatter` — marking those main-actor would force callers onto the
main thread for arithmetic, which is exactly backwards.

---

## SwiftUI and Observation

**`@Observable` vs `ObservableObject` — what's the practical difference?**
Granularity. Observation tracks the individual properties a view read, so a view rendering
`marketPath` does not re-render when `portfolioPath` changes. `ObservableObject` fires
`objectWillChange` for the whole object and every observer re-renders. Observation also
collapses `@Published` / `@StateObject` / `@ObservedObject` into `@State` for ownership and
`@Environment` for injection.

**How do you handle navigation, and why that way?**
A `Route` enum plus `NavigationStack(path:)`, with one `[Route]` array per tab held in an
`@Observable` `Router`. Navigation becomes inspectable data: `RouterTests` asserts on push,
pop, pop-to-root and cross-tab jumps without rendering a single view. Per-tab stacks are
what makes tab switching feel native — your place in Market survives a trip to Portfolio.

**There's a subtle SwiftUI bug you avoided in `CTButtonStyle`. What was it?**
`ButtonStyle` is not a `View`, so `@Environment` inside `makeBody` does not track changes.
Reading `\.isEnabled` there compiles and gives you the value once, then never updates —
you get a disabled button that still looks enabled. The fix is to nest a private `View`
inside `makeBody` and read the environment there.

**Why hand-draw the sparkline instead of using Swift Charts?**
Size and cost. At 46×24 points in a scrolling list, Swift Charts' axes, scales and
accessibility tree are overhead for a shape that is eight line segments. A custom `Shape`
composes much more cheaply. The full-size chart on Coin Detail does use Swift Charts,
because there the framework's machinery is what you actually want.

---

## Correctness details

**Why `Decimal` and not `Double` for prices?**
Binary floating point cannot represent `0.1`. Summing a portfolio in `Double` accumulates
error until the total is off by cents — visible to users and hard to explain. `Decimal` is
base-10 and exact for the values money takes. `Double` is used only where it belongs:
chart plotting, percentages, and the random walk in the ticker.

**Your coin avatars are coloured by identifier. What went wrong the naive way?**
Swift seeds `hashValue` randomly per process, so `hashValue % paletteCount` gives Bitcoin a
different colour on every launch. The palette uses FNV-1a instead — small, stable across
launches and platforms. There is a test pinning determinism, because it is the kind of bug
that only shows up when someone relaunches and notices.

**Your sparkline has a "flatness floor". Why?**
Normalising `min…max` to the full height is correct arithmetic and wrong information: a
stablecoin drifting by 0.004 % renders as a mountain range. Anything moving less than 0.1 %
of its own magnitude is drawn as a centred line, which is what that series actually means.
The tests cover both directions.

**Why does the percentage formatter special-case values that round away?**
`-0.001 %` renders as `-0.00%`, which reads as a loss that is not there. Rounding to the
displayed precision *before* deciding the sign turns it into `0.00%`.

---

## Testing

**What do you test, and what do you deliberately not test?**
Pure logic (formatting, rounding, direction, geometry, valuation maths), observable state
machines (the router; view-model transitions as they land), Combine pipeline behaviour, and
repositories against an in-memory store. Not SwiftUI layout — the in-app design-system
gallery is the manual check there — and not Apple's frameworks.

**How do you test a debounced Combine pipeline without making the suite slow?**
Inject the scheduler. The pipeline takes a scheduler rather than hardcoding
`RunLoop.main`, so a test can advance time past the debounce window instantly and assert
that three keystrokes produced one emission. A suite that sleeps for real time is slow and
flaky at once.

**Why is `locale` a parameter on your formatters?**
So tests are deterministic. `.autoupdatingCurrent` means output follows the machine's
region — the classic suite that passes on your Mac and fails in CI. Every formatting test
passes `Locale(identifier: "en_US")` explicitly.

**Why does `@main` check for a test bundle?**
A unit-test bundle is hosted inside the app process, so `App.init` runs before the first
test. Once SwiftData lands, an eagerly-built composition root would open the real on-disk
store in a process whose tests build their own in-memory container — which surfaces as an
unexplained SwiftData trap. The guard keeps the graph unbuilt under test.

---

## Design

**How does the design system stay a system rather than a pile of views?**
Everything visual comes from `Theme` — colour roles, a 4-point spacing scale, radii, a
Dynamic-Type-based ramp, elevation and named animations. A raw number or hex value in a
view is a review finding. Colours live in the asset catalog with explicit light and dark
values, so appearance is defined once. Components take display models, never domain or
persistence types.

**What's the design-system gallery for?**
It renders every component together on a real device, in the real appearance, at the user's
real Dynamic Type size. That is where crowding and contrast problems actually surface — an
Xcode preview shows one component in isolation and hides exactly those bugs. It found two
during Phase 1: a market row whose name column collapsed to a one-character-per-line sliver
when the price ran long, and a "flat" sparkline rendering as noise.

**How do you handle accessibility beyond adding labels?**
Direction is never colour alone — an arrow glyph and a spoken label carry it too. The type
ramp is built on text styles so everything scales, and the market row drops its decorative
sparkline above `.xLarge` rather than crushing the price. Looping animations check
`accessibilityReduceMotion` and stop.

---

## Data layer

**Why transport money as strings rather than JSON numbers?**
A JSON number is an IEEE-754 double, which cannot represent `0.1` exactly — so decoding
`67240.50` through one and converting to `Decimal` bakes in the float's error. Coinbase and
Kraken both send decimal quantities as strings for this reason. The DTO holds `String`, the
mapper parses to `Decimal`, and money never touches binary floating point.

**Talk me through a bug your tests caught that code review would have missed.**
Two, both in Phase 2. First, `JSONDecoder`'s `.convertFromSnakeCase` capitalises after
digit groups: `price_change_percentage_24h` becomes `priceChangePercentage24H` and
`sparkline_7d` becomes `sparkline7D`. Any property named the way you'd naturally write it
fails to decode, at runtime, with a `keyNotFound` pointing at the key you thought you had.
Explicit `CodingKeys` removes the category.

Second, `Decimal(string:)` accepts any valid prefix rather than returning `nil` —
`"1,234.5 USD"` parses as `1`. A price silently becoming a dollar is far worse than a
failed load, so the mapper validates the shape before parsing. It also pins `en_US_POSIX`,
because `Decimal(string:)` is locale-sensitive and would read `"67240.50"` as `6724050`
under a comma separator.

**You have four types for one coin. Justify that.**
`CoinDTO` mirrors the payload — including an `iconName` the app never uses. `Coin` and
`Quote` mirror the problem. `CoinRowModel` mirrors the pixels and carries a pre-formatted
price string. Each boundary absorbs one kind of change: a renamed JSON field touches the
mapper, a currency change touches the display mapping, and neither touches the other. The
unused `iconName` is the clearest illustration — deciding a payload field is irrelevant is
the mapper's job, not the DTO's.

**Why split `Coin` from `Quote`?**
Because one of them changes and the other does not. Phase 3's ticker publishes a
`[CoinID: Quote]` snapshot every interval; if price lived on `Coin`, every tick would
re-send forty coins' worth of names and supply figures, and every consumer would have to
diff them to find what actually moved.

**Why is `MarketRepository` in the domain layer when it's implemented in data?**
So the dependency arrow points inward. A use case depends on a description of what it
needs; which implementation satisfies it is decided once, at the composition root. It is
also what lets the 25 view-model tests run with no bundle, no JSON and no `Task.sleep`.

---

## Concurrency

**When do you reach for `async`/`await` versus Combine?**
`async`/`await` for one value: loading the seed is a call that returns or throws.
Combine for values that keep arriving: the price ticker, debounced search, and any state
derived from a stream over time. Using a publisher for a one-shot load buys nothing and
costs a subscription to manage; using `async`/`await` for a stream means writing the
buffering and cancellation yourself.

**How do you handle task cancellation?**
As a distinct case, not as an error. `.task` cancels when a view disappears, so
`Task.sleep` throws `CancellationError`. Catching it separately and returning avoids
putting an error state on a screen the user deliberately left.

**Why is `buildRows` marked `nonisolated`?**
`@MainActor` on a class isolates its static members too. Without `nonisolated`, the
function could not be called from a synchronous test, and — more importantly — could not
be called from a Combine `map` running off the main actor in Phase 3. Pure functions
should declare that they are pure.

---

## Combine

**Why `combineLatest` rather than `merge` or `zip`?**
The four inputs have different types and each represents a *current setting*, not an event.
`merge` requires one type. `zip` pairs values positionally, so one price tick would consume
one search value — type once and the market freezes until you type again.
`combineLatest` means "recompute from the current state of everything", which is exactly
what a derived list is.

**`CombineLatest4` is the widest arity. What did you do with five inputs?**
Paired the two that always travel together — the coin list and the quote stream — with an
inner `CombineLatest`, and fed that as one input to the outer operator. Five real inputs,
four slots.

**What does `scan` give you that `map` cannot?**
Memory of the previous value. Direction is a fact about two snapshots; `map` sees one at a
time. `scan` threads an accumulator through the stream and emits at every step — `reduce`
that reports as it goes. The comparison itself lives in a pure function,
`QuoteSnapshot.advanced(to:)`, so the whole behaviour is testable without subscribing to
anything.

**`debounce` or `throttle` for search?**
Debounce. It waits for a pause and emits the last value, so "b, bi, bit, bitc" costs one
derivation. Throttle emits at most once per fixed window whether or not typing stopped,
which fires a search mid-word. `removeDuplicates` after it drops the edits that end up
where they started.

**How do you test a timer-driven publisher without a slow, flaky suite?**
Don't use a timer. `PriceTicker` takes a `TickPublisherFactory`; tests inject one returning
a `PassthroughSubject` and send pulses by hand. The drift generator is injected too, so the
walk moves in a known direction. The whole ticker suite runs in milliseconds. For the parts
that genuinely are asynchronous — debounce, `receive(on:)` — every wait is bounded, so a
stalled stream fails loudly instead of hanging.

**How do you prove debounce actually coalesced?**
By counting emissions, not by checking the final value — one derivation and four produce
the same last value. `PublisherProbe` records every emission so the count can be asserted.

**What's the retain-cycle risk in a Combine view model?**
`sink { self.state = … }` stores a closure that strongly captures `self`, inside a
`Set<AnyCancellable>` that `self` owns. The cycle keeps the view model alive forever — and
with it a live subscription to a timer. `[weak self]` breaks it; the set is what cancels
everything when the object does deallocate.

**Why is every Combine surface `@MainActor`?**
Combine predates `Sendable`, so its subjects and publishers carry no concurrency
annotations. A nonisolated ticker would need `@unchecked Sendable` and a lock. Main-actor
isolation is simpler and honest — the stream exists to drive UI at a one-to-five second
cadence over a few dozen coins. Decoding and mapping, which would benefit from a background
thread, stay nonisolated behind `MarketService`.

**Is `receive(on:)` necessary if the sink already compiles?**
Yes. `sink(receiveValue:)` takes a non-`@Sendable` closure, so a closure formed in a
`@MainActor` method inherits that isolation and compiles — but the compiler cannot verify
which thread the publisher delivers on. `receive(on:)` is what makes the assumption true
rather than merely unchecked.

**You re-derive 32 rows on every tick. Isn't that wasteful?**
A filter, a sort and a format over 32 rows, once or twice a second, is microseconds. The
alternative is diffing snapshots to patch individual rows — more code, more state, more ways
to be wrong. At thousands of coins the answer changes, and the place to change it is the
one `map`.

**Tell me about a bug that only shows up after the app has been running a while.**
Two, both in the ticker. Adding each tick's drift to the running 24h percentage looks right
for a minute and then reports Bitcoin up 300 %, because a percentage of a moving base is not
additive — it is recomputed from a baseline instead. And a pure random walk has unbounded
variance, so an overnight session shows absurd prices; each tick now adds a small pull back
toward the seeded price.

---

## Persistence

**How does stored state reach a screen that's already driven by a stream?**
It becomes another input. `WatchlistRepository` exposes a publisher, and the market
pipeline's `CombineLatest3(coins, quotes, watchlist)` treats it exactly like the price
stream. Tapping a star writes to the store, the store republishes, and every derivation that
depends on watch state recomputes. Three screens stay in agreement without any of them
telling the others.

**Why not just toggle the row in place? It's faster.**
It is faster, and it is two sources of truth. The moment Coin Detail can also star a coin,
"faster" means "the market list is wrong until something reloads it". The round trip through
the store costs microseconds at this size, and it makes disagreement unrepresentable.

**SwiftData has no publisher. How did you observe it?**
The repository republishes through a `CurrentValueSubject` after each mutation it performs.
That is sound because it is the only writer — no extension, no background sync, no second
context. I wrote that assumption down in `DATA_MODEL.md`, because an app with more than one
writer would need real store observation, and that file is where the change would go.

**What's the SwiftData bug that costs a day?**
A `ModelContext` does not retain its `ModelContainer`. `mainContext` is owned by the
container, so a type holding only the context leaves the container unreferenced; it
deallocates, the context dangles, and the next fetch traps with no error message at all. It
passes in the app — the composition root holds the container — and crashes in tests, where
the container is often a local. The rule: any type storing a context stores the container
too.

**How do you test SwiftData?**
A fresh in-memory container per test, returned alongside the repository so the test holds
it. There is a case asserting two such stores cannot see each other's data, so the isolation
is verified rather than assumed.

**Why does `WatchItem` only store an identifier?**
Everything else about a coin belongs to the market catalogue. Copying the name or price into
the store gives you a watchlist that goes stale the moment the seed changes — and a
migration to write when it does.

---

## Charts

**Why Swift Charts on one screen and a hand-drawn `Path` on another?**
Size. At 46×24 points in a scrolling list, the framework's axes, scales and accessibility
tree are overhead for eight line segments. At 220 points tall they are exactly what you
want: real axis labels, an adaptive scale, and a chart VoiceOver can describe.

**Your y-axis domain is manual. Why?**
Left to itself the chart fits the data exactly, so the line touches the top and bottom edges
and a nearly-flat series renders as a full-height mess. The domain is padded 12 %, with a
minimum span for a series that barely moves — the same problem the row sparkline solves with
its flatness floor.

**Why a second `scan`?**
Different job, same reason. The first compares consecutive snapshots to derive direction;
this one accumulates one coin's prices into a bounded buffer. Both exist because the
interesting value is a function of the stream's history rather than of any single element.

**Why one accumulator instead of two subscriptions off the same publisher?**
Because `CombineLatest` would then fire twice per tick — once for the new quote, once for
the new buffer — leaving a frame where the chart is one point behind the header. A single
`scan` carrying both keeps them in step by construction.

**Why is the chart buffer bounded?**
An hour of one-second ticks is 3,600 points, re-plotted on every tick, for a chart 350
points wide. Sixty is more than the chart can distinguish and costs nothing to carry.

---

## Portfolio

**Walk me through the valuation pipeline.**
`CombineLatest4` over the coin catalogue, the live quote stream, the stored holdings and the
selected currency. Any of them changing recomputes the whole valuation through one pure
function. A tick revalues; an edit revalues; neither input knows the other exists.

**Why recompute everything instead of patching the changed position?**
Patching means the total and the rows are updated in two places, and eventually they
disagree. `PortfolioValuation` computes its totals in `init` from its positions, so a
valuation whose header contradicts its rows cannot be constructed — the classic portfolio
bug becomes unrepresentable rather than merely untested.

**How do you compute a portfolio's 24h change?**
Not by averaging the coins' percentages, which weights a $10 position like a $10,000 one.
Reconstruct the value 24 hours ago from each position's own change and compare totals.
There is a test with a $9,900 position up 10 % and a $100 position down 50 %: the naive
average says −20 %, the right answer is about +9 %.

**What happens with a zero cost basis?**
`profitPct` returns zero rather than infinity. The money figure still shows the full profit,
which is the honest number; "∞ %" is not readable and would poison every total it touched.
Same defence where a coin reported down 100 % would make the 24h divisor zero.

**Why `Decimal`, concretely?**
`0.1 + 0.2 != 0.3` in binary floating point, and a portfolio sums many such numbers until
the total is visibly wrong. "The app says $1,204.99 instead of $1,205.00" is the kind of bug
that ends trust in a finance app. There is a test multiplying 0.1 by 0.2 and expecting
exactly 0.02.

**You parse decimals two different ways. Why?**
Wire data has a fixed format, so the mapper pins `en_US_POSIX`. User input is the opposite —
a German user types `1,5` and means one and a half. Both validate the shape first, because
`Decimal(string:)` accepts a valid prefix and would turn `"1.2.3"` into `1.2`.

**Why validate in the view model and the use case?**
The view model validates for the user: Save disabled, reason shown as you type. The use case
validates for the system: it is the boundary, and a future import must not be able to write
a negative amount because it skipped the form.

**Why are sheets a separate enum from routes?**
A sheet has no stack, no back button and no per-tab history. One enum for both would force
every push-destination switch to handle cases that can never reach it. A single optional on
the router also means two sheets cannot be presented at once.

**Two purchases of the same coin: one row or two?**
Two rows — two facts, two cost bases. One donut wedge, because a chart with two Bitcoin
slices reads as a rendering bug. Rows and chart answer different questions, so they
aggregate differently.

---

## Settings, and the architecture test

**Why a settings store rather than `@AppStorage`?**
`@AppStorage` invalidates the view that declares it, which is no use to four view models and
a price ticker. A store keeps the same defaults keys and publishes changes so anything can
subscribe. It also concentrates the key strings in one file.

**How much code did adding settings take?**
One line per view model. Currency had been an input to every pricing pipeline since Phase 3;
Phase 6 only changed where that input comes from. No pipeline changed shape and no
derivation function was touched — which was the real test of whether the earlier phases drew
their seams in the right places.

**How do you guarantee a stored setting is applied on the first frame?**
Seed from `observeSettings.current` in `init`, then subscribe. Waiting for the first
published value renders one frame in the wrong currency. There is a test asserting a stored
currency is live before anything renders.

**What if `UserDefaults` holds a value your enum doesn't know?**
Fall back to the default. `UserDefaults` survives downgrades, so a value written by a newer
build is a real scenario, and crashing on launch is the worst possible answer.

**The user pauses the market, backgrounds the app, comes back. What happens?**
It stays paused. `resumeLiveUpdates()` reads the interval and does nothing when it is
`.paused`. There is a test, because "the app quietly undid my setting" is infuriating to
users and rarely checked by developers.

---

## Closing questions

**What would you change if you started again?**
Very little structurally — the phase-by-phase build meant each layer was added with a real
consumer, so nothing is speculative. The one thing I would do earlier is the design-system
gallery: it caught two layout bugs in Phase 1 that previews had hidden, and the sooner it
exists the sooner it earns that.

**What's the weakest part of the app?**
Currency conversion is cosmetic — the app holds one price series, so changing currency
changes the symbol and not the rate. It is honest given there is no FX source, but it is the
one place where the UI implies more than the data supports. It is documented as such.

**What would you do next?**
Prove the abstraction by replacing `FakeMarketService` with a real one and the ticker with a
WebSocket. The architecture assumes that is a one-line change at the composition root;
until someone does it, that is a claim rather than a fact.
