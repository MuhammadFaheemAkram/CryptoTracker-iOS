# Learning Notes

Every iOS and Swift concept CryptoTracker demonstrates, with the reason it is here rather
than just the fact that it is.

**Complete: all six phases.**

---

## Observation (`@Observable`)

```swift
@MainActor @Observable final class Router {
    var selectedTab: AppTab = .market
    var marketPath: [Route] = []
    var portfolioPath: [Route] = []
}
```

The macro rewrites stored properties so SwiftUI can track *which* ones a view actually
read. A view rendering the Market stack reads `marketPath`; changing `portfolioPath` does
not re-render it.

Compare with `ObservableObject`: `objectWillChange` fires once for the whole object, so
every observer re-renders regardless of what changed. Observation also removes the
`@Published` / `@StateObject` / `@ObservedObject` decision tree — you use `@State` for
ownership and `@Environment` for injection, and that is the whole API.

**Watch out for:** `@Observable` classes are reference types held in `@State`. Assigning a
brand-new instance replaces the object; mutating a property updates observers. Those are
different things.

---

## Dependency injection with `@Environment`

```swift
RootView()
    .environment(environment)
    .environment(environment.router)
```

```swift
struct MarketView: View {
    @Environment(Router.self) private var router
}
```

One composition root builds the graph; the view tree reads it. No singletons, and a
preview can inject a different graph:

```swift
#Preview {
    MarketView().environment(AppEnvironment.preview().router)
}
```

**Watch out for:** `@Environment(Type.self)` traps at runtime if nothing injected that
type. That is usually the right trade — a missing dependency should fail loudly — but it
means every preview needs the injection too.

---

## Swift 6 concurrency

The project sets `SWIFT_DEFAULT_ACTOR_ISOLATION = nonisolated`, opting out of Xcode 26's
MainActor-by-default. Isolation then has to be stated:

```swift
@MainActor @Observable final class Router { }          // UI state
struct Quote: Sendable, Equatable { }                  // crosses boundaries
enum MoneyFormatter { static func price(…) -> String } // pure, nonisolated
```

- **`@MainActor`** guarantees a type's members only run on the main thread. The compiler
  enforces it instead of a comment.
- **`Sendable`** means a value is safe to hand across isolation domains. Structs of
  `Sendable` members get it for free.
- **Strict concurrency** turns data races from a runtime mystery into a compile error.

The payoff lands in Phase 3, when a timer-driven publisher produces values off the main
actor that have to reach the UI safely.

---

## Type-safe navigation

```swift
enum Route: Hashable, Sendable {
    case coinDetail(id: String)
    case designSystem
}

NavigationStack(path: router.path(for: tab)) {
    root(for: tab)
        .navigationDestination(for: Route.self, destination: destination)
}
```

The stack is an array of values, which buys three things: it is unit-testable without
rendering; any layer can push a destination without knowing which view renders it; and a
deep link is "append to an array" rather than a view-hierarchy problem.

**Per-tab stacks** matter for feel. Drill into a coin in Market, switch to Portfolio, come
back — you are still on that coin. One shared path would flatten all four histories.

---

## `Decimal` for money

```swift
let price: Decimal = Decimal(string: "67240.50")!
```

`Double` is binary floating point and cannot represent `0.1` exactly. Summing a portfolio
in `Double` accumulates error until totals are off by cents — visible, and the kind of bug
users report. `Decimal` is base-10 and exact for the values money takes.

`doubleValue` exists for the places that genuinely need a `Double`: chart plotting,
percentage arithmetic, and the random walk in the ticker.

**Watch out for:** `Decimal(0.1)` from a `Double` literal carries the float's error in.
Prefer `Decimal(string:)` or integer-based initialisers.

---

## `FormatStyle` instead of `NumberFormatter`

```swift
value.formatted(.currency(code: code).precision(.fractionLength(2)).locale(locale))
```

Format styles are value types — no shared mutable formatter to protect under strict
concurrency, and no cache to invalidate. Making `locale` a parameter is what makes the
formatting tests deterministic instead of dependent on the CI machine's region.

Crypto forces a wrinkle: `$67,240.50` needs two decimals, `$0.000024` needs six.
`MoneyFormatter.fractionDigits(for:)` picks from magnitude so that rule lives in one place
rather than in every view.

---

## SwiftUI composition patterns

**`ButtonStyle` over a wrapper view.** A style composes with any `Button` and owns the
pressed state:

```swift
Button("Add to portfolio") { }.buttonStyle(.ct(.primary, fillsWidth: true))
```

The catch: `@Environment` only tracks changes inside a real `View`. Reading `\.isEnabled`
directly in `makeBody` compiles, returns the value once, and never updates — a disabled
button that still looks enabled. `CTButtonStyle` nests a private `View` to fix it.

**`ViewModifier` over a wrapper view** for surfaces. `ctCard()` adds padding, background,
border and shadow without introducing a layout container that would disturb the content's
own sizing.

**Custom `Shape`** for the sparkline. At 46×24 points, Swift Charts' axes, scales and
accessibility tree are pure overhead in a scrolling list. A `Path` composes far more
cheaply. The full-size chart on Coin Detail *does* use Swift Charts, where that machinery
earns its keep.

**`.contentTransition(.numericText())`** rolls digits over instead of swapping them —
which is what makes a ticking price feel live rather than twitchy.

---

## Accessibility as a design constraint

- **Never colour alone.** Direction carries an arrow glyph and a spoken label ("up 2.41
  percent") alongside green or red.
- **Dynamic Type from the start.** The type ramp is built on text styles, so everything
  scales. `CoinRow` drops its sparkline above `.xLarge` rather than crushing the price.
- **Reduce Motion.** The shimmer and spinner check `accessibilityReduceMotion` and stop —
  a looping animation with no end state is precisely what that setting exists to suppress.
- **Combine children thoughtfully.** A market row reads as one element with a full
  sentence, while its star button stays separately reachable.

---

## Stable hashing

```swift
private static func fnv1a(_ string: String) -> UInt32 {
    var hash: UInt32 = 2_166_136_261
    for byte in string.utf8 {
        hash ^= UInt32(byte)
        hash = hash &* 16_777_619
    }
    return hash
}
```

Swift seeds `hashValue` randomly *per process*, so a palette keyed on it would give
Bitcoin a different colour on every launch. Any hash that must be stable across launches —
colour assignment, bucketing, cache keys — needs an explicit algorithm. There is a test
pinning this.

---

## Swift Testing

```swift
@Suite("Router", .serialized)
@MainActor
struct RouterTests {
    @Test("Re-selecting the current tab pops it to root")
    func reselectPopsToRoot() { … }
}
```

- `#expect` for assertions, `#require` when the test cannot continue.
- `arguments:` for parameterised cases instead of five near-identical tests.
- `.serialized` on suites driving `@MainActor` types — Swift Testing runs in parallel by
  default.
- Descriptive test names in the `@Test` string; failures then read as sentences.

---

## `async`/`await`, and when *not* to use it

```swift
func coins() async throws -> [CoinDTO] {
    try await Task.sleep(for: latency)
    if shouldThrowError { throw AppError.network }
    return try Self.decode(resourceName, from: bundle)
}
```

One value, one call, `throws` for failure. No publisher, no subscription, no cancellable —
because loading the seed is not a stream. The judgement is the point: Combine is for values
that keep arriving, `async`/`await` for values that arrive once.

**Cancellation is not failure.** `.task` cancels when a view disappears, so `Task.sleep`
throws `CancellationError`. Lumping it in with real errors puts an error state on a screen
the user deliberately left:

```swift
} catch is CancellationError {
    return                      // deliberate; leave the state alone
} catch {
    state = .error(...)
}
```

---

## `Codable`, and the snake-case trap

`JSONDecoder.keyDecodingStrategy = .convertFromSnakeCase` capitalises each
underscore-separated component — including ones that start with digits:

| JSON key | What the strategy produces | What you'd write in Swift |
|---|---|---|
| `price_change_percentage_24h` | `priceChangePercentage24H` | `priceChangePercentage24h` |
| `sparkline_7d` | `sparkline7D` | `sparkline7d` |

The mismatch is invisible at compile time and surfaces as a runtime `keyNotFound` naming
the key you thought you had. `CoinDTO` spells its keys out instead, and a test pins each
one.

---

## Strict `Decimal` parsing

Two traps in one initialiser:

```swift
Decimal(string: "67240.50")                 // 6724050 under a comma-separator locale
Decimal(string: "1,234.5 USD")              // 1 — any valid prefix, never nil
```

It is locale-sensitive *and* prefix-tolerant. A price quietly becoming a dollar is worse
than a failed load, so `CoinMapper` validates the shape — optional sign, ASCII digits, at
most one decimal point — then parses with `en_US_POSIX` pinned.

This is why money is transported as strings in the first place: a JSON number is an
IEEE-754 double, so `67240.50` cannot round-trip through one intact. Coinbase and Kraken
send decimal quantities as strings for the same reason.

---

## Isolation on static members

```swift
@MainActor @Observable final class MarketViewModel {
    nonisolated static func buildRows(...) -> [MarketCoin]
}
```

`@MainActor` on a type isolates its **static** members too. Without `nonisolated`,
`buildRows` cannot be called from a synchronous test — or, more importantly, from a Combine
`map` running off the main actor in Phase 3. Pure functions should say so.

---

## Deriving state instead of mutating it

The market rows are always a function of `(coins, quotes, query, sort)`. Nothing filters or
appends to a stored array:

```swift
var searchText: String {
    get { storedSearchText }
    set { storedSearchText = newValue; rebuild() }
}
```

A computed property with a side effect, because `@Observable` does not support `didSet` on
its tracked storage. Phase 3 replaces the setter body with a `send` into a Combine subject
and gains debouncing for free — the derivation function itself does not change.

---

## Searching, sorting and equality

Three different jobs, three different APIs:

| Job | API | Why |
|---|---|---|
| Search | `localizedStandardContains` | Case- and diacritic-insensitive containment |
| Sort | `localizedStandardCompare` | Natural, locale-aware ordering |
| Equality | `compare(_:options:range:locale:)` | `localizedStandardCompare` applies forced ordering, so strings differing only in case never return `.orderedSame` |

Also: `sorted(by:)` is **not stable** in Swift. Two coins at the same price could swap
places between renders, which reads as a bug and — once prices tick — makes rows jump.
Every sort here falls back to rank.

---

## Combine — streams over time

The full walkthrough, with marble diagrams for every pipeline, is in
[COMBINE_PIPELINES.md](COMBINE_PIPELINES.md). The concepts:

**`CurrentValueSubject` vs `PassthroughSubject`.** The first replays its current value to
each new subscriber; the second only sends what arrives after subscription. A screen
appearing mid-session must not wait five seconds for its first price, so the ticker uses
the former. It is also what makes pausing free — on return, the latest snapshot replays.

**Choosing between `combineLatest`, `merge` and `zip`:**

| Operator | Behaviour | Use when |
|---|---|---|
| `merge` | Interleaves values of one type | Several sources of the same *event* |
| `zip` | Pairs the *n*th value of each | Inputs advance in lockstep |
| `combineLatest` | Latest of each, whenever any changes | Deriving from the current state of several settings |

The market list uses `combineLatest`. `zip` would be a disaster here: one price tick would
consume one search value, so typing once would freeze the market until you typed again.

**`scan` for change detection.** `scan` is `reduce` that emits at every step. It threads an
accumulator through the stream, which is what makes "did this price go up?" — a fact about
*two* values — answerable in a stream of one.

**`debounce` vs `throttle`.** Debounce waits for a pause and emits the last value; throttle
emits at most once per window regardless. Search wants debounce — a fast typist should not
have a query fired mid-word. `removeDuplicates` then drops edits that end where they
started.

**`Set<AnyCancellable>` is the lifetime.** When the owner deallocates, the set empties and
every subscription cancels. `sink { [weak self] … }` is weak because the subscription is
stored *on* the object it captures — a strong capture is a retain cycle that keeps a live
timer alive forever.

**Inject the clock and the scheduler.** `PriceTicker` takes a factory for its tick
publisher and a closure for its drift, so tests play the clock by hand and the "random"
walk moves in a known direction. The debounce scheduler and interval are parameters too.
Anything a test would otherwise have to *wait* for should be an argument.

---

## Combine under Swift 6

Combine predates `Sendable`. Its subjects and publishers carry no concurrency annotations,
so there are two honest options: wrap them in `@unchecked Sendable` with a lock, or isolate
them. This app isolates — the whole streaming surface is `@MainActor`, and the work that
would benefit from a background thread stays nonisolated behind `MarketService`.

Two things that follow:

```swift
.receive(on: scheduler)                     // not decoration
.sink { [weak self] state in
    self?.state = state                     // touches main-actor state
}
```

`sink(receiveValue:)` takes a non-`@Sendable` closure, so one formed inside a `@MainActor`
method inherits that isolation and compiles. The compiler cannot prove which thread the
publisher delivers on — `receive(on:)` is what makes the assumption true.

```swift
@MainActor @Observable final class MarketViewModel {
    nonisolated static func buildRows(...) -> [MarketCoin]
}
```

`@MainActor` on a type isolates its **static** members too. Pure functions have to say
`nonisolated` or they cannot be called from a background scheduler — or from a synchronous
test.

---

## Modelling a simulation honestly

Two bugs that only appear after the app has been running for a while, both avoided in
`PriceTicker`:

**Percentages of a moving base are not additive.** Adding each tick's drift to a running
24h figure looks right for a minute and then reports Bitcoin up 300 %. The fix is to derive
the implied price 24 hours ago once, and recompute against it:

```text
baseline  = seedPrice ÷ (1 + seedChange / 100)
change24h = (price ÷ baseline − 1) × 100
```

**A random walk has unbounded variance.** Left running overnight it puts Bitcoin at four
dollars or four million. A small pull back toward the seeded price on each tick keeps the
walk wandering around a plausible number.

---

## SwiftData

```swift
@Model final class WatchItem {
    @Attribute(.unique) var coinID: String
    var addedAt: Date
    var sortIndex: Int
}
```

The container is built once at the composition root and injected. Repositories take it and
hand back **domain values**, never `@Model` objects — nothing above the data layer can then
hold a reference into a context that has gone away.

**The trap that costs a day.** A `ModelContext` does *not* retain its `ModelContainer`.
`mainContext` is owned by the container, so a type holding only the context leaves the
container unreferenced; it deallocates, the context dangles, and the next fetch traps inside
SwiftData with no error message. It passes in the app — the composition root holds the
container — and crashes in tests, where the container is often a local.

```swift
private let container: ModelContainer   // REQUIRED
private let context: ModelContext
```

**`#Predicate` over fetch-then-filter.** Compile-time checked, and the store can use its
index rather than materialising every row:

```swift
var descriptor = FetchDescriptor<WatchItem>(predicate: #Predicate { $0.coinID == coinID })
descriptor.fetchLimit = 1
```

**SwiftData has no publisher.** The repository republishes through a `CurrentValueSubject`
after each mutation it performs. That is sound only because it is the single writer — an app
with a widget or a background sync would have to observe the store instead. Worth writing
the assumption down; it is invisible in the code.

---

## Persisted state as a pipeline input

The interesting part is not that the watchlist is stored — it is how it reaches three
screens at once:

```text
tap a star ──▶ repository writes ──▶ subject republishes ──┬─▶ Market rows re-derive
                                                           ├─▶ Watchlist re-derives
                                                           └─▶ Coin Detail re-derives
```

The row does **not** toggle itself. That would be faster, and it would be two sources of
truth — and the moment Coin Detail can also star a coin, "faster" means "the market list is
now wrong until something reloads it". The round trip costs microseconds.

The pipeline cannot tell a store from a timer: `CombineLatest3(coins, quotes, watchlist)`
treats a SwiftData publisher exactly like the ticker.

---

## Swift Charts, and when not to use it

```swift
Chart(points) { point in
    AreaMark(x: .value("Time", point.date), yStart: …, yEnd: …)
    LineMark(x: .value("Time", point.date), y: .value("Price", point.price.doubleValue))
        .interpolationMethod(.monotone)
}
.chartYScale(domain: paddedDomain)
```

Used for the 220-point-tall detail chart; **not** used for the 46×24pt row sparkline, which
is a hand-drawn `Path`. At that size the framework's axes, scales and accessibility tree are
pure overhead in a scrolling list.

**The y-domain is computed by hand.** Left to itself the chart fits the data exactly, so the
line touches both edges and a nearly-flat series renders as a full-height mess — the same
problem the sparkline solves with its flatness floor. Twelve percent of padding, and a
minimum span for a series that barely moves.

**`.monotone` interpolation** avoids the overshoot `.catmullRom` produces, which on a price
chart would draw prices that never happened.

---

## Money arithmetic that survives contact with users

Four mistakes a portfolio can make, all of them cheap to avoid and expensive to ship:

**Dividing by a zero cost basis.** An airdrop cost nothing, so profit as a percentage of
cost is infinite. Return `0` instead — "∞ %" is unreadable, and letting it into a total
poisons every figure downstream.

**Averaging percentages instead of weighting them.** A $9,900 position up 10 % and a $100
position down 50 % is not down 20 %. Reconstruct the earlier value and compare totals:

```text
valueThen = Σ amount × price ÷ (1 + change/100)
change    = (valueNow ÷ valueThen − 1) × 100
```

**Forgetting the divisor can be zero.** A coin reported down 100 % makes `1 + change/100`
zero. Treat that position as unchanged rather than letting one bad input produce an infinite
total.

**Computing a total separately from its parts.** `PortfolioValuation` derives its totals in
`init` from the positions it was handed, so a valuation whose header disagrees with its rows
cannot be constructed. The classic portfolio bug becomes unrepresentable rather than merely
untested.

And underneath all of it: money is `Decimal`. `0.1 + 0.2 != 0.3` in binary floating point,
and the error accumulates across a sum.

---

## Parsing user input vs parsing a payload

Two problems that look identical and are not:

| | Wire (`CoinMapper`) | User input (`DecimalInput`) |
|---|---|---|
| Locale | Pinned to `en_US_POSIX` | The user's current locale |
| Why | The format is fixed; a comma-separator device must not read `"67240.50"` as six million | `1,5` means one and a half in Germany |
| Strictness | Reject anything malformed | Reject anything malformed |

The shared half matters: `Decimal(string:)` returns any valid **prefix** rather than `nil`,
so `"1.2.3"` silently becomes `1.2`. Both parsers validate the shape before parsing —
optional sign, digits, at most one separator.

---

## Validating in two places on purpose

The view model validates so Save can be disabled and the reason shown as you type. The use
case validates because it is the boundary — a future CSV import or deep link must not be
able to write a negative amount just because it skipped the form. Two different questions,
so not duplication.

---

## Swift Charts `SectorMark`

```swift
SectorMark(angle: .value("Value", slice.value.doubleValue),
           innerRadius: .ratio(0.66), angularInset: 1.5)
    .foregroundStyle(by: .value("Coin", slice.label))
```

`chartForegroundStyleScale` maps each label to the colour that coin's glyph already uses, so
a wedge can be matched to a row without consulting the legend twice. `chartBackground` puts
the total in the hole — the reason to draw a donut rather than a pie.

Aggregation is a data question, not a chart one: rows stay one-per-holding because two
purchases are two facts, while `allocationSlices()` groups by coin because a donut with two
Bitcoin wedges reads as a bug.

---

## Preferences as a stream

```swift
@MainActor final class UserDefaultsSettingsStore: SettingsRepository {
    private let subject: CurrentValueSubject<AppSettings, Never>
}
```

**Why not `@AppStorage`.** It is a property wrapper for *views*: it reads `UserDefaults` and
invalidates the view that declares it. The currency here has to reach four view models and
the tick interval has to reach a price ticker, none of which are views. A store keeps the
same defaults keys and publishes changes, so anything can subscribe — and the key strings
live in exactly one file, where a typo cannot silently create a second setting.

**`UserDefaults` is untrusted input.** It survives app downgrades, so a raw value written by
a newer build is a real scenario. Unrecognised values fall back rather than crashing on
launch.

**Suppress no-op writes.** Re-selecting the option you are already on would otherwise
restart the ticker and re-derive four screens for nothing.

**"Follow the system" is an absence, not a case.** `AppearanceMode.system` maps to `nil`,
which is exactly what `preferredColorScheme` already means by it.

**Seed synchronously, then subscribe.** Each view model reads `observeSettings.current` in
`init` before subscribing. Waiting for the first published value renders one frame in
dollars before switching to yen.

---

## The test of an architecture

Phase 6 added three settings. Because currency had been an *input* to every pricing pipeline
since Phase 3 — first a local subject, then the settings store — switching the source was
one line per view model:

```swift
- currencySubject.removeDuplicates()
+ observeSettings.currency()
```

No pipeline changed shape. No derivation function was touched. That is what the seams were
for, and it is why the last phase was the smallest.

---

## Phase 7A: the same app, on a real server

**The seams held again.** The market went from a bundled file to `URLSession` behind the same
`MarketService` protocol, and the ticker from a random walk to polling behind the same
`CurrentValueSubject`. The Combine pipelines didn't change shape; only their sources did.

**Offline first means the server is a peer, not the truth for the screen.** Every save goes
to SwiftData and shows at once. A row carries a sync state (`pendingCreate`, `pendingRemove`,
…) and `SyncEngine` reconciles later: push in an order the server can accept, then pull.
Think of a notebook you write in all day and copy into the shared ledger when you reach the
office; the copy must never overwrite a line you wrote on the way there (`changedAt`).

**Order on the wire is part of correctness.** A purchase goes up before the sale it pays
for; a sale is deleted before the purchase it needed; a drag is sent as "after the coin now
before it", read at the moment it's sent, so earlier drags are already in place.

**One actor instead of locks.** `@MainActor` on `APIClient` and `SyncEngine` makes "only one
refresh" and "only one sync" ordinary properties (`refreshTask`, `currentRun`). The catch is
reentrancy: at every `await` the world can change, so check again after it. The one bug the
7A tests found in the engine was exactly that gap.

**`Decimal` has a size.** 38 significant digits. The server's Python `Decimal` was set to 80.
For money that is invisible; for a test that demands the server's 18th decimal on
billion-dollar random ledgers, it is three cases, which the test pins rather than hides.

**Tokens rotate.** Every refresh returns a new refresh token and kills the old one. Two
requests refreshing at once would log the person out, so all of them wait on one refresh.

**Safe defaults beat careful callers.** `AppEnvironment()` keeps tokens in memory; only
`live()` uses the Keychain. A test or a preview can't touch a real sign-in, because it would
have to ask for it.

## Phase 7B: a stream, alerts, and push without APNs

**Swap the source, keep the pipe.** The WebSocket replaced polling behind the same
`CurrentValueSubject` for the third time in this app's life (a random walk, then polling, now a
socket). The screens didn't change. The poll stayed too, demoted to a fallback that runs only
while the stream can't deliver: a spare tyre, not a second engine.

**A WebSocket is a conversation the server forgets.** Every reconnect starts from nothing, so
the phone says hello back with everything it wants (subscription, token) and trusts the
snapshot that follows to make every price right again. After that, only changes travel. Think
of phoning a call centre: each call, you give your account number again; during the call, you
only say what's new.

**Reconnecting politely is a feature.** When a server restarts, every phone notices at once.
If they all came back in the same millisecond they'd knock it over again. So the server can say
how long to wait (`retryMs`), or "don't come back by yourself" (`null`), and otherwise the phone
backs off 1 s, 2 s, 4 s … with half of each wait random ("equal jitter").

**Silence is information.** TCP can take minutes to notice a dead connection (a train tunnel, a
router that forgot you). The server speaks at least every 15 s, so 30 s of silence means dead.
Only the *server's* frames count: the phone's own sends prove nothing about the other end.

**Inject the clock.** `MarketStream` takes `any Clock<Duration>`. Tests pass a `ManualClock`
whose `sleep` waits until the test calls `advance(by:)`, so a 30-second rule is tested in
microseconds, and the test can ask which wait the code chose.

**One actor instead of locks, again.** Socket events arrive in an `AsyncStream` and are handled
on the main actor one at a time, together with setting and token changes. "Was the hello seen?"
and "what was this connection told?" are plain properties.

**Some data shouldn't be offline-first.** An alert is a request to the server to watch
something. Queued on a phone with no network it would look saved while nobody watches it. So
alerts are online only: a failure says so, and the phone-made id still makes a retry safe.

**The same event can arrive twice.** A fired alert comes over the stream at once and as a push a
moment later. One question, asked by both paths, "have I shown this id?" (`claimForDisplay`),
makes it appear exactly once. The memory is bounded: only the last 200 ids matter.

**Ask for permission when it makes sense.** iOS asks once, ever. Asking at launch, before the
person knows why, is how permission gets refused; asking right after they saved their first
alert is when "notify me" is obviously what they want.

**Delegate callbacks have a thread.** `UNUserNotificationCenterDelegate`'s completion-handler
methods are called by UIKit on the main thread and their handler must be called back there. The
`async` variants, in a project whose default isolation is `nonisolated`, ran off the main thread
and crashed on a tap in an earlier app. Read the payload into a `Sendable` value, hop to main,
call the handler once.

**No APNs, still a real path.** Without a paid developer account there is no push token. The
device is still registered (`pushToken: null`), every alert reaches an open app over the
stream, and `xcrun simctl push` delivers a payload shaped like the server's to test the tap.
Adding a push service later is one `PushTokenSource`.
