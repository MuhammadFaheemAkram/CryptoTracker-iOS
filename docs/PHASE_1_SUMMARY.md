# Phase 1 — Foundation

> Commit: `feat(app): setup cryptotracker foundation`

---

## Phase Goal

Before a single price ticks, an app needs a spine: a project configured for the language
version you actually intend to write, a place for colour and type to live, a way to move
between screens, and one place that builds the object graph.

This phase exists so that every later phase adds **one** thing. When Phase 3 introduces
the Combine price ticker, it should not also be inventing a card style, deciding how
navigation works, or arguing about where dependencies get constructed. Those answers are
already here.

In iOS architecture terms this phase builds the outermost ring — the app shell and the
design system — plus the composition root that later rings plug into.

---

## What Was Implemented

**Project configuration**

- Deployment target moved to **iOS 17.0**, Swift language mode to **6.0** with strict
  concurrency.
- `SWIFT_DEFAULT_ACTOR_ISOLATION = nonisolated`. Xcode 26 defaults new projects to
  MainActor-by-default, which quietly makes every type main-actor isolated. Turning it off
  forces the isolation to be *stated* — `@MainActor` on UI types, `Sendable` on value
  types — which is the point of a Swift 6 showcase.
- A **`CryptoTrackerTests`** unit-test target with a shared scheme, so `xcodebuild test`
  works from the command line and from CI.

**Design system** (`Core/DesignSystem/`)

- `Theme` — semantic colour roles, a 4-point spacing scale, radii, component sizes, a
  Dynamic-Type-based type ramp, elevation and named animations.
- 17 colour sets in the asset catalog, each with an explicit light and dark value.
- Components: `CoinRow` (+ `CoinRowSkeleton`), `FlashingPriceText`, `PriceChangeBadge`,
  `Sparkline`, `CoinGlyph`, `CTButton`, `HeroCard`, `StatTile`, `SectionHeader`,
  `LoadingView` (+ `BrandSpinner`, `CoinListSkeleton`), `EmptyStateView`, `ErrorView`.
- Modifiers: `ctCard`, `shimmering`, `screenBackground`, `cardShadow`, `brandGlow`,
  `hairlineBorder`.

**Navigation** (`Core/Navigation/`)

- `AppTab`, `Route`, and a `Router` holding one `[Route]` stack **per tab**.

**Dependency injection** (`DI/`)

- `AppEnvironment` — the composition root, with `live()` and `preview()` factories.

**App shell** (`App/`, `Feature/`)

- `RootView`: a four-tab `TabView`, each tab in its own `NavigationStack`, with all push
  destinations resolved in one place.
- Placeholder screens for Market, Watchlist, Portfolio, Settings and Coin Detail.
- `DesignSystemGalleryView` — an in-app style guide reachable from Settings, and the first
  real navigation destination in the app.

**Common utilities** (`Core/Common/`)

- `AppError`, `MoneyFormatter`, `PercentFormatter`, `Decimal` and `View` extensions.

**Assets**

- A generated app icon (light, dark and tinted variants) rendered with Core Graphics.

**Tests** — 36 across 8 suites: router behaviour, currency/percent formatting, decimal
helpers, price direction, sparkline geometry, glyph palette determinism.

**Repository** — README, LICENSE, CONTRIBUTING, CODE_OF_CONDUCT, SECURITY, CHANGELOG,
GitHub issue/PR templates and a working `ios-ci.yml`.

---

## iOS / Swift Concepts Demonstrated

**`@Observable` (Observation framework)**
`Router` and `AppEnvironment` are `@Observable` classes. SwiftUI tracks the individual
properties a view actually reads, so pushing onto `marketPath` re-renders the Market stack
and leaves the other three alone. The pre-iOS-17 `ObservableObject` would have published
one change for the whole object.

**`@Environment` for dependency injection**
The composition root is injected once at the scene root and read anywhere below with
`@Environment(Router.self)`. No singletons, and a preview can inject a different graph.

**`@MainActor` and `Sendable` under Swift 6**
`Router` and `AppEnvironment` are `@MainActor` because navigation is UI state.
`PriceDirection`, `CoinRowModel` and `AppTab` are `Sendable` value types, ready to cross
into the background contexts that Phase 3's ticker introduces.

**Type-safe navigation**
`NavigationStack(path:)` driven by `[Route]`. The stack becomes inspectable state — which
is exactly why `RouterTests` can assert on navigation without rendering a view.

**`ButtonStyle` with an environment-reading body**
`CTButtonStyle` nests a private `View` inside `makeBody`. Reading `@Environment(\.isEnabled)`
directly in `makeBody` compiles but never updates, because property wrappers only track
inside a real view. This is a subtle and very common SwiftUI bug.

**Dynamic Type from the start**
The type ramp is built on text styles (`.headline`, `.caption`) rather than fixed point
sizes, so everything scales. `CoinRow` drops its sparkline above `.xLarge` instead of
letting the price get crushed.

**Accessibility as a design constraint**
Direction is never colour alone — an arrow glyph and a spoken label ("up 2.41 percent")
carry it too. Looping animations (shimmer, spinner) check
`accessibilityReduceMotion` and stop.

**`Decimal` for money**
Prices are `Decimal`, not `Double`. Binary floating point cannot represent `0.1`; a
portfolio total that drifts by cents is a bug users notice. `doubleValue` exists for the
few places that genuinely need a `Double` (charts, percentages).

**`FormatStyle` over `NumberFormatter`**
Format styles are value types, so there is no shared mutable formatter to protect under
strict concurrency, and `locale` is injectable — which is why the formatting tests are
deterministic instead of following the CI machine's region.

**Stable hashing**
`CoinGlyphPalette` uses FNV-1a rather than `hashValue`, which Swift seeds randomly per
process. With `hashValue`, Bitcoin would change colour on every launch. There is a test
pinning this.

**Swift Testing**
`@Suite`, `@Test`, `#expect`, and parameterised tests via `arguments:`. Suites driving
`@MainActor` types are marked `.serialized`, since Swift Testing runs in parallel by
default.

---

## Data Flow

Phase 1 has no data layer yet, so the flow is short — but it already runs in the direction
everything else will follow:

```text
SwiftUI View  ──intent──►  Router (@Observable, @MainActor)
     ▲                         │
     └────── state ────────────┘
                 (NavigationStack re-renders from [Route])

CryptoTrackerApp
     └─ AppEnvironment.live()          ← the only place objects are constructed
            └─ .environment(...)       ← handed to the view tree
```

From Phase 2 the middle of that diagram grows:

```text
View → ViewModel → UseCase → Repository → FakeMarketService / SwiftData → back up as state
```

---

## Important Files Added

| Path | Purpose |
|---|---|
| `App/CryptoTrackerApp.swift` | Entry point; skips building the graph when hosting tests |
| `App/RootView.swift` | Four tabs, per-tab `NavigationStack`, one destination switch |
| `Core/Navigation/AppTab.swift` | The four tab roots, with titles and SF Symbols |
| `Core/Navigation/Route.swift` | Every push destination, as data |
| `Core/Navigation/Router.swift` | Per-tab navigation stacks and intents |
| `DI/AppEnvironment.swift` | Composition root; `live()` and `preview()` |
| `Core/DesignSystem/Theme.swift` | Colour, spacing, radius, size, type, elevation, motion |
| `Core/DesignSystem/Components/CoinRow.swift` | Market row + display model + skeleton |
| `Core/DesignSystem/Components/FlashingPriceText.swift` | Numeric roll-over and price flash |
| `Core/DesignSystem/Components/Sparkline.swift` | `Path`-drawn trend line with a flatness floor |
| `Core/DesignSystem/Components/CoinGlyph.swift` | Deterministic gradient coin avatar |
| `Core/DesignSystem/Components/CTButton.swift` | Four button kinds, two sizes |
| `Core/DesignSystem/Components/EmptyStateView.swift` | Empty state with a next action |
| `Core/DesignSystem/Components/ErrorView.swift` | Failure state driven by `AppError` |
| `Core/DesignSystem/Components/LoadingView.swift` | Spinner, skeleton list |
| `Core/DesignSystem/Components/HeroCard.swift` | Brand-gradient header panel |
| `Core/DesignSystem/Components/StatTile.swift` | Labelled figure for stat grids |
| `Core/DesignSystem/Modifiers/CardModifier.swift` | The card surface |
| `Core/DesignSystem/Modifiers/ShimmerModifier.swift` | Skeleton sweep, Reduce-Motion aware |
| `Core/Common/AppError.swift` | The one error type that reaches the UI |
| `Core/Common/MoneyFormatter.swift` | Adaptive price, compact, signed and amount formats |
| `Core/Common/PercentFormatter.swift` | Signed and plain percentages |
| `Domain/Model/PriceDirection.swift` | Up / down / flat — what Phase 3's `scan` will emit |
| `Feature/DesignSystemGallery/DesignSystemGalleryView.swift` | In-app style guide |
| `CryptoTrackerTests/*.swift` | 36 tests across router, formatting, geometry, palette |

---

## Important Types Added

| Type | Kind | Responsibility | Why it lives there |
|---|---|---|---|
| `Router` | `@MainActor @Observable final class` | Owns the selected tab and one route stack per tab | Navigation is UI state, so it sits in `Core/Navigation` and is injected, not global |
| `Route` | `enum: Hashable, Sendable` | Names every push destination | Domain-free value type; the view layer maps it to a screen |
| `AppTab` | `enum: CaseIterable, Sendable` | The four tab roots | Keeps titles and symbols out of `RootView` |
| `AppEnvironment` | `@MainActor @Observable final class` | Builds the object graph | One composition root; every later phase adds exactly one line here |
| `Theme` | `enum` (namespace) | All design tokens | A namespace, not a type — nothing should ever instantiate it |
| `CoinRowModel` | `struct: Identifiable, Sendable` | What a market row needs to draw | A *display* model with pre-formatted strings, so the design system stays independent of currencies and domain types |
| `PriceDirection` | `enum: Sendable` | Up / down / flat | Domain, because it is a fact about the market; the green/red mapping is a separate design-system extension |
| `AppError` | `enum: LocalizedError, Sendable` | Every failure the UI can show | Core/Common — lower layers map into it, views never see `NSError` |
| `MoneyFormatter` | `enum` (namespace) | Currency formatting rules | One place decides that SHIB needs six decimals and BTC needs two |
| `CTButtonStyle` | `struct: ButtonStyle` | Button appearance and press feedback | A style composes with any `Button`; a wrapper view would not |
| `CardModifier` | `struct: ViewModifier` | The card surface | A modifier adds no layout container, so it never disturbs content sizing |

---

## Folder Structure Changes

New this phase:

```text
CryptoTracker/
├── App/
├── Core/
│   ├── Common/Extensions/
│   ├── DesignSystem/Components/
│   ├── DesignSystem/Modifiers/
│   └── Navigation/
├── Domain/Model/
├── Feature/{Market,Watchlist,Portfolio,Settings,CoinDetail,DesignSystemGallery}/
└── DI/
CryptoTrackerTests/
docs/
.github/{ISSUE_TEMPLATE,workflows}/
```

`Core/Networking/`, `Core/Prices/`, `Core/Persistence/`, `Core/Storage/`,
`Domain/Repository/`, `Domain/UseCase/` and `Data/` arrive with the phases that fill them,
so the tree never contains empty promises.

---

## Interview Notes

**Why `@Observable` instead of `ObservableObject`?**
Observation tracks property reads at the granularity of the individual property. A view
reading only `router.marketPath` does not re-render when `portfolioPath` changes. With
`ObservableObject`, `objectWillChange` fires for the whole object and every observer
re-renders. It also removes the `@Published` / `@StateObject` / `@ObservedObject`
ceremony.

**Why does each tab get its own navigation stack?**
Because that is what users expect from a tab bar: drill into a coin in Market, switch to
Portfolio, come back, and you are still on that coin. One shared `NavigationPath` would
flatten all four histories into one.

**Why is `Route` an enum rather than `NavigationLink(destination:)`?**
Three reasons: the stack becomes inspectable state you can unit test; any layer can push a
destination without knowing which view renders it; and deep links become "append a value
to an array" instead of a view-hierarchy problem.

**What does `SWIFT_DEFAULT_ACTOR_ISOLATION = nonisolated` change?**
Xcode 26 defaults new projects to MainActor isolation, so every unannotated type is
implicitly main-actor. Setting it to `nonisolated` restores explicit isolation: you write
`@MainActor` where you mean it and `Sendable` where a value crosses a boundary. For an app
whose Phase 3 runs a timer-driven publisher, having the compiler check that reasoning is
the whole point.

**Why `Decimal` for prices instead of `Double`?**
Binary floating point cannot represent `0.1` exactly. Summing a portfolio in `Double`
accumulates error, and money that is off by cents is a visible bug. `Decimal` is
base-10 and exact for the values money actually takes.

**Why isn't the design system reactive to the price stream yet?**
It is — `FlashingPriceText` already owns flash state and reacts to a changing price string.
Phase 3 supplies the changes. Building the component with that behaviour now means Phase 3
adds a pipeline rather than a pipeline *and* an animation.

**Why does `CTButtonStyle` nest a private `View`?**
`@Environment` only tracks changes inside a real `View`. Reading `\.isEnabled` directly in
`makeBody` compiles and returns the value once, then never updates — a disabled button
that still looks enabled. Nesting a `View` fixes it.

**How would you swap the fake service for a real API?**
`AppEnvironment.live()` constructs `FakeMarketService`; a real `URLSessionMarketService`
conforming to the same protocol replaces it there. Nothing above the repository layer
changes, and the tests keep using their own fake.

---

## Learning Checklist

- ✅ Swift 6 language mode with strict concurrency enabled
- ✅ Explicit actor isolation (`@MainActor`) and `Sendable` value types
- ✅ `@Observable` view state with `@Environment` injection
- ✅ Type-safe navigation with a `Route` enum and per-tab `NavigationStack`s
- ✅ Composition root / protocol-based dependency injection
- ✅ Design tokens and a reusable component library
- ✅ `ButtonStyle`, `ViewModifier`, and custom `Shape` composition
- ✅ Dynamic Type, Reduce Motion, and VoiceOver labelling
- ✅ `Decimal` money handling and locale-injectable `FormatStyle`
- ✅ Swift Testing: suites, parameterised tests, `.serialized`
- ⬜ `async`/`await` data loading (Phase 2)
- ⬜ Combine publishers, `combineLatest`, `debounce`, `scan` (Phase 3)
- ⬜ SwiftData `@Model`, `ModelContainer`, in-memory test containers (Phase 4)
- ⬜ Swift Charts (Phase 4–5)
- ⬜ `@AppStorage` behind a settings store (Phase 6)

---

## Future Improvements

- **Colour contrast audit.** The palette was designed by eye. A pass measuring WCAG
  contrast for `textSecondary` and `textTertiary` on every surface would make the claim
  provable rather than plausible.
- **Snapshot tests for the design system.** The gallery screen is a manual check today;
  snapshot testing would catch visual regressions automatically.
- **`SettingsStore` for appearance.** Phase 6 adds it. Until then the app follows the
  system appearance only.
- **Sheet routing.** `Router` handles pushes; Phase 5's "Add Holding" sheet will add a
  presented-sheet enum. It was left out here rather than shipped unused.
- **Localisation.** Copy is inline English. The formatters are already locale-aware, so
  the remaining work is a string catalog.
- **Modularisation.** At this size a single target is right. If the design system grew
  much further, extracting it as a local SPM package would enforce the "no domain imports"
  boundary that is currently a convention.
