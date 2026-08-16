# Phase 6 — Settings, Documentation and CI

> Commit: `docs(project): finalize cryptotracker documentation and CI setup`

The last phase, and the one that tests whether the previous five drew their seams in the
right places.

---

## Phase Goal

Three settings, each of which has to change something the user can see immediately:
currency reformats every price, the tick interval changes how fast the market moves, and
appearance switches the whole app between light and dark.

The interesting question is how much code that takes. Since Phase 3, currency has been an
*input* to every pricing pipeline — first as a local `CurrentValueSubject`, now as the
settings store's publisher. If the seams were right, swapping the source is a one-line
change per view model and nothing downstream moves at all.

That is what happened. `MarketViewModel`'s pipeline did not change shape; its currency input
went from `currencySubject.removeDuplicates()` to `observeSettings.currency()`. Same for
Watchlist, Portfolio, Coin Detail and the holding editor.

---

## What Was Implemented

**Settings**

- `AppSettings` (currency, tick interval, appearance) and `AppearanceMode`.
- `SettingsRepository` protocol; `UserDefaultsSettingsStore` implementing it, publishing
  through a `CurrentValueSubject` and ignoring no-op writes.
- `ObserveSettingsUseCase`, `UpdateCurrencyUseCase`, `UpdateIntervalUseCase`,
  `UpdateThemeUseCase`.
- `SettingsViewModel` and a rebuilt `SettingsView`: currency, interval and appearance
  pickers, the design-system link, and an about section.

**Wiring**

- Every view model that formats money now takes its currency from the settings stream.
- `AppEnvironment` subscribes to the interval and drives `PriceTicker`; it mirrors
  appearance so `RootView` can apply `preferredColorScheme`.
- A paused market stays paused across backgrounding — returning to the foreground does not
  override the user's choice.

**Tests** — 16 new, 239 total across 37 suites.

**Docs and screenshots** — a complete real screenshot set for every screen in both
appearances, and the final pass over every document.

---

## iOS / Swift Concepts Demonstrated

**A store, not `@AppStorage`**

`@AppStorage` is a property wrapper for *views*: it reads `UserDefaults` and invalidates the
view that declares it. Useful, and not sufficient here — the currency has to reach four view
models and the interval has to reach the price ticker, none of which are views.
`UserDefaultsSettingsStore` uses the same defaults keys and exposes them as a publisher
anything can subscribe to. It also means the key strings exist in exactly one file, so a
typo cannot silently create a second setting.

**`UserDefaults` is untrusted input**

```swift
defaults.string(forKey: Key.currency)
    .flatMap(Currency.init(rawValue:)) ?? AppSettings.default.currency
```

A raw value written by a newer build and then downgraded would otherwise crash on launch —
which is exactly how apps break for beta testers. Unknown values fall back.

**No-op writes are dropped**

Re-selecting the option you are already on would restart the ticker and re-derive four
screens for nothing. The store compares before publishing.

**`preferredColorScheme(nil)` means "no override"**

`AppearanceMode.system` maps to `nil` rather than to a third case that the view has to
special-case. The absence of an override is already what SwiftUI expects.

**One value, not three publishers**

`AppSettings` is a single struct. Three independent publishers would let a screen subscribe
to two of them and miss the third; one value makes that impossible, and
`ObserveSettingsUseCase.currency()` narrows it where only currency matters.

---

## Data Flow

```text
                      Settings screen
                            │  writes one value
                            ▼
                   UpdateCurrency / Interval / Theme
                            │
                            ▼
                 UserDefaultsSettingsStore
                  (UserDefaults + CurrentValueSubject)
                            │
        ┌───────────────────┼────────────────────┬──────────────────┐
        ▼                   ▼                    ▼                  ▼
  Market pipeline    Portfolio pipeline    AppEnvironment      AppEnvironment
  Watchlist pipeline  Detail pipeline      → PriceTicker       → RootView
  (currency)          (currency)           (interval)          (appearance)
```

Settings knows nothing about the screens it affects. It writes; the pipelines that already
treat those values as inputs do the rest.

---

## Important Files Added

| Path | Purpose |
|---|---|
| `Domain/Model/AppSettings.swift` | `AppSettings` and `AppearanceMode` |
| `Domain/Repository/SettingsRepository.swift` | Domain-owned contract |
| `Domain/UseCase/SettingsUseCases.swift` | Observe, and one updater per setting |
| `Core/Storage/UserDefaultsSettingsStore.swift` | Persistence plus publishing |
| `Core/DesignSystem/AppearanceMode+Theme.swift` | The `ColorScheme` mapping |
| `Feature/Settings/SettingsViewModel.swift` | Picker bindings over the store |
| `CryptoTrackerTests/SettingsTests.swift` | Store, view model, and end-to-end effects |

---

## Interview Notes

**Why a settings store rather than `@AppStorage`?**
`@AppStorage` invalidates the view that declares it, which is no help to a price ticker or
four view models. A store keeps the same defaults keys and publishes changes, so anything
can subscribe. It also concentrates the key strings in one file.

**How much did adding settings change the existing screens?**
One line each. Currency has been an input to every pricing pipeline since Phase 3; Phase 6
changed where that input comes from. The pipelines did not change shape, and no derivation
function was touched. That was the actual test of the architecture, and it is the reason the
phase is small.

**How do you make sure a stored setting is applied on the first frame?**
Each view model seeds itself from `observeSettings.current` in `init`, then subscribes.
Waiting for the first published value would render one frame in dollars before switching to
yen. There is a test asserting a stored currency is live before anything renders.

**What happens if `UserDefaults` contains a value your enum doesn't know?**
It falls back to the default. That is not defensive programming for its own sake —
`UserDefaults` survives app downgrades, so a value written by a newer build is a real
scenario, and crashing on launch is the worst possible response.

**The user pauses the market, then backgrounds the app. What happens on return?**
It stays paused. `resumeLiveUpdates()` calls `start()`, which reads the interval and does
nothing when it is `.paused`. There is a test for it, because "the app quietly undid my
setting" is a bug users find infuriating and developers rarely check.

---

## Learning Checklist

- ✅ `UserDefaults` behind a store, published as a stream
- ✅ Treating persisted preferences as untrusted input
- ✅ Driving live pipelines from user settings without the settings screen knowing them
- ✅ `preferredColorScheme` and modelling "follow the system" as an absence
- ✅ Seeding view state synchronously so the first frame is correct
- ✅ Suppressing no-op writes to avoid needless re-derivation

---

## The project, finished

| Phase | Delivered | Tests |
|---|---|---|
| 1 | Foundation: config, design system, navigation, DI, app shell | 36 |
| 2 | Domain models, bundled seed, fake service, static market | 76 |
| 3 | **Live prices with Combine** — ticker, `CombineLatest4`, `scan` | 113 |
| 4 | Watchlist (SwiftData), coin detail, Swift Charts | 156 |
| 5 | Portfolio with live valuation, allocation donut | 223 |
| 6 | Settings, final docs, complete screenshot set | 239 |

**239 tests in 37 suites, running in about one second.** No test waits on a real timer;
every wait is bounded.

### What the app demonstrates

- Combine used where a stream is genuinely the right tool, and `async`/`await` where it is
  not — with `docs/COMBINE_PIPELINES.md` explaining each pipeline marble by marble.
- Four layers with inward-pointing dependencies, the domain owning every repository
  protocol.
- Swift 6 strict concurrency with isolation stated rather than inferred.
- SwiftData behind repositories, with the container-retention trap avoided by design.
- `Decimal` money end to end, and tests for the four ways portfolio arithmetic goes wrong.

### What it deliberately does not do

- No network. The seed is bundled and prices are simulated; a `URLSessionMarketService`
  would replace one default argument.
- No real FX. Changing currency changes the symbol, not the rate.
- No accounts, no sync, no notifications.

Ideas that would extend it are in [ROADMAP.md](ROADMAP.md#beyond-the-six-phases).
