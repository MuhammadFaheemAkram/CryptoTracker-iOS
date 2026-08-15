# Contributing

Thanks for taking an interest. CryptoTracker is a learning-focused portfolio project, so
contributions that make the code clearer or the explanation better are just as welcome as
new features.

---

## Getting set up

Requires **Xcode 26** or later (iOS 17.0 deployment target, Swift 6 language mode).

```bash
git clone <repo-url>
cd CryptoTracker
open CryptoTracker.xcodeproj
```

No package resolution, no API keys, no signing configuration. The app is fully offline.

---

## Before you open a pull request

1. **It builds.**
   ```bash
   xcodebuild build -scheme CryptoTracker -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
   ```
2. **Tests pass.**
   ```bash
   xcodebuild test -scheme CryptoTracker -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
   ```
3. **New logic has tests.** Anything with a branch in it — formatting rules, valuation
   maths, a Combine operator chain — should have a case pinning the behaviour.
4. **Docs keep up.** If you change a layer boundary, update `docs/ARCHITECTURE.md`. If you
   add a Combine pipeline, add it to `docs/COMBINE_PIPELINES.md`.

---

## Code conventions

**Architecture** — follow the layering in [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md).
The short version:

- Views render state and send intents. No business logic in a `body`.
- View models are `@Observable`, expose read-only state, and take intents as methods.
- Repository protocols live in the domain layer; implementations live in data.
- Keep DTO / `@Model` / domain / display models separate, with mappers between them.
- Navigation goes through `Route` and `Router`. Detail screens are never tab roots.
- Every async surface models loading / success / empty / error explicitly.

**Concurrency** — `@MainActor` on UI-facing types, `Sendable` on shared value types.
Combine for streams over time; `async`/`await` for one-shot work.

**Design system** — no raw hex values, and no magic numbers for spacing or radii. If a
token is missing from `Theme`, add it there rather than inlining a number. Components take
display models, never domain types.

**Comments** — explain a decision, not the syntax. `// increment i` adds nothing;
`// FNV-1a rather than hashValue, which Swift seeds per process` earns its line.

**File headers** — match the existing style:

```swift
//
//  FileName.swift
//  CryptoTracker
//
//  Created by BitFuse on DD/MM/YYYY.
//
```

---

## Commit messages

[Conventional Commits](https://www.conventionalcommits.org/): `<type>(<scope>): <message>`

```text
feat(market): add sort by 24h change
fix(portfolio): correct profit percentage for zero cost basis
refactor(core): extract price formatting into MoneyFormatter
docs(project): document the combine pipelines
test(prices): cover debounce coalescing
```

Types: `feat`, `fix`, `refactor`, `docs`, `test`, `chore`, `style`, `perf`.

Keep the subject in the imperative mood and under ~72 characters.

---

## Reporting bugs and requesting features

Use the issue templates in `.github/ISSUE_TEMPLATE/`. For a bug, the single most useful
thing you can include is the exact steps and what you expected instead.
