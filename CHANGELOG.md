# Changelog

All notable changes to this project are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this
project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [Unreleased]

Phases 3–6 — see [`docs/ROADMAP.md`](docs/ROADMAP.md).

---

## [0.2.0] — 2026-08-16 — Phase 2: Models, Fake Seed, Static Market

### Added

**Data**
- Bundled `coins_seed.json` with 32 coins — money transported as decimal strings, and a
  smoothed 24-point sparkline walk per coin that agrees with its 24h change
- `MarketService` protocol and `FakeMarketService` with injectable latency, an error
  toggle, and an injectable resource name and bundle
- `CoinDTO` / `MarketSeedDTO` with explicit `CodingKeys`
- `CoinMapper` — DTO to domain, with strict locale-independent decimal parsing
- `DefaultMarketRepository`

**Domain**
- `Coin`, `Quote`, `MarketCoin`, `MarketSeed`, `Currency`, `SortOption`
- `MarketRepository` protocol (owned by the domain layer) and `LoadMarketUseCase`

**Market feature**
- `MarketState` with explicit loading / empty / loaded / error cases
- `MarketViewModel` with a pure, `nonisolated`, static row derivation
- `MarketView`: list, `.searchable`, sort menu, pull-to-refresh, navigation to coin detail

**Design system**
- `SortMenu` component and the `MarketCoin` → `CoinRowModel` presentation mapping
- Curated brand colours for all 32 seeded coins, with the hashed palette as the fallback

**Tests**
- 40 new tests (76 total, 13 suites): seed decoding, key mapping, mapper failure modes,
  service and repository behaviour, filtering, sorting and view-model state transitions

### Fixed

- `JSONDecoder.keyDecodingStrategy = .convertFromSnakeCase` converts
  `price_change_percentage_24h` to `priceChangePercentage24H` and `sparkline_7d` to
  `sparkline7D` — capitalising after digit groups — so the seed failed to decode. Replaced
  with explicit `CodingKeys`.
- `Decimal(string:)` returns any valid prefix rather than `nil`, so `"1,234.5 USD"` parsed
  as `1`. `CoinMapper` now validates the shape before parsing and pins `en_US_POSIX`.
- `Sparkline` seed data used independent per-point noise, which rendered stablecoins as
  volatile. Replaced with an AR(1) walk whose deviation scales with each coin's own 24h
  move.

---

## [0.1.0] — 2026-08-16 — Phase 1: Foundation

### Added

**Project**
- iOS 17.0 deployment target, Swift 6 language mode with strict concurrency
- `SWIFT_DEFAULT_ACTOR_ISOLATION = nonisolated`, so actor isolation is stated explicitly
- `CryptoTrackerTests` unit-test target and a shared scheme for command-line and CI runs
- Generated app icon with light, dark and tinted variants

**Design system**
- `Theme`: semantic colour roles, 4-point spacing scale, radii, component sizes, a
  Dynamic-Type-based type ramp, elevation and named animations
- 17 asset-catalog colour sets with explicit light and dark values
- Components: `CoinRow`, `CoinRowSkeleton`, `FlashingPriceText`, `PriceChangeBadge`,
  `Sparkline`, `CoinGlyph`, `CTButton`, `HeroCard`, `StatTile`, `SectionHeader`,
  `LoadingView`, `BrandSpinner`, `CoinListSkeleton`, `EmptyStateView`, `ErrorView`
- Modifiers: `ctCard`, `shimmering`, `screenBackground`, `cardShadow`, `brandGlow`,
  `hairlineBorder`
- In-app design-system gallery, reachable from Settings

**App**
- `AppTab`, `Route` and `Router` with one navigation stack per tab
- `AppEnvironment` composition root with `live()` and `preview()` factories
- Four-tab shell with placeholder Market, Watchlist, Portfolio and Settings screens, and a
  Coin Detail destination

**Core**
- `AppError` — the single error type that reaches the UI
- `MoneyFormatter` with magnitude-adaptive fraction digits, compact suffixes and signed
  values; `PercentFormatter`; `Decimal` and `View` extensions
- `PriceDirection` domain enum with a design-system presentation extension

**Tests**
- 36 tests across 8 suites: router behaviour, currency and percent formatting, decimal
  helpers, price direction, sparkline geometry, glyph palette determinism

**Documentation**
- README, CONTRIBUTING, CODE_OF_CONDUCT, SECURITY, LICENSE (MIT)
- `docs/`: ARCHITECTURE, TESTING, ROADMAP, LEARNING_NOTES, INTERVIEW_NOTES, SCREENSHOTS,
  PHASE_1_SUMMARY
- GitHub issue and pull-request templates, and an `ios-ci.yml` workflow
