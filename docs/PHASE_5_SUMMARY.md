# Phase 5 — Portfolio with Live Valuation

> Commit: `feat(portfolio): implement portfolio with live valuation`

---

## Phase Goal

Phase 3 built a stream that never stops. Phase 4 added state the user owns. This phase
joins them, and the join is the point:

```swift
Publishers.CombineLatest4(coins, quotes, holdings, currency)
    .map { PortfolioViewModel.value(coins: $0, snapshot: $1, holdings: $2) }
```

A price tick revalues the portfolio. Editing an amount revalues the portfolio. Neither
input knows the other exists, nothing recomputes a total by hand, and the header cannot
drift out of step with the rows because both come out of the same value.

It is also the phase where arithmetic mistakes stop being cosmetic. A market list showing a
stale price is annoying; a portfolio total that is wrong is the whole product failing.

---

## What Was Implemented

**Persistence**

- `HoldingRecord` — a `@Model` with `Decimal` amount and buy price, a stable `UUID`, and a
  timestamp.
- `SwiftDataPortfolioRepository` — the same shape as the watchlist repository: container
  held alongside context, `@Model` objects never leaving the file, republishing on every
  mutation.
- The schema now carries both models in one container.

**Domain**

- `Holding` — what the user entered, deliberately unaware of what it is worth.
- `PortfolioPosition` — a holding valued at the current price. Everything derived.
- `PortfolioValuation` — positions plus totals, computed in `init` so they cannot disagree.
- `AllocationSlice` — one wedge, aggregated per coin.
- Use cases: `ObserveHoldingsUseCase`, `AddHoldingUseCase`, `UpdateHoldingUseCase`,
  `RemoveHoldingUseCase`.

**Portfolio screen**

- `CombineLatest4` valuation pipeline.
- Hero header: total value, profit and loss in money and percent, weighted 24h change.
- Allocation donut (Swift Charts `SectorMark`) with a legend, coloured from
  `CoinGlyphPalette` so wedges match the coin avatars.
- Position rows with live value, P/L and share of portfolio; swipe to delete; tap to edit.

**Add / edit sheet**

- `SheetRoute` and `Router.presentedSheet`, presented from `RootView` so "Add to portfolio"
  works from Coin Detail on any tab.
- `DecimalInput` — locale-aware, strict parsing of numbers a person typed.
- `HoldingEditorViewModel` with live validation, a live current price, "use current price",
  and a live "worth now" preview.

**Tests** — 67 new, 223 total across 32 suites.

---

## The arithmetic, and the four ways it goes wrong

Every one of these has a test.

**Dividing by a zero cost basis.** An airdrop cost nothing, so profit as a percentage of
cost is infinite. `profitPct` returns `0` instead — "∞ %" is not a number a user can read,
and letting it into a total poisons every figure downstream.

**Averaging percentages instead of weighting them.** A $9,900 position up 10 % and a $100
position down 50 % is *not* down 20 %. The 24h figure reconstructs the value 24 hours ago
from each coin's own change and compares totals:

```text
valueThen = Σ amount × price ÷ (1 + change/100)
change    = (valueNow ÷ valueThen − 1) × 100
```

**A coin reported down 100 %.** That divisor is zero. The position is treated as unchanged
rather than allowed to produce an infinite "value then" that wrecks the portfolio total.

**A total computed separately from its rows.** `PortfolioValuation` computes its totals in
`init` from the positions it was given. A valuation whose header disagrees with its rows is
unrepresentable — which is the classic portfolio bug, and it cannot happen here.

There is a fifth, prevented earlier: money is `Decimal` throughout. `0.1 + 0.2` in binary
floating point is not `0.3`, and a portfolio that drifts by cents is one users notice.

---

## iOS / Swift Concepts Demonstrated

**Joining a stream to a store**

```swift
Publishers.CombineLatest4(
    observeCoins.execute(),      // loaded once
    observeQuotes.execute(),     // every tick
    observeHoldings.execute(),   // every edit
    currencySubject
)
```

Four sources with completely different cadences, and the pipeline treats them identically.
That is the payoff for making the watchlist a publisher in Phase 4: adding holdings needed
no new machinery at all.

**Sheets as data**

```swift
enum SheetRoute: Identifiable, Hashable {
    case addHolding(coinID: String?)
    case editHolding(id: UUID)
}
```

One optional on the router rather than a boolean per sheet, so two sheets cannot be
presented at once. Presenting from `RootView` means Coin Detail can offer "Add to
portfolio" without owning a copy of the sheet.

**Parsing what a person typed**

`CoinMapper` pins `en_US_POSIX` because a payload's format is fixed. User input is the
opposite problem: `1,5` means one-and-a-half in Germany and one-thousand-five-hundred
nowhere. `DecimalInput` reads the current locale's separators, normalises, then validates
the shape — because `Decimal(string:)` returns any valid *prefix*, so `"1.2.3"` would
silently become `1.2`.

**Validation in two places, deliberately**

The view model validates so Save can be disabled and the reason shown as you type. The use
case validates because it is the boundary — a future CSV import must not be able to write a
negative amount just because it did not go through the form. That is not duplication; the
two answer different questions.

**Swift Charts `SectorMark`**

```swift
SectorMark(angle: .value("Value", slice.value.doubleValue),
           innerRadius: .ratio(0.66), angularInset: 1.5)
    .foregroundStyle(by: .value("Coin", slice.label))
```

`chartForegroundStyleScale` maps each label to its coin's glyph colour, so the chart and the
rows agree without the reader consulting a legend twice. `chartBackground` puts the total in
the hole — which is the reason to use a donut rather than a pie.

**Rows per holding, wedges per coin.** Two purchases of Bitcoin are two facts the user
entered, so they stay two rows. A donut with two Bitcoin wedges reads as a bug, so
`allocationSlices()` groups by coin — and everything past the sixth collapses into "Other"
rather than a fringe of slivers too thin to label.

---

## Data Flow

```text
   user adds a holding                    PriceTicker
           │                                   │
           ▼                                   ▼
   AddHoldingUseCase                 ObserveQuotesUseCase
    (validates)                           (scan → direction)
           │                                   │
           ▼                                   │
 SwiftDataPortfolioRepository                  │
    insert → save → republish                  │
           │                                   │
           └────────────┬──────────────────────┘
                        ▼
              CombineLatest4  (+ coins, currency)
                        │
                        ▼
              PortfolioViewModel.value(…)      ← pure, nonisolated
                        │
                        ▼
               PortfolioValuation
              totals computed in init
                        │
        ┌───────────────┼────────────────┐
        ▼               ▼                ▼
   hero header    allocation donut   position rows
```

---

## Important Files Added

| Path | Purpose |
|---|---|
| `Core/Persistence/Model/HoldingRecord.swift` | The stored holding |
| `Core/Common/DecimalInput.swift` | Locale-aware, strict parsing of typed numbers |
| `Core/Navigation/SheetRoute.swift` | Every modal, as data |
| `Core/DesignSystem/Charts/AllocationDonut.swift` | `SectorMark` donut and its legend |
| `Domain/Model/Holding.swift` | What the user entered |
| `Domain/Model/PortfolioValuation.swift` | Positions, totals, allocation slices |
| `Domain/Repository/PortfolioRepository.swift` | Domain-owned contract |
| `Domain/UseCase/PortfolioUseCases.swift` | Observe / add / update / remove |
| `Data/Repository/SwiftDataPortfolioRepository.swift` | The SwiftData implementation |
| `Feature/Portfolio/PortfolioViewModel.swift` | The valuation pipeline |
| `Feature/Portfolio/HoldingEditorViewModel.swift` | Form state and validation |
| `Feature/Portfolio/HoldingEditorView.swift` | The add / edit sheet |
| `CryptoTrackerTests/PortfolioValuationTests.swift` | The arithmetic |
| `CryptoTrackerTests/PortfolioStoreTests.swift` | SwiftData CRUD and use-case validation |
| `CryptoTrackerTests/HoldingEditorTests.swift` | Decimal input and form behaviour |
| `CryptoTrackerTests/PortfolioViewModelTests.swift` | The pipeline end to end |

---

## Important Types Added

| Type | Kind | Responsibility | Why it lives there |
|---|---|---|---|
| `HoldingRecord` | `@Model final class` | One holding on disk | Core/Persistence — never leaves the data layer |
| `Holding` | `struct: Identifiable` | What the user entered | Domain — a fact, not a valuation |
| `PortfolioPosition` | `struct: Identifiable` | A holding at today's price | Domain — entirely derived, nothing stored |
| `PortfolioValuation` | `struct: Sendable` | Positions plus totals | Domain — totals computed in `init` so they cannot disagree |
| `AllocationSlice` | `struct: Identifiable` | One wedge | Domain — aggregation is a data question, colour is not |
| `SheetRoute` | `enum: Identifiable` | Every modal | Core/Navigation, beside `Route` |
| `DecimalInput` | `enum` (namespace) | Parse and render typed numbers | Core/Common — the counterpart to `CoinMapper`'s wire parsing |
| `HoldingEditorViewModel` | `@MainActor @Observable` | Form state and validation | Feature/Portfolio |
| `AllocationDonut` | `View` | The chart | DesignSystem/Charts — takes slices, knows no domain |

---

## Folder Structure Changes

No new folders. Every file landed in a directory an earlier phase established, which is the
outcome the Phase 1 structure was for.

---

## Interview Notes

**Walk me through the portfolio pipeline.**
`CombineLatest4` over the coin catalogue, the live quote stream, the stored holdings and the
selected currency. Any of them changing recomputes the whole valuation from scratch through
one pure function. A tick revalues; an edit revalues; neither input knows the other exists.

**Why recompute everything instead of patching the changed position?**
Because patching means the total and the rows are updated in two places, and eventually they
disagree. Recomputing a handful of positions costs microseconds and makes that class of bug
unrepresentable. `PortfolioValuation` computes its totals in `init` from its positions —
there is no way to construct one whose header is wrong.

**How do you compute a portfolio's 24h change?**
Not by averaging the coins' percentages — that weights a $10 position the same as a $10,000
one. The value 24 hours ago is reconstructed from each position's own change, and the two
totals are compared. There is a test with a $9,900 position up 10 % and a $100 position down
50 %: the naive average says −20 %, the right answer is about +9 %.

**What happens with a zero cost basis?**
`profitPct` returns zero rather than infinity. An airdrop is all profit in absolute terms,
which the money figure shows correctly, but "∞ %" is not readable and would poison every
total it touched. Same defence for a coin reported down 100 %, where the 24h divisor would
be zero.

**Why `Decimal` and not `Double`, concretely?**
`0.1 + 0.2 != 0.3` in binary floating point. A portfolio sums many such numbers, so the
error accumulates until the total is visibly wrong — and "the app says I have $1,204.99
instead of $1,205.00" is the kind of bug that destroys trust in a finance app. There is a
test multiplying 0.1 by 0.2 and expecting exactly 0.02.

**You parse decimals in two different ways. Why?**
Different problems. Wire data has a fixed format, so `CoinMapper` pins `en_US_POSIX` — a
device set to a comma separator must not read `"67240.50"` as six million. User input is the
opposite: a German user types `1,5` and means one and a half. `DecimalInput` reads the
current locale, normalises, and then validates the shape, because `Decimal(string:)` accepts
a valid prefix and would turn `"1.2.3"` into `1.2`.

**Why validate in the view model *and* the use case?**
The view model validates for the user — Save disabled, reason shown as you type. The use
case validates for the system — it is the boundary, and a future import or deep link must
not be able to write a negative amount just because it skipped the form. They answer
different questions, so it is not duplication.

**Why are sheets a separate enum from routes?**
A sheet has no stack, no back button and no per-tab history. Modelling both as one enum
would force every push destination switch to handle cases that can never reach it. One
optional on the router also means two sheets cannot be presented at once.

**Two purchases of the same coin: one row or two?**
Two rows — they are two facts the user entered, with different cost bases. But one donut
wedge, because a chart with two Bitcoin slices reads as a rendering bug. Rows and chart
answer different questions, so they aggregate differently.

---

## Learning Checklist

- ✅ Joining a Combine stream to a persisted store with `CombineLatest`
- ✅ `Decimal` arithmetic under continuous updates
- ✅ Deriving totals in one place so they cannot disagree with their parts
- ✅ Weighted percentage change, and the divide-by-zero cases around it
- ✅ Swift Charts `SectorMark`, `chartForegroundStyleScale`, `chartBackground`
- ✅ Sheet routing as data, with `sheet(item:)`
- ✅ Locale-aware parsing of user input, and why it differs from wire parsing
- ✅ Validation at the form and at the boundary
- ✅ SwiftData with two models in one container
- ⬜ `@AppStorage` behind a settings store (Phase 6)
- ⬜ Currency and tick interval driving the live pipelines (Phase 6)

---

## Future Improvements

- **No aggregate view per coin.** Two Bitcoin purchases are two rows; some users would want
  them merged with a blended average cost. The donut already aggregates, so the grouping
  logic exists — it is a display choice away.
- **No transaction history.** A holding is a current position, not a ledger. Buys and sells
  over time would need a different model.
- **Currency conversion is cosmetic.** Changing currency changes the symbol, not the rate —
  the app holds one price series. Real conversion needs FX rates, which the fake service
  does not carry.
- **No undo on delete.** A swipe is immediate. An undo snackbar is the usual answer.
- **The editor's coin picker is a plain list of 32.** At a few hundred coins it would need
  search.
- **Allocation has no "since" comparison.** Showing how allocation drifted over a week would
  need stored snapshots, which is a bigger feature than it sounds.
