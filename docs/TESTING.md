# Testing

CryptoTracker uses [Swift Testing](https://developer.apple.com/documentation/testing)
(`@Test`, `#expect`, `#require`) with protocol-based fakes. No XCTest unless a tool
genuinely requires it.

```bash
xcodebuild test -scheme CryptoTracker -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

---

## Current coverage

| Suite | What it pins down |
|---|---|
| `Router` | Per-tab stacks stay independent; push/pop/popToRoot; re-selecting a tab pops it to root; the `NavigationStack` binding round-trips |
| `Money formatting` | Fraction digits by magnitude, compact suffixes, signed P/L, currency switching |
| `Percent formatting` | Signed output, and that a value rounding away renders `0.00%` rather than `-0.00%` |
| `Decimal helpers` | Rounding matches what the formatters render; clamping; the `Double` bridge |
| `Price direction` | Up/down/flat from two prices and from a percentage; sub-cent moves are not flat |
| `Sparkline geometry` | A real move spans the full height; a negligible move draws flat; empty and single-point series do not crash |
| `Coin glyph palette` | Colour assignment is stable across calls — the regression test for using a seeded `hashValue` |
| `Coin row model` | Sample data covers every direction and has unique identifiers |
| `Bundled seed` | The seed decodes; every snake-case key maps; ranks and identifiers are unique; every transported decimal parses; money survives exactly; a missing resource is reported |
| `Coin mapper` | Field mapping; injected timestamps; malformed decimals throw instead of becoming a prefix; parsing ignores device locale |
| `Fake market service` | Serves the seed; the error toggle fails the call; a missing file surfaces as a resource error; the repository maps and propagates |
| `Market row derivation` | Join, filter and sort — including whitespace trimming, unquoted coins being dropped, scan directions reaching the rows, and rank tiebreaks across all four sort options |
| `Market row rendering` | Currency reaches the formatted price; identity and direction survive rendering |
| `Market view model` | Load success and failure, retry, live ticks re-deriving, search/sort/currency composing, and that a failed refresh keeps the live list |
| `Price ticker` | replay on subscribe, an older `seq` or older quote never applied, no republish without a change, a failed poll keeping prices; (7B) the stream started at the interval's throttle, batches applied (a bad quote skipped, not the batch), the poll only while Reconnecting or gave up and stopped by Live, Paused never polling but staying connected, interval changes re-subscribing, the chip following the stream |
| `Stream messages` | (7B) every server frame against the API's own fixtures; unknown types kept, broken frames nil; what the phone sends (`auth` with an explicit null); `ws://` / `wss://` from the base URL |
| `Market stream` | (7B) on a fake socket and a hand-moved clock: nothing before the hello, subscribe and token after it and again after a reconnect, only changes sent, nearest throttle, Paused unsubscribed, the backoff steps and cap, `retryMs` and `retryMs: null`, silence = dead (only the server's frames count), stop closing politely, alerts published, `auth_expired` refreshing |
| `Live status` | (7B) Live becomes Delayed when MORE than half the quotes are stale; gave up shows Delayed |
| `Alert rules`, `Alert wording`, `Alert mapping` | (7B) the server's limits with Android's messages; "Above €65,000", "Down 7.5 % in 24 h", the state line; the API fixtures mapped; only one family's fields sent; the device body with every key |
| `Alerts repository` | (7B) refresh, create first with a phone-made id, pause/delete only after the server agrees, each notification shown once (bounded memory), the stream's alert counted, the list claiming ids, unread from a one-item page, the account change forgetting everything |
| `Alert screens` | (7B) the editor (currency, "is at … now", errors only when due, save, a refused save), the list (signed out, wording, the limit), notifications (paging without duplicates, a live arrival on top, open marks read, mark all) |
| `Alert center and push` | (7B) the banner and View, its timeout, no duplicate coin on the stack, the bell, sign-out clearing the banner, a push the stream showed not shown again, push taps, push data parsing |
| `Push registrar` | (7B) every field with a null token, once a day, a new token or person at once, nothing for a guest, retry after a failure, `en-GB` style locales |
| `Quote snapshot (scan)` | First snapshot flat, directions per tick, a new coin flat, sub-cent moves counted |
| `Observe quotes use case` | The raw stream arrives wrapped in scan-derived directions |
| `Search debounce` | Rapid input coalesces to one derivation; separate bursts emit separately; a no-op edit is dropped |
| `SwiftData watchlist` | Toggle round-trips, no duplicates, insertion order, remove is not a toggle, reorder persists across a reopen, the publisher emits on every change, and each test's store is its own |
| `Watchlist value` | Order and membership together |
| `Array reordering` | `onMove` semantics, including multi-selection and out-of-range offsets |
| `Watchlist view model` | Starred coins appear priced from the stream, in the user's order; ticks update them; an unknown coin is dropped; reordering persists |
| `Tick history` | Accumulation, bounded capacity, duplicate timestamps ignored, plottability |
| `Chart joining` | (7A) live points after the server's last bucket, never back in time |
| `Coin detail view model` | Loading and not-found, the buffer growing and staying bounded, direction, each range loading the server's chart, a failed chart and retry, converted prices, what is held of the coin, and starring round-tripping |
| `Portfolio valuation` | Value, cost, profit and percentage; zero cost basis; fractional precision; value-ordered positions; weighted 24h change; a coin down 100 %; allocation slices aggregating per coin and collapsing a tail |
| `Portfolio derivation` | (7A) one row per coin from its transactions, FIFO partial sales, sold-out coins in the closed list, euro purchases in euros and in dollars at their day's rate, a missing rate flagged |
| `SwiftData portfolio` | (7A) the ledger store: exact fields, sync states through create/edit/delete, the pull keeping pending rows, only the person's changes asking for a sync, newest first |
| `Holdings become transactions` | (7A) the migration: same id, USD, pending; idempotent; safe after a crash halfway |
| `Portfolio use cases` | Non-positive amounts, negative prices and fees rejected; an airdrop accepted; an oversell and deleting a purchase a sale needs refused |
| `Decimal input` | Locale separators, grouping, malformed input rejected rather than truncated, round-tripping |
| `Transaction validator` | (7A) every server rule on the phone: blanks only after a save attempt, numbers, a minute of clock slack, 500-character notes, selling more than held then, edits and deletes breaking a later sale |
| `Transaction editor` | (7A) add and edit pre-fill, saving with the day's rate (or keeping the server's), an oversell keeping the sheet open, the live price in the form's currency, what is held, currencies with a known rate only |
| `Portfolio view model` | Ticks and edits revaluing, ordering, allocation, the header agreeing with its rows, real conversion, the dollar fallback, the pending count |
| `Ledger vectors (the server's FIFO)` | (7A) 312 ledgers made by the server's own `ledger.py`, replayed on the phone digit for digit (see below) |
| `Exchange rates`, `Decimal arithmetic` | (7A) the server's factor rule, nearest earlier day, the fallback, half-even rounding, money text |
| `API contract fixtures`, `API dates` | (7A) the API's own example answers decoded; what the phone sends (only changed settings, `note: null`, `afterCoinId: null`, exact money text) |
| `API client` | (7A) refresh-and-retry, ONE shared refresh for three failing requests, a refused refresh ending the session, no refresh loop, no token = no request, headers and cache policy, server errors with Retry-After |
| `Sync engine: …` | (7A) against `FakeAccountServer`: push order (stars, drags as `move`, creates in replay order, deletes reversed), refusals undone with a message, edits during an upload, paging, settings per field, the first-sign-in merge, temporary and session-end aborts, debouncing, overlapping syncs |
| `Sign-in: whose data is it?`, `Sign-in screen` | (7A) merge for a first sign-in, a clean start for a different person, unsent changes kept for the same one, a failed who-am-I restoring the phone, sign-out; the form's rules and messages |
| `Sign-out warning` | (7A) the confirmation names how many unsent changes would be lost |
| `Settings store` | Defaults on a fresh install, round-tripping through `UserDefaults`, publishing on change, no-op writes suppressed, unrecognised stored values falling back |
| `Settings view model` | Reads current on creation, writes through, and picks up a change made elsewhere |
| `Appearance mapping` | System maps to no override |
| `Tick interval` | Only paused has no schedule |
| `Settings drive the app` | Currency reformats the market without a reload; the interval restarts the ticker; a paused market survives backgrounding; a stored currency is live on the first frame |

**422 tests, 61 suites** (7A ended at 339 in 51), running in about two seconds.

### A clock the tests move by hand (7B)

`MarketStream` takes `any Clock<Duration>`. In the app it's `ContinuousClock`; in the tests a
`ManualClock` parks every `sleep` until `advance(by:)` passes its deadline. A 30-second
heartbeat or backoff takes no real time, and a test can read the pending waits
(`pendingDelays == [.milliseconds(500)]`) to check *which* wait the code chose. The socket is
a `FakeSocket` whose test plays the server (`open()`, `receive(frame)`, `drop()`) and reads
what the phone sent.

### The server's FIFO, on the phone

`Resources/ledger_vectors.json` was written by the API's `scripts/export_ledger_vectors.py`
from the server's real `ledger.py`: 312 ledgers, hand-written ones for each rule and 300
random ones. The phone must give the same amount, cost basis, realised profit and average
cost, to 18 decimals, or the same "oversold" (which sale, how much was held).

One difference is known and pinned: Swift's `Decimal` keeps 38 significant digits, the
server 80. When money runs into the billions *with* 18 decimals, an intermediate product
needs more than 38 digits, and the 18th decimal ends one unit off. That happens in exactly 3
of the 312 cases; the test allows exactly that, in exactly those cases, and fails on
anything else. Screens show 2 decimals, so nobody can see it.

### Two bugs the 7A suites caught

- **A sync asked for in the instant a run was finishing was lost.** The run loop checked
  "was another sync requested?" and only later, after `await run.value` returned, cleared
  `currentRun`. A request landing in between set a flag nobody read. Now the run clears
  `currentRun` itself, in the same main-actor step as its last check.
- **"wasn't saved: That sells more than you held.."** The engine added a full stop after
  the server's sentence, which already has one. `SyncEngine.reason` strips it.

### Two bugs these suites caught before the app ran

Both were invisible on inspection and would have shipped as "the screen is blank" or
"the price is wrong":

- `.convertFromSnakeCase` converts `price_change_percentage_24h` to
  `priceChangePercentage24**H**` and `sparkline_7d` to `sparkline7**D**` — it capitalises
  after digit groups. `CoinDTO` now spells its keys out, and `Bundled seed` pins each one.
- `Decimal(string: "1,234.5 USD")` returns `1`, not `nil` — it takes any valid prefix. The
  mapper now validates the shape first, and `Coin mapper` covers seven malformed inputs.

---

## What gets tested, and what doesn't

Tested:

- **Pure logic** — formatting, rounding, direction, geometry, sorting, valuation maths.
- **Observable state machines** — the router today; view-model state transitions as they
  land.
- **Combine pipelines** (Phase 3) — that `debounce` coalesces rapid input, that
  `combineLatest` re-derives on any input change, that `scan` emits the right direction.
- **Repositories against an in-memory store** (Phase 4+).

Not tested:

- SwiftUI layout. The in-app design-system gallery is the manual check; snapshot testing
  is noted as a future improvement.
- Apple's frameworks.

---

## Conventions

**Inject the locale.** Formatting helpers take `locale: Locale = .autoupdatingCurrent`,
and every test passes `Locale(identifier: "en_US")`. A formatting suite that follows the
machine's region passes locally and fails in CI.

**Inject the storage.** Every SwiftData test builds its own in-memory `ModelContainer`, and
every settings test builds its own `UserDefaults` suite and removes it afterwards. A test
that writes to `UserDefaults.standard` changes the simulator's real app state and leaks into
every test that runs after it.

**Serialize `@MainActor` suites.** Swift Testing runs tests in parallel by default; suites
driving main-actor types are marked `.serialized`.

```swift
@Suite("Router", .serialized)
@MainActor
struct RouterTests { }
```

**Bind before asserting.** `#expect(try call() == x)` fails to compile inside closures
("errors thrown from here are not handled"). Bind first:

```swift
let value = try repository.thing(id: id)
#expect(value == nil)
```

**Parameterise repetitive cases** with `arguments:` rather than writing five near-identical
tests.

---

## SwiftData traps

These each cost a full debugging cycle somewhere. They are rules, not suggestions — and
they are all live in the codebase now, so the examples below are the real ones.

### A `ModelContext` does not retain its `ModelContainer`

**Symptom:** `EXC_BREAKPOINT` / `SIGTRAP` inside SwiftData on the first `insert`, `fetch`
or `save`, with no error message. It usually crashes in tests while working in the app,
and the runner reports `Restarting after unexpected exit, crash, or test timeout` and then
`0 tests`.

**Cause:** `mainContext` is owned by the container. A type holding only the context leaves
the container unreferenced; it deallocates and the context dangles. The app survives by
accident because the composition root holds the container in a `let`; a test factory that
builds the container as a local does not.

**Rule:** any type storing a `ModelContext` must also store its `ModelContainer`.

```swift
final class SwiftDataWatchlistRepository {
    private let container: ModelContainer   // REQUIRED — keeps mainContext valid
    private let context: ModelContext

    init(container: ModelContainer) {
        self.container = container
        self.context = container.mainContext
    }
}
```

### The host app's `@main` runs during unit tests

A unit-test bundle is hosted inside the app process, so `App.init` and any eagerly created
composition root execute before the first test — opening the real on-disk store in a
process whose tests build their own.

**Rule:** build nothing in `@main` when hosting tests. Already in place:

```swift
static let isHostingTests: Bool = {
    let environment = ProcessInfo.processInfo.environment
    return environment["XCTestConfigurationFilePath"] != nil
        || environment["XCTestBundlePath"] != nil
}()

@State private var environment: AppEnvironment? = CryptoTrackerApp.isHostingTests ? nil : .live()
```

### Give every SwiftData test its own in-memory container

`ModelConfiguration(schema:isStoredInMemoryOnly: true)` per test. No disk, no shared
state, no ordering dependencies.

```swift
private func makeRepository() throws -> (SwiftDataWatchlistRepository, ModelContainer) {
    let container = try PersistenceController.makeContainer(inMemory: true)
    return (SwiftDataWatchlistRepository(container: container), container)
}
```

The container comes back with the repository, and the caller holds it for the length of the
test — that is the previous rule, applied. `SwiftDataWatchlistRepositoryTests` has a case
(`storesAreIsolated`) asserting that two repositories built this way cannot see each
other's data, so the isolation is verified rather than assumed.

### `localizedStandardCompare` is for sorting, never equality

It applies forced ordering, so strings differing only in case never return `.orderedSame`
— duplicate detection built on it silently creates "Bitcoin" and "bitcoin" as separate
records. Use it in `SortDescriptor`; for equality use:

```swift
a.compare(b, options: [.caseInsensitive, .diacriticInsensitive],
          range: nil, locale: .current) == .orderedSame
```

(`localizedStandardContains` is fine for search — containment, not ordering.)

### Every wait in an async test must be bounded

An unbounded `await` on a stream turns a bug into a hung suite with no output, which costs
far more to diagnose than a failed assertion. Wrap waits in a yield loop with a turn cap:

```swift
@MainActor @discardableResult
func waitUntil(turns: Int = 1_000, _ condition: () -> Bool) async -> Bool {
    for _ in 0..<turns {
        if condition() { return true }
        await Task.yield()
    }
    return condition()
}
```

For a stream, consume it into a reference-type probe that records emissions and exposes
`waitForValues(_:)`, rather than awaiting a `mutating` iterator inline. Both live in
`CryptoTrackerTests/Support/AsyncTestSupport.swift`.

### Diagnosing a silent SwiftData trap

Nothing is printed. Read the crash report directly — the triggered thread's top frames name
the calling method:

```bash
ls -t ~/Library/Logs/DiagnosticReports/ | head
```

Parse the `.ips` as JSON (skip the first line) and read `threads[triggered].frames`.

---

## Testing Combine pipelines

Two rules, and everything follows from them.

### Nothing waits on a real timer

`PriceTicker` takes a `TickPublisherFactory`, so a test hands it a `PassthroughSubject` and
plays the clock by hand. The drift generator is injected too, so the "random" walk moves in
a known direction:

```swift
let pulse = PassthroughSubject<Void, Never>()
let ticker = PriceTicker(
    seed: [...],
    drift: { _, _ in 0.01 },                        // +1 %, not a coin flip
    tickPublisher: { _ in pulse.eraseToAnyPublisher() }
)
let probe = PublisherProbe(ticker.quotes)

ticker.start()
pulse.send()
ticker.stop()
pulse.send()                                        // ignored

#expect(probe.count == 2)                           // replay + the one tick before stopping
```

The whole ticker suite runs in milliseconds and cannot flake.

### Every wait is bounded

Assertions downstream of `debounce` or `receive(on:)` genuinely have to wait — but never
without a ceiling:

```swift
#expect(await waitUntil { model.state.rows.first?.direction == .down })
```

`waitUntil(timeout:)` returns `false` after two seconds, so a stalled stream fails loudly
instead of hanging the suite with no output.

### Counting emissions

`PublisherProbe` records every value, which is the only way to prove `debounce` coalesced
anything — the final value alone cannot distinguish one derivation from four:

```swift
subject.send("b"); subject.send("bi"); subject.send("bit"); subject.send("bitc")

#expect(await probe.waitForValues(1))
await settle(.milliseconds(120))        // room for stragglers, if any existed
#expect(probe.values == ["bitc"])       // one derivation, not four
```

The debounce scheduler and interval are injected: production uses `DispatchQueue.main` and
300 ms, tests use a window they can wait out. A suite that sleeps for real debounce windows
is slow *and* flaky.

### Prefer testing the pure function

Most reactive behaviour here is a pure function called by an operator, not logic inside the
operator closure. `QuoteSnapshot.advanced(to:)` is what `scan` calls, and
`QuoteSnapshotTests` never subscribes to anything at all. The same is true of `buildRows`
inside `map`. If a pipeline is hard to test, the usual cause is logic that should have been
lifted out of the closure.
