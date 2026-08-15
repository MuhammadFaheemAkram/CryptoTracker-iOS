# Changelog

All notable changes to this project are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this
project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [Unreleased]

Phases 2–6 — see [`docs/ROADMAP.md`](docs/ROADMAP.md).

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
