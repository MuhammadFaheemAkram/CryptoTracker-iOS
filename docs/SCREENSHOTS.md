# Screenshots

Captured on iPhone 17 Pro. Screens are added as their phase lands.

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
| 3 | Live prices: rows flashing green and red as the ticker moves them |
| 4 | Watchlist, and coin detail with its Swift Charts price chart |
| 5 | Portfolio with live totals and the allocation donut |
| 6 | Settings with currency, tick interval and appearance |
