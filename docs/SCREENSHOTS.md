# Screenshots

Every screen, captured from the running app on an iPhone 17 Pro. Nothing here is a mockup —
the prices differ between frames because the market was moving while they were taken.

---

## Market

Rank, brand-coloured glyph, ticker and name, a 7-day sparkline, the live price and its 24h
change. The tinted washes behind the prices are **live flashes** — green where the last tick
raised the price, red where it lowered it. The "Live" badge pulses while the ticker runs.

| Light | Dark |
|---|---|
| ![Market, light appearance](screenshots/market-light.png) | ![Market, dark appearance](screenshots/market-dark.png) |

Two details worth noticing:

- **Stablecoins hold.** USDT and USDC sit at $1.00 with flat sparklines while Solana swings
  5–8 %. Drift scales with each coin's own 24h move, and the sparkline treats sub-0.1 %
  movement as flat rather than amplifying it to full height.
- **The flash and the badge can disagree, correctly.** A cell can flash red while its badge
  reads +2.5 %: the flash reports the *last tick*, the badge reports *24 hours*.

### Search

Debounced, and case- and diacritic-insensitive against both name and ticker. Searching
"coin" finds Bitcoin, USD Coin, Dogecoin, Bitcoin Cash, Litecoin and Filecoin.

![Market search](screenshots/market-search-dark.png)

---

## Coin detail

The live chart is built from ticks accumulated since the screen opened, in a bounded
60-point buffer — it grows while you watch it. The 7D tab plots the seeded week instead, so
there is something to look at immediately.

| Live ticks (buffer full) | Seeded 7 days |
|---|---|
| ![Coin detail, live ticks](screenshots/detail-live-light.png) | ![Coin detail, seven-day range](screenshots/detail-week-light.png) |

Swift Charts here, hand-drawn `Path` in the row sparkline: at 46×24 points the framework's
axes and scales are pure overhead in a scrolling list; at 220 points tall they are exactly
what you want.

![Coin detail, dark appearance](screenshots/detail-live-dark.png)

---

## Watchlist

Starred coins in the user's own order, persisted in SwiftData and priced by the same stream
as the market. Swipe to unwatch, drag to reorder — the order survives relaunch.

| Light | Dark |
|---|---|
| ![Watchlist, light appearance](screenshots/watchlist-light.png) | ![Watchlist, dark appearance](screenshots/watchlist-dark.png) |

Tapping a star does not update the row. It writes to the store, the store republishes, and
every pipeline that depends on watch state re-derives — which is why Market, Watchlist and
Coin Detail can never disagree about a star.

---

## Portfolio

Total value, profit and loss and a value-weighted 24h change in the header; an allocation
donut whose wedges take their colour from the coin glyphs, so a wedge can be matched to a
row without reading the legend; and one row per holding with its live value, P/L and share
of the portfolio.

| Light | Dark |
|---|---|
| ![Portfolio, light appearance](screenshots/portfolio-light.png) | ![Portfolio, dark appearance](screenshots/portfolio-dark.png) |

Every figure comes out of a single `PortfolioValuation`, recomputed on each tick and each
edit. The header cannot disagree with the rows because both are read from the same value.

### Add a holding

| Light | Dark |
|---|---|
| ![Add holding sheet, light](screenshots/holding-editor-light.png) | ![Add holding sheet, dark](screenshots/holding-editor-dark.png) |

The current price is live while the sheet is open, "use current price" fills the buy-price
field from it, and "worth now" values what you have typed at the latest tick. Save stays
disabled — with the reason shown underneath — until there is a coin and a positive amount.

---

## Settings

Currency, live-update interval and appearance. Each picker writes one value to the settings
store; nothing here tells another screen to update.

| Light | Dark |
|---|---|
| ![Settings, light appearance](screenshots/settings-light.png) | ![Settings, dark appearance](screenshots/settings-dark.png) |

Changing the currency reformats every price in the app immediately, with no reload —
currency is an input to each screen's pipeline, so a new value simply re-derives the rows.
Setting the interval to *Paused* stops the ticker and greys the Live badge, and the choice
survives backgrounding: returning to the foreground does not override it.

---

## Design system gallery

A living style guide, shipped inside the app at Settings → Design system. Every component
rendered together, on a real device, in the real appearance, at the user's real Dynamic Type
size.

| Light | Dark |
|---|---|
| ![Design system gallery, light](screenshots/design-system-light.png) | ![Design system gallery, dark](screenshots/design-system-dark.png) |

It is not decoration — it caught two real bugs during Phase 1. A market row whose name
column collapsed to a one-character-per-line sliver when the price ran long in a locale that
renders USD as `US$`, and a "flat" sparkline drawn as a mountain range because normalising
`min…max` amplifies a 0.004 % drift to full height.
