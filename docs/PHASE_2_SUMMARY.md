# Phase 2 — Models, Fake Seed, Static Market

> Commit: `feat(market): implement market list with fake data`

---

## Phase Goal

Phase 1 built a shell with nothing behind it. This phase puts a real data path underneath:
a bundled payload, a service that behaves like a network call, mappers, a repository, a use
case, and a view model that turns all of it into rows.

Everything here is **static on purpose**. Prices load once and sit still. That is not a
limitation to apologise for — it is the control group. Phase 3 replaces one input with a
Combine stream and the whole screen comes alive without the list, the search, the sort or
the view being rewritten. Proving that requires building the static version properly first.

In architecture terms, this phase fills in the Domain and Data layers under the Feature
layer that already existed.

---

## What Was Implemented

**Bundled seed** (`Core/Networking/Resources/coins_seed.json`)

- 32 well-known coins with realistic market caps, volumes, supplies and all-time highs.
- Money is transported as **decimal strings**, not JSON numbers.
- Each coin carries 24 sparkline points generated as a smoothed random walk that ends
  exactly at its current price and drifts in agreement with its 24h change.

**Networking** (`Core/Networking/`)

- `MarketService` protocol — one `async` method returning DTOs.
- `FakeMarketService` — bundled decode, injectable latency, error toggle, injectable
  resource name and bundle.
- `CoinDTO` / `MarketSeedDTO` with explicit `CodingKeys`.

**Domain** (`Domain/`)

- `Coin`, `Quote`, `MarketCoin`, `MarketSeed`, `Currency`, `SortOption`.
- `MarketRepository` protocol.
- `LoadMarketUseCase`.

**Data** (`Data/`)

- `CoinMapper` — DTO → domain, with strict decimal parsing.
- `DefaultMarketRepository`.

**Feature** (`Feature/Market/`)

- `MarketState` — `loading` / `empty` / `loaded` / `error`.
- `MarketViewModel` — loads the seed and derives rows from four inputs, with the derivation
  isolated in a pure static function.
- `MarketView` — `List` of `CoinRow`s, `.searchable`, sort menu, pull-to-refresh, and a
  `NavigationLink` per row into coin detail.

**Design system**

- `SortMenu` component.
- `CoinRowModel.init(_:currency:locale:)` — the domain → pixels mapping.
- Curated brand colours for 32 coins in `CoinGlyphPalette`, with the FNV-1a hash retained
  as the fallback for anything unrecognised.

**Tests** — 40 new, 76 total across 13 suites.

---

## Two bugs the tests caught before the simulator did

Both are worth writing down, because both would have shipped as "it just doesn't work" and
neither is visible by reading the code.

### `.convertFromSnakeCase` capitalises after digits

The DTO originally relied on `JSONDecoder.keyDecodingStrategy = .convertFromSnakeCase`.
Decoding failed at runtime with `keyNotFound: priceChangePercentage24h`.

The strategy capitalises each underscore-separated component, so:

| JSON key | What the strategy produces | What a Swift developer writes |
|---|---|---|
| `price_change_percentage_24h` | `priceChangePercentage24H` | `priceChangePercentage24h` |
| `sparkline_7d` | `sparkline7D` | `sparkline7d` |

Note the capital `H` and `D`. Any key with a digit group is a trap. `CoinDTO` now spells
its keys out explicitly — eleven lines that remove the entire category of problem, and a
test pins every one of them.

### `Decimal(string:)` accepts a valid prefix

```swift
Decimal(string: "1,234.5 USD")   // 1, not nil
```

It parses as far as it can and returns what it got. A price of `"67240.50 USD"` would have
become **$1** with no error anywhere. `CoinMapper` now validates the shape before parsing —
optional sign, ASCII digits, at most one decimal point — and throws `AppError.decoding`
otherwise.

The same function also pins `en_US_POSIX`, because `Decimal(string:)` is locale-sensitive:
on a device using a comma decimal separator, `"67240.50"` parses as `6724050`.

---

## iOS / Swift Concepts Demonstrated

**`async`/`await` for one-shot work**

```swift
func coins() async throws -> [CoinDTO] {
    try await Task.sleep(for: latency)
    if shouldThrowError { throw AppError.network }
    return try Self.decode(resourceName, from: bundle)
}
```

One value, one call, `throws` for failure. No publisher, no subscription, no cancellable —
because there is no stream here. Phase 3 shows the other half of that judgement.

**Cancellation is not an error**

```swift
} catch is CancellationError {
    return   // the screen went away; leaving state alone avoids a spurious error
} catch {
    state = .error(...)
}
```

`.task` cancels when a view disappears, so `Task.sleep` throws. Treating that as a failure
puts an error state on a screen the user deliberately left.

**Protocol-based fakes**

`StubMarketRepository` conforms to the domain protocol, so view-model tests touch no
bundle, no JSON and no `Task.sleep`. The 25 view-model and derivation tests run in
milliseconds.

**`nonisolated` on pure static functions**

```swift
@MainActor @Observable final class MarketViewModel {
    nonisolated static func buildRows(...) -> [MarketCoin]
}
```

`@MainActor` on the class isolates its static members too — which made `buildRows`
un-callable from a synchronous test, and would have made it un-callable from a Combine
`map` in Phase 3. Marking the pure functions `nonisolated` is what keeps them usable from
anywhere. The compiler caught this; a comment would not have.

**Codable and explicit `CodingKeys`** — see the bug above.

**`Decimal` end to end** — money is `Decimal` from the mapper to the formatter, and never
passes through `Double`.

**Deriving instead of mutating**

```swift
var searchText: String {
    get { storedSearchText }
    set { storedSearchText = newValue; rebuild() }
}
```

The rows are always a function of (coins, quotes, query, sort). Nothing appends to or
filters a stored array in place. `@Observable` does not support `didSet` on its tracked
storage, hence the computed property — and Phase 3 replaces this setter body with a `send`
into a Combine subject, gaining debounce for free.

**`localizedStandardContains` for search, `localizedStandardCompare` for sorting** — the
right tool for each. (Never `localizedStandardCompare` for equality; it applies forced
ordering, so strings differing only in case never compare `.orderedSame`.)

**Stable sort by construction** — `sorted(by:)` is not stable, so every comparison falls
back to rank. Without that, two coins at the same price could swap places between renders.
A parameterised test covers all four options at once.

---

## Data Flow

```text
                       .task / pull-to-refresh
MarketView ─────────────────────────────────► MarketViewModel.load()
    ▲                                                  │
    │                                                  ▼
    │                                        LoadMarketUseCase.execute()
    │                                                  │
    │                                                  ▼
    │                                        MarketRepository (protocol)
    │                                                  │
    │                                                  ▼
    │                                      DefaultMarketRepository
    │                                            │            │
    │                                            ▼            ▼
    │                                    MarketService    CoinMapper
    │                                            │            │
    │                                            ▼            │
    │                                  FakeMarketService       │
    │                                  (coins_seed.json)       │
    │                                            └──[CoinDTO]──┘
    │                                                  │
    │                                                  ▼
    │                                             MarketSeed
    │                                          (coins + quotes)
    │                                                  │
    │        buildRows(coins, quotes, query, sort)      │
    │                       ◄───────────────────────────┘
    │                       │
    └────── MarketState ────┘
         .loaded([MarketCoin]) → CoinRowModel → CoinRow
```

Search and sort re-enter at `buildRows` without touching anything below it.

---

## Important Files Added

| Path | Purpose |
|---|---|
| `Core/Networking/Resources/coins_seed.json` | 32-coin bundled payload |
| `Core/Networking/MarketService.swift` | The service contract |
| `Core/Networking/FakeMarketService.swift` | Bundled-seed implementation with latency and an error toggle |
| `Core/Networking/DTO/CoinDTO.swift` | Wire format with explicit `CodingKeys` |
| `Domain/Model/Coin.swift` | Identity and unchanging facts |
| `Domain/Model/Quote.swift` | One coin's price at one moment — the unit Phase 3 streams |
| `Domain/Model/MarketCoin.swift` | Row model + `MarketSeed` |
| `Domain/Model/Currency.swift` | Fiat currencies and their ISO codes |
| `Domain/Model/SortOption.swift` | The four market orders |
| `Domain/Repository/MarketRepository.swift` | Domain-owned data contract |
| `Domain/UseCase/LoadMarketUseCase.swift` | One verb: load the market |
| `Data/Mapper/CoinMapper.swift` | DTO → domain, with strict decimal parsing |
| `Data/Repository/DefaultMarketRepository.swift` | Fetch, then map |
| `Feature/Market/MarketState.swift` | The screen's four states |
| `Feature/Market/MarketViewModel.swift` | Load and derive |
| `Feature/Market/MarketView.swift` | The list |
| `Core/DesignSystem/Components/SortMenu.swift` | Toolbar sort control |
| `Core/DesignSystem/Mapping/CoinRowModel+MarketCoin.swift` | Domain → pixels |
| `CryptoTrackerTests/Support/TestFixtures.swift` | Builders, a four-coin market, stubs |
| `CryptoTrackerTests/MarketDataTests.swift` | Seed, mapper, service, repository |
| `CryptoTrackerTests/MarketViewModelTests.swift` | Derivation and view-model states |

---

## Important Types Added

| Type | Kind | Responsibility | Why it lives there |
|---|---|---|---|
| `CoinDTO` | `struct: Decodable` | Mirrors the payload | Core/Networking — it describes the wire, not the app |
| `Coin` | `struct: Sendable` | Identity and static facts | Domain — the shape the app reasons about |
| `Quote` | `struct: Sendable` | One price at one moment | Domain — split from `Coin` so a tick can carry prices alone |
| `MarketSeed` | `struct: Sendable` | Coins plus opening quotes | Domain — one load produces both |
| `MarketCoin` | `struct: Identifiable` | A joined market row | Domain — the join of coin, quote, direction and watch state |
| `SortOption` | `enum: CaseIterable` | The four orders | Domain — a market concept, not a UI control |
| `Currency` | `enum: CaseIterable` | Fiat codes | Domain — Phase 6's setting operates on it |
| `MarketService` | `protocol: Sendable` | Fetch DTOs | Core/Networking, next to its implementations |
| `MarketRepository` | `protocol: Sendable` | Provide domain market data | **Domain** — the consumer owns the contract, so the arrow points inward |
| `CoinMapper` | `enum` (namespace) | DTO → domain | Data — the only type that knows money arrives as strings |
| `MarketState` | `enum: Equatable` | The screen's states | Feature/Market — one value, so contradictory states are unrepresentable |
| `MarketViewModel` | `@MainActor @Observable` | Load and derive rows | Feature/Market — derivation stays out of the view |

---

## Folder Structure Changes

```text
CryptoTracker/
├── Core/
│   ├── Networking/            NEW  MarketService, FakeMarketService
│   │   ├── DTO/               NEW  CoinDTO
│   │   └── Resources/         NEW  coins_seed.json
│   └── DesignSystem/
│       └── Mapping/           NEW  domain → display-model mappings
├── Domain/
│   ├── Repository/            NEW  protocols
│   └── UseCase/               NEW  one type per verb
└── Data/                      NEW
    ├── Mapper/
    └── Repository/
CryptoTrackerTests/
└── Support/                   NEW  fixtures and stubs
```

Resources are picked up automatically: both targets use Xcode's file-system-synchronized
groups, so dropping `coins_seed.json` on disk added it to the app's resources with no
project-file edit.

---

## Interview Notes

**Why transport money as strings rather than JSON numbers?**
A JSON number is an IEEE-754 double, which cannot represent `0.1` exactly. Decoding
`67240.50` into a `Double` and converting to `Decimal` bakes the float's error into the
value. Coinbase and Kraken both send decimal quantities as strings for this reason. The
DTO holds `String`, the mapper parses to `Decimal`, and money never touches binary floating
point.

**You have four types for one coin. Justify that.**
`CoinDTO` mirrors the payload — including `iconName`, which the app does not use. `Coin` and
`Quote` mirror the problem. `CoinRowModel` mirrors the pixels and holds a pre-formatted
price string. Each boundary absorbs one kind of change: a renamed JSON field touches the
mapper, a currency change touches the display mapping, and neither touches the other. The
`iconName` field is the clearest example — the payload advertises artwork the app doesn't
ship, and the mapper is where that becomes irrelevant.

**Why is `MarketRepository` in the domain layer when it's implemented in data?**
So the dependency arrow points inward. A use case depends on a description of what it
needs; which implementation satisfies it is decided once, at the composition root. It also
means the test suite substitutes a stub without a fake bundle or a fake network.

**Why is `buildRows` static?**
Because it is a pure function of its arguments and nothing else — no `self`, no clock, no
I/O. That makes it directly testable, and it is the same function Phase 3 hands to a
Combine `map`. Marking it `nonisolated` was required: `@MainActor` on the class isolates its
static members too, which would have made it uncallable from a background scheduler.

**How do you handle a search that matches nothing?**
`.empty` is a distinct state, not an empty `.loaded([])`. The screen shows a real empty
state with the query in it and a "clear search" action, rather than a blank list. Modelling
it as a separate case is what makes that impossible to forget.

**What happens if a coin has no quote?**
`buildRows` drops it. A market row without a price is not a row — showing a coin with a
blank or zero price would be worse than omitting it. There is a test for it.

**Why does the sort have a tiebreak?**
`sorted(by:)` in Swift is not a stable sort. Two coins at the same price could appear in a
different order on each render, which looks like a bug and, once the ticker is live, would
cause rows to jump. Every comparison falls back to rank.

**How would you add a real API?**
Write `URLSessionMarketService` conforming to `MarketService`, and change the default
argument in `AppEnvironment.init`. Nothing else moves. The fake already models latency and
failure, so callers are written for a world where both happen.

---

## Learning Checklist

- ✅ `async`/`await` for one-shot loading, with `throws` for failure
- ✅ Cancellation handled distinctly from failure
- ✅ `Codable` with explicit `CodingKeys`, and why `.convertFromSnakeCase` is a trap
- ✅ Strict, locale-independent `Decimal` parsing
- ✅ DTO / domain / display model separation with mappers
- ✅ Repository protocol owned by the domain layer
- ✅ Use case per verb
- ✅ Explicit UI state enum (loading / empty / loaded / error)
- ✅ Pure, `nonisolated`, testable derivation
- ✅ Protocol-based fakes and parameterised Swift Testing cases
- ⬜ Combine publishers, `combineLatest`, `debounce`, `scan` (Phase 3)
- ⬜ SwiftData persistence (Phase 4)
- ⬜ Swift Charts (Phase 4–5)

---

## Future Improvements

- **Debounced search.** Every keystroke re-derives the whole list today. At 32 coins that
  is free; Phase 3 adds a 300 ms debounce, which matters once the list is also re-deriving
  on every price tick.
- **Currency is fixed to USD.** `Currency` exists and the formatting path takes it, but
  nothing changes it until Phase 6 adds the setting.
- **`isWatched` is always false.** `MarketCoin` carries the flag and `CoinRow` renders the
  star; Phase 4 supplies the watchlist that fills it in.
- **No caching.** Every load re-reads and re-decodes the bundle. Correct for a 28 KB file,
  wrong against a real API — that is what the use case layer is for.
- **Sparkline data is static.** The rows show the seed's 7-day series. Phase 4's coin
  detail accumulates real ticks into a bounded buffer instead.
- **Refresh re-shows the skeleton.** `load()` resets to `.loading`, so pull-to-refresh
  blanks the list. Keeping the previous rows visible during a refresh would be better; a
  `.stale` state is the usual way to model it.
