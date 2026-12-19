# Phase 7A Summary — The Real API

> Commit: `feat(api): connect cryptotracker to the real API` (branch `feature/api-binding`)

---

## Phase Goal

The six phases ran on a fake market: a 32-coin seed in the bundle, prices moved by a random
walk, and a portfolio of "holdings" (one amount, one buy price) that lived only on the phone.
7A replaces all of that with the CryptoTracker API (`cryptotracker-api`, the 10th backend),
with the Android app's 7A as the spec:

- the **market** (catalogue, prices, charts, exchange rates) comes from the server, and works
  without an account;
- **"Sign in to sync"** in Settings: the watchlist, the portfolio and two settings follow the
  account across devices;
- the portfolio becomes a **ledger of transactions** (Buy / Sell / Transfer in, with fee,
  currency, date and note), valued with **FIFO** exactly as the server values it;
- **SwiftData stays the source of truth for every screen**: every change works offline and is
  synced later.

The iOS-specific parts, from the API's roadmap: `URLSession` behind the existing
`MarketService` and the `CurrentValueSubject`; tokens in the Keychain; the server URL from an
untracked `.xcconfig`; the drag-to-reorder watchlist mapped straight onto the server's
positions; `Decimal` money needing no change.

---

## What Was Implemented

**Networking and configuration (`Core/Networking/API`, `Config/`)**

- `APIClient` (`@MainActor`, `URLSession`): `APIRequest.get/json/bodyless/form`, the bearer
  token, a single shared refresh (`refreshTask`), a refused refresh ending the session as
  *expired*, `.reloadIgnoringLocalCacheData`, and `error(from:statusCode:retryAfterSeconds:)`
  turning the API's error body into one sentence ("Too many requests. (Try again in 3 min.)").
- DTOs for the market, FX, auth, watchlist, settings and transactions, matching the server's
  contract (camelCase, money as text). `WatchlistMoveDTO` always writes `afterCoinId` (null =
  the top); `TransactionUpdateDTO` always writes `note` (null clears it).
- `APIConfiguration`: environment variable → `Info.plist` (`CryptoTrackerAPIBaseURL`, filled
  from `Config/CryptoTracker.xcconfig`, which `#include?`s the git-ignored
  `Config/Local.xcconfig`) → `http://127.0.0.1:8096/v1/`. `NSAllowsLocalNetworking` lets the
  simulator use plain HTTP to the Compose stack and nothing else.

**Market**

- `APIMarketService` behind the same `MarketService` protocol; `DefaultMarketRepository` maps
  `/v1/market/coins` into the existing `MarketSeed` (an empty catalogue is an error, not a
  blank screen) and loads charts.
- `PriceTicker` now **polls** `/v1/market/quotes` at the Settings interval, behind the same
  `quotes` publisher: an answer with an older `seq`, or a quote older than the one held, is
  never applied; a failed poll keeps the last prices (`lastError`); a pulse while a poll is on
  its way is skipped; starting polls at once.
- Coin Detail: Live (the server's last hour + every polled price), 1D, 7D, 1M, 1Y, a stale-price
  label, a chart error with Retry, and "You hold …" with *Add transaction*.
- Real currency conversion: `SwiftDataFxRepository` keeps the server's ECB rates per day;
  `ObserveDisplayCurrencyUseCase` gives every screen a `DisplayCurrency` (1 USD = rate ×
  currency), falling back to dollars (and saying so in Settings) until a rate is known.

**Portfolio: holdings become transactions**

- `TransactionRecord` and `FxRateRecord` (SwiftData, lightweight migration) and
  `LegacyHoldingsMigration`: each holding becomes a `BUY` with the **same UUID**, USD, pending.
- `Ledger` mirrors the server's FIFO replay (time, then coins in before coins out, then id;
  an oversell refused at any moment; half-even, 18 places) with `DecimalMath` over
  `NSDecimal…` functions. `PortfolioCalculator` converts each transaction with its own day's
  rate (the server's factor rule), replays, and values the result.
- The portfolio shows one row per coin, a **Sold** section for coins sold completely, realised
  and unrealised profit, the pending count and a note when a rate is missing. A coin's history
  screen (`CoinHistoryView`) lists its transactions, with Buy / Sell.
- The editor (`TransactionEditorView`): type, coin, amount, price (*Use current price*), fee,
  currency (only those with a known rate), date (never more than a minute ahead), note (500
  max), a live total, and `TransactionValidator` checking every server rule before saving,
  including "You held 0.5 then, so you can't sell 1".

**Accounts and sync**

- `KeychainTokenStore`, `AuthSession` (`guest` / `signedIn` / `expired`), `InstallationID`,
  `AuthRepository` (login with the installation id, sign-up, logout) and the Sign in / Sign up
  sheet; an Account section in Settings (status line, *Sync now*, sign out with a confirmation,
  *Sign in again* when the session expired).
- Sync states on `WatchItem` (`pendingAdd`, `synced`, `pendingRemove`, plus `movedAt` for a
  drag) and `TransactionRecord` (`pendingCreate/Update/Delete`); `SyncBook` remembers the merge,
  the settings fields changed here, the last sync and the last problem.
- `SyncEngine`: merge (first sign-in only) → push (unstars and stars oldest first, drags,
  creates in replay order, deletes in reverse, updates, settings per field) → pull (watchlist,
  every transaction page, settings). Debounced 400 ms after every change; also after sign-in,
  on *Sync now*, and when the app returns to the foreground.

**Tests: 339 in 51 suites** (Phase 6 ended at 239 in 37). The old suites were ported (the
random-walk ticker tests became poller tests, the holding tests became ledger tests), and 7A
added the server's 312 FIFO ledgers, the API's contract examples, the token refresh against a
stub `URLProtocol`, the sync engine and sign-in against `FakeAccountServer`, the validator and
the editor.

---

## Findings

1. **Polling, not a simulated walk, until 7B** (the same choice as Android). A walk would show
   prices the server never sent. Polling uses the same `PriceTicker` surface, and the server's
   `seq` already protects against answers arriving out of order. 7B swaps the poll for the
   WebSocket behind the same `CurrentValueSubject`.

2. **Swift's `Decimal` is 38 digits; the server's is 80.** 309 of the 312 server-made ledgers
   match to the 18th decimal. In 3 random ones, with money in the billions *and* 18 decimals,
   an intermediate product like `cost × remaining` needs more than 38 digits, and the last
   decimal ends one unit off. The test pins exactly those 3 cases and exactly that difference,
   and fails on anything else; screens show 2 decimals. A big-decimal type for 1e-18 of a
   dollar would be complexity nobody benefits from.

3. **Drags are sent as "after the coin now before it", worked out when the sync runs.** The
   server stores positions as a gap-numbered order and takes `POST …/move {afterCoinId}`. The
   phone records only *that* a coin was dragged (`movedAt`); the neighbour is read from the
   phone's order at push time, oldest drag first. Two quick drags of one coin send one move,
   and a neighbour moved by an earlier drag is already in place.

4. **New stars go at the end, as this app always added them.** The server's `PUT` appends, so
   no move is needed for a new star. At the first sign-in, the import sends the stars in the
   person's order, so their drags need no moves either.

5. **The holding's UUID is kept** (Android made new ones). Keeping it makes the migration
   idempotent: run twice, or after the app was killed halfway, it can't create a duplicate.

6. **A sync asked for while one was finishing could be lost** (found by a test). The run loop
   checked "was another sync requested?", then `syncNow` cleared `currentRun` only after
   `await run.value` returned. A request landing in that gap set a flag nobody would read. The
   run now clears `currentRun` itself in the same main-actor step as its last check.

7. **"…wasn't saved: That sells more than you held.."** (found by a test). The server's
   sentences end with a full stop; the engine added another. `SyncEngine.reason` strips it.

8. **Who signs in decides what happens to the phone's data.** A guest → merge (import). The
   same person again → keep and send their unsent changes. Someone else → clear the previous
   account's data after any running sync, never upload it. A failed who-am-I puts the phone
   back as it was: half signed in is worse than not signed in.

9. **Safe defaults in the composition root.** `AppEnvironment()` uses in-memory token and
   account stores; only `live()` uses the Keychain. Tests and previews build environments all
   the time and must never read or overwrite a real sign-in.

10. **A chosen currency without a rate is shown in dollars, labelled.** The old app relabelled
    dollar amounts with the chosen symbol; showing "€" without a rate is exactly the bug 7A
    removes. The settings test that expected yen at launch now seeds a yen rate first, as any
    earlier launch would have stored one.

11. **Signing out asked nothing** (found while checking against Android). It deletes the
    account's data from the phone, including changes that never reached the server. Settings
    now asks first, in an `.alert` (inside a `List` on iOS 26 a `confirmationDialog` can point
    its popover at the wrong row). When changes are waiting, the message says how many will be
    lost.

12. **Mutation check: 12 of 12 deliberate bugs caught,** each by the test written for it, and
    the source restored after each:

    | Bug put in | Caught by |
    |---|---|
    | A partial sale costs the whole lot | the FIFO partial-lot test and the 312 server ledgers |
    | Replay order puts outflows first | the server ledgers |
    | Converting to dollars multiplies instead of divides | 4 FX tests (a euro purchase on its own day, the fallback rate) |
    | No "shown in dollars" flag without a rate | the two fallback tests |
    | The ticker accepts an older `seq` | "prices never go backwards" |
    | Every 401 refreshes on its own | three failing requests share one refresh |
    | `storeIfUnchanged` ignores later edits | an edit made during the upload stays pending |
    | Deletes in replay order | the sale is deleted before the purchase it needed |
    | Every drag moves to the top | "after the coin now before it", read when sent |
    | A session end doesn't stop the sync | "sign in again", nothing dropped (2 tests) |
    | No minute of clock slack | a date more than a minute ahead is refused |
    | The rerun race back | a sync asked for while one runs runs again afterwards |

---

## iOS / Swift Concepts Demonstrated

- **One actor instead of locks.** `APIClient`, `AuthSession` and `SyncEngine` are
  `@MainActor`. "Only one refresh" is `if let refreshTask { return try await refreshTask.value }`;
  "only one sync" is `currentRun`. Reentrancy at each `await` is why the refresh re-checks
  whether another request already got new tokens.
- **`Decimal` arithmetic with a rounding mode.** `+`/`*` on `Decimal` round however they like;
  `NSDecimalMultiply(…, .bankers)` is the server's HALF_EVEN, and `NSDecimalRound` to 18
  places matches the API's money columns.
- **`.xcconfig` → `Info.plist` → code**, with `#include?` for an optional, untracked override
  and `http:/$()/` because `//` starts a comment in an `.xcconfig`.
- **Keychain items** (`kSecClassGenericPassword`, `AfterFirstUnlockThisDeviceOnly`) for
  tokens, never `UserDefaults`.
- **SwiftData lightweight migration** for new models and defaulted properties, plus a
  one-off data migration in code for the change SwiftData can't infer.
- **Testing `URLSession` with a stub `URLProtocol`**, including three overlapping requests
  sharing one refresh.

---

## Data Flow

```text
  Market (no account)                          Account (signed in)
  ───────────────────                          ───────────────────
  /v1/market/coins ─▶ DefaultMarketRepository   screen ─save─▶ SwiftData row (pending) ─▶ screen
  /v1/market/quotes ─▶ PriceTicker (poll, seq)                       │ onLocalChange
  /v1/market/coins/{id}/chart ─▶ Coin Detail                         ▼
  /v1/fx, /v1/fx?date= ─▶ FxRateRecord               SyncEngine: merge → push → pull
              │                                                      │
              ▼                                      APIAccountService ─▶ APIClient ─▶ /v1/me/…
  DisplayCurrency ─▶ every price on screen                           │
                                                     SwiftData row (synced) ─▶ screen
```

---

## Verification

- `xcodebuild test`: **339 tests in 51 suites pass**, three runs in a row, in about 2.5 s.
- **Upgrade from the old app** (simulator, iPhone 17 Pro, Compose on 8096): the `main` build
  installed fresh, 0.5 BTC at 58,000 and 10 SOL at 120 added, stars SOL, BTC, ETH. The 7A build
  installed over it: both holdings became `BUY` transactions marked *Not synced yet*, cost
  basis exactly 30,200, stars kept in their order.
- **Market:** prices equal the server's Coinbase quotes (BTC 46,246, ETH 1,544, SOL 58.91),
  *Live* shown. In euros, Tether showed €0.9334 = server price × 0.93423 (the ECB rate of
  2026-12-18).
- **Charts:** *Live* 59 points (the last hour plus the session); 1M the server's 180 buckets
  plus the live price, the first close 63,135.26 × 0.93423 = the €58,982.85 shown.
- **First sign-in** (you signed in as the demo account, which was empty): the server then
  held both purchases with the phone's own ids, and the stars in the order SOL, BTC, ETH. The
  account's saved USD won over the phone's EUR, as designed (the account had settings).
- **Round trips:** a sale of 0.2 BTC at 47,000 reached the server within a second; dragging
  ETH to the top and unwatching BTC gave the server `[ethereum, solana]`. Changed on the server
  as a second device (XRP starred to the top, currency GBP), *Sync now* brought both: XRP
  first, prices in pounds.
- **Sign-out:** the confirmation appeared; after it the watchlist and portfolio were empty.
- The demo account was put back as it was (no stars, no transactions, USD).

---

## Important Files Added

- `Config/CryptoTracker.xcconfig`, `Config/Local.xcconfig.example`, `Config/CryptoTracker-Info.plist`
- `Core/Networking/API/`: `APIClient`, `APIConfiguration`, `APIDate`, `MarketDTOs`, `AccountDTOs`
- `Core/Networking/AccountService.swift`, `OfflineAccountService.swift`
- `Core/Auth/`: `TokenStore`, `AuthSession`, `AuthRepository`
- `Core/Sync/`: `SyncEngine`, `SyncBook`
- `Core/Persistence/`: `Model/TransactionRecord`, `Model/FxRateRecord`, `Model/SyncState`,
  `LegacyHoldingsMigration`
- `Domain/Ledger/`: `Ledger` (+ `DecimalMath`), `TransactionValidator`
- `Domain/Portfolio/PortfolioCalculator`, `Domain/Model/`: `Transaction`, `ExchangeRates`,
  `ChartRange`; `Domain/UseCase/CurrencyUseCases`, `Domain/Repository/FxRepository`
- `Data/Mapper/TransactionMapper`, `Data/Repository/SwiftDataFxRepository`
- `Feature/Account/SignIn*`, `Feature/Portfolio/TransactionEditor*`, `CoinHistory*`
- Tests: `API/APIClientTests`, `API/ContractFixturesTests`, `Ledger/LedgerVectorsTests`,
  `Ledger/ExchangeRatesTests`, `Sync/SyncEngineTests`, `TransactionEditorTests`,
  `Support/FakeAccountServer`, `Resources/ledger_vectors.json`, `Resources/contract/`

Removed: `Holding`, `HoldingEditorView`, `HoldingEditorViewModel`, `HoldingEditorTests`.

## Important Types Added

- `APIClient`, `APIRequest`, `APIMarketService`, `APIAccountService`: the wire.
- `AuthTokens`, `KeychainTokenStore`, `Account`, `SessionState`, `AuthSession`, `AuthRepository`.
- `Transaction`, `TransactionType`, `Ledger` (`Entry`, `Lot`, `Position`, `Oversold`),
  `PortfolioCalculator`, `TransactionValidator`, `TransactionForm`.
- `ExchangeRates`, `DisplayCurrency`, `ChartRange`.
- `SyncState`, `SyncBook`, `SyncStatus`, `SyncEngine`, `WatchlistSyncStore`,
  `TransactionSyncStore`.

## Folder Structure Changes

```
Config/                                   new: xcconfig, Info.plist, Local.xcconfig.example (+ your untracked Local.xcconfig)
CryptoTracker/Core/Networking/API/        new
CryptoTracker/Core/Auth/, Core/Sync/      new
CryptoTracker/Domain/Ledger/, Portfolio/  new
CryptoTracker/Feature/Account/            new
CryptoTrackerTests/API, Ledger, Sync, Resources   new
```

## Interview Notes

- "Same answer as the server" is a test, not a promise: the server exported 312 ledgers from
  its own code; the phone replays them digit for digit, and the one known difference
  (38-digit `Decimal`) is pinned, not hidden.
- Offline-first means the local store is the truth for the UI and the server is a peer: every
  write is local and instant, and a sync engine reconciles later with explicit states.
- Order matters on the wire: a purchase before the sale it pays for, a sale deleted before its
  purchase, a drag computed from the order at send time.
- A refresh token rotates; two refreshes racing log the person out. Share one in-flight
  refresh.
- On sign-in, decide whose data the phone holds before syncing anything.

## Learning Checklist

- [x] Call a REST API with `URLSession`: JSON, forms, bearer tokens, error bodies, Retry-After.
- [x] Keep tokens in the Keychain and refresh them once for any number of failing requests.
- [x] Configure the server URL per machine with an untracked `.xcconfig`.
- [x] Replace a simulated stream with real polling behind the same Combine publisher.
- [x] Do exact money arithmetic with `Decimal` and a rounding mode, and prove it against the server.
- [x] Migrate SwiftData data in code where a lightweight migration can't.
- [x] Build a two-way sync with per-row states, ordering rules and conflict handling.
- [x] Test `URLSession` with a stub `URLProtocol` and a sync engine with an in-memory server.

## Future Improvements

- 7B: the WebSocket stream (`URLSessionWebSocketTask`) behind the same publisher, price alerts,
  the notification inbox, push on the simulator as far as it allows.
- Background refresh (`BGTaskScheduler`) for the sync while the app isn't open.
- A big-decimal type, only if amounts ever need more than 38 significant digits.
