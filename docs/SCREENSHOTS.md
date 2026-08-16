# Screenshots

Captured on iPhone 17 Pro. Screens are added as their phase lands.

---

## Phase 5 — Portfolio

Total value, profit and loss and a weighted 24h change in the header; an allocation donut
whose wedges take their colour from the coin glyphs, so a wedge can be matched to a row
without reading the legend; and one position row per holding with its live value, P/L and
share of the portfolio.

| Light | Dark |
|---|---|
| ![Portfolio, light appearance](screenshots/portfolio-light.png) | ![Portfolio, dark appearance](screenshots/portfolio-dark.png) |

Every figure on the screen comes out of a single `PortfolioValuation`, recomputed on each
tick and on each edit. The header cannot disagree with the rows because both are read from
the same value.

### Add a holding

![Add holding sheet](screenshots/holding-editor-dark.png)

The current price is live while the sheet is open, "use current price" fills the buy-price
field from it, and "worth now" values what you have typed at the latest tick. Save stays
disabled — with the reason shown underneath — until there is a coin and a positive amount.

---

## Phase 4 — Watchlist and coin detail

### Coin detail

The chart on the left has been open for about half a minute. Its points arrived one at a
time from the live stream and accumulate in a bounded 60-tick buffer, so it grows while you
watch it — the "7D" tab beside it plots the seeded week instead, which is full from the
moment the screen appears.

| Live ticks | Seeded 7 days |
|---|---|
| ![Coin detail, live ticks](screenshots/detail-live-light.png) | ![Coin detail, seven-day range](screenshots/detail-live-dark.png) |

Swift Charts here, hand-drawn `Path` in the row sparkline. At 46×24 points the framework's
axes and scales are pure overhead in a scrolling list; at 220 points tall they are exactly
what you want.

### Watchlist

Starred coins in the user's own order, persisted in SwiftData and priced by the same stream
as the market. Swipe to unwatch, drag to reorder — the order survives relaunch.

| Light | Dark |
|---|---|
| ![Watchlist, light appearance](screenshots/watchlist-light.png) | ![Watchlist, dark appearance](screenshots/watchlist-dark.png) |

### Stars in the market

Tapping a star does not update the row. It writes to the store, the store republishes, and
every pipeline that depends on watch state re-derives — which is why Market, Watchlist and
Coin Detail can never disagree about a star.

![Market with starred coins](screenshots/market-watchlist-light.png)

---

## Phase 3 — A market that moves

Both frames were captured from a running app, a fraction of a second apart. The tinted
washes behind the prices are live flashes: green where the last tick raised the price, red
where it lowered it. In the dark frame you can see the digits mid-roll — that is
`.contentTransition(.numericText())` animating between two values rather than swapping them.

| Light | Dark |
|---|---|
| ![Live market, light appearance](screenshots/market-live-light.png) | ![Live market, dark appearance](screenshots/market-live-dark.png) |

Details worth noticing:

- **The flash and the badge disagree, correctly.** Bitcoin's price cell flashes red in the
  dark frame while its badge reads +2.34 %. The flash reports the *last tick*; the badge
  reports *24 hours*. They measure different things.
- **The stablecoins hold.** USDT and USDC sit at $1.00 with flat sparklines while Solana
  swings 5–8 %. Drift scales with each coin's own 24h move, so quiet coins stay quiet.
- **The Live badge.** Its dot pulses while the ticker runs and goes grey when the app
  leaves the foreground — without it, a paused market and a flat one look identical.

---

## Phase 2 — The market list

32 coins from the bundled seed: rank, brand-coloured glyph, ticker and name, a 7-day
sparkline, the price and its 24h change. Every colour comes from the asset catalog, so
light and dark are defined together rather than patched afterwards.

| Light | Dark |
|---|---|
| ![Market, light appearance](screenshots/market-light.png) | ![Market, dark appearance](screenshots/market-dark.png) |

Stablecoins draw as flat lines rather than noise: the sparkline treats movement below
0.1 % of a series' own magnitude as flat, because normalising `min…max` to full height
turns a 0.03 % drift into a mountain range.

### Search

Case- and diacritic-insensitive matching against both name and ticker. Searching "coin"
finds Bitcoin, USD Coin, Dogecoin, Bitcoin Cash, Litecoin and Filecoin.

![Market search](screenshots/market-search-dark.png)

Debouncing arrives in Phase 3, along with the price stream that makes it matter.

---

## Phase 1 — Foundation

### Design system gallery

Settings → Design system. A living style guide shipped inside the app: every component
rendered together, on a real device, in the real appearance, at the user's real Dynamic
Type size.

It is not decoration — it caught two genuine bugs during Phase 1. A market row whose name
column collapsed to a one-character-per-line sliver when the price ran long in a locale
that renders USD as `US$`, and a "flat" sparkline drawn as a mountain range because
normalising `min…max` amplifies a 0.004 % drift to full height.

| Light | Dark |
|---|---|
| ![Design system gallery, light appearance](screenshots/design-system-light.png) | ![Design system gallery, dark appearance](screenshots/design-system-dark.png) |

### Settings

![Settings](screenshots/settings-light.png)

Preferences arrive in Phase 6; what ships now is the gallery link and an about section.

---

## Coming next

| Phase | Screens |
|---|---|
| 6 | Settings with currency, tick interval and appearance |
