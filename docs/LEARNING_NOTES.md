# Learning Notes

Every iOS and Swift concept CryptoTracker demonstrates, with the reason it is here rather
than just the fact that it is. This document grows one section per phase and is finalised
at the end of the project.

**Current coverage: Phase 1.**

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

## Coming in later phases

- `async`/`await`, `Task`, structured concurrency, `Codable` (Phase 2)
- Combine: publishers, `combineLatest`, `debounce`, `scan`, `Set<AnyCancellable>`,
  scheduler injection (Phase 3)
- SwiftData: `@Model`, `ModelContainer`, `@Query`, in-memory test containers (Phase 4)
- Swift Charts: line and donut marks, animated updates (Phase 4–5)
- `@AppStorage` behind a settings store (Phase 6)
