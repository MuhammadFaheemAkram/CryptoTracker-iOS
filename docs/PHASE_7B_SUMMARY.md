# Phase 7B Summary — Live Stream, Alerts and Push

> Commit: `feat(api): live stream, price alerts and push (Phase 7B)` (branch `feature/api-binding`)

---

## Phase Goal

7A put the app on the CryptoTracker API, with prices polled every few seconds. 7B finishes
the API work, with the Android app's 7B as the spec:

- **prices over a WebSocket** (`GET /v1/ws`, stream protocol v1), behind the same
  `CurrentValueSubject` every screen has read since Phase 3, with REST polling kept only as
  the fallback while the stream can't deliver;
- **price alerts** that the server watches (also while the phone sleeps), a **notifications
  list**, a bell with the unread count, and an **in-app banner** when one fires;
- **push handling**: a tapped notification opens its coin, and the device is registered with
  the server.

The iOS line in the API's roadmap: `URLSession` and `URLSessionWebSocketTask` behind the
existing `MarketService` and the `CurrentValueSubject`; push on the simulator checked as far as
the simulator allows.

---

## What Was Implemented

**The stream (`Core/Stream`)**

- `StreamMessages`: `ServerMessage` (hello, snapshot, quotes, heartbeat, closing, authed,
  auth_expired, alert, error, pong, and `unknown` for a type a newer server adds) and
  `ClientMessage` (subscribe all at a throttle, unsubscribe, auth with a token or an explicit
  `null`).
- `StreamConnector` / `StreamSocket`: `URLSessionStreamSocket` turns a
  `URLSessionWebSocketTask` and its delegate into an ordered `AsyncStream<StreamEvent>`
  (opened, text, closed, failed); `SilentStreamConnector` is the safe default for previews.
- `MarketStream` (`@MainActor`): one connection loop. After every hello it sends the
  subscription and the token, then only changes. Reconnects wait for the server's
  `closing.retryMs`; `retryMs: null` means *gave up* (prices by REST until the next start);
  otherwise a 1 s, 2 s, 4 s … 30 s backoff with equal jitter, reset after a connection that said
  hello. A watchdog drops a connection silent for 2 × the heartbeat. `auth_expired` asks
  `APIClient` for a fresh token (the same single refresh as REST); the new token reaches
  `AuthSession`, whose change sends `auth` again. Clock and jitter are injected.
- `PriceTicker` now owns a `LiveQuoteStream`: stream batches go through the same `seq` guard
  and merge as polls. The REST poll runs only while the stream is reconnecting or gave up, and
  never while Paused. Paused stays connected but unsubscribed, so alerts still arrive. The
  background closes the socket.
- `LiveStatus` and the Market's chip: Connecting, Live, Reconnecting, Delayed (more than half
  the quotes stale, or gave up), Paused.

**Alerts and notifications**

- `AlertsService` / `APIAlertsService`: alerts CRUD, the notifications page, read, read-all,
  `PUT /me/devices/{installationId}`.
- Domain: `PriceAlert`, `AlertKind` (above / below a price, up / down % in 24 h),
  `AlertStatus`, `AlertDraft`, `AppNotification`, `NotificationsPage`, and `AlertRules` (the
  server's limits with Android's messages: "Enter a price", "At least 0.01 %", "A coin can fall
  at most 99 %", "At most 1,000 %").
- `AlertMapper`: only the fields of the alert's family are sent; money as the server's text,
  a percentage kept to 2 decimals.
- `AlertsRepository` (online only, see Findings): the list (`nil` until loaded), the server's
  limit, the unread count from a one-item page, `fired` for the banner, `claimForDisplay(id)`
  with a bounded memory of 200 ids, and everything forgotten when the account changes.
- Screens: **Price alerts** (watching toggle, swipe to delete with a confirmation, "3 of 50"),
  **New alert** sheet (coin, kind, price and currency or percentage, Repeat, "BTC is at … now",
  Use current price), **Notifications** (unread dots, paging, Mark all read, a tap opens the
  coin). "Set price alert" on Coin Detail (sign-in first for a guest), Alerts rows in Settings,
  and a **bell** with the count on the Market.
- `AlertCenter`: the banner shown over any screen for 6 s (swipe up to dismiss); *View* opens
  the coin and marks it read. `Router.openCoinFromAlert` closes a sheet in the way and never
  stacks a second copy of the coin already on top.

**Push (`Core/Push`)**

- `AppDelegate` via `@UIApplicationDelegateAdaptor`, so the notification center's delegate is
  set during launch (a tap that launches the app is delivered then).
- `PushCenter` (`UNUserNotificationCenterDelegate`, completion-handler variants): in the
  foreground, a push whose notification the stream already showed is not shown again; a tap
  opens the coin (or the list for a "3 price alerts" push) and marks it read. A tap that
  arrives before the app is built waits in `pendingTap`.
- Permission is asked once, right after the first alert is saved.
- `PushRegistrar`: on sign-in and on every return to the app, at most once a day unless the
  fingerprint (who, token, versions, locale, time zone) changed. `pushToken` is `null`: see
  Findings. `PushTokenSource` is where a push service plugs in.

---

## Findings

1. **No APNs, so no push token, and that's fine for this build.** A real token needs a paid
   Apple developer account. The device is still registered (`pushToken: null`), so the server
   knows the installation, its locale and time zone. Every alert reaches an open app over the
   stream, and `xcrun simctl push` delivers payloads shaped like the server's
   (`push_delivery.py`) to test presentation and taps. The same choice as RoamReady and
   DevJourney. Adding Firebase later is one `PushTokenSource`.

2. **Alerts are online only, unlike everything else in the app.** The watchlist and ledger are
   offline-first because the phone is where they're used. An alert is a request for the server
   to watch something: queued on a phone without network it would look saved while nobody
   watches it. So a failure says so, and the phone-made UUID still makes a retry safe (the
   server answers 200 for the same id).

3. **One alert, two deliveries.** A fired alert arrives on the stream at once and as a push a
   moment later. Both paths ask `claimForDisplay(id)`; only the first shows it. The list
   claims the ids it loads too, so an old push for something already seen stays quiet.

4. **Only the server's frames prove the connection is alive.** The watchdog is re-armed by
   frames from the server, never by the phone's own sends: a dead socket accepts writes
   happily. A test pins it (a send at 20 s doesn't save a socket silent for 30 s).

5. **A guest never sends `auth: null`.** Every connection starts signed out, so the token is
   sent only when it differs from what *this connection* was told. `auth: null` goes only to
   sign out a connection this phone signed in. (Mutant 5 of the check below.)

6. **The delete confirmation lowercased the currency** (found in the live check): the message
   was built with `target.lowercased()`, which turned "Above US$1,000.00" into
   "above us$1,000.00". It now reads "Ethereum · Above US$1,000.00".

7. **The banner can be missed while a sheet closes or a system prompt is up.** The first alert
   fired while the New alert sheet was closing and the permission prompt then covered the app;
   the bell still counted it, and the notification is in the list. A 6-second banner is a hint,
   not the record.

8. **Mutation check: 14 of 14 rules caught.** Each broken on its own, the suite rebuilt and run:

   | Rule broken | Caught by |
   |---|---|
   | Backoff capped at 30 s | Backoff: 1 s, 2 s, 4 s … capped at 30 s |
   | Nothing sent before the hello | Nothing is sent before the hello |
   | Any server frame resets the silence timer | Silence for twice the heartbeat drops the socket |
   | `retryMs: null` = give up | closing with retryMs null: give up |
   | `auth` sent only on a change | Starting connects; after the hello it subscribes |
   | Poll only while the stream can't deliver | Starting connects the stream … and doesn't poll |
   | Delayed only when *more* than half are stale | Live becomes Delayed when more than half … |
   | Each notification shown once | Each notification id is claimed once |
   | The account change forgets the list | Signing out forgets the previous person's alerts |
   | A fall of at most 99 % | A percentage: 0.01 to 1000 up, at most 99 down |
   | A price alert sends no percentage | A price alert sends only price and currency |
   | No duplicate coin from an alert | Opening a coin from an alert doesn't stack it twice |
   | The device is re-sent after a day | Coming back the same day sends nothing |
   | A push the stream showed isn't shown again | A push the stream already showed isn't shown again |

---

## iOS / Swift Concepts Demonstrated

- `URLSessionWebSocketTask` with a `URLSessionWebSocketDelegate`, bridged to an
  `AsyncStream` so a socket is read with `for await`.
- A reconnect loop in a `Task`: cancellation as the stop signal, `any Clock<Duration>` injected
  for tests, equal-jitter backoff.
- Main-actor isolation as the concurrency design: socket events, setting changes and token
  changes handled one at a time without locks.
- Combine at the seams: `combineLatest` + `removeDuplicates` for "the token the stream should
  use", `PassthroughSubject` for fired alerts, `CurrentValueSubject<[PriceAlert]?>` where `nil`
  means "not loaded".
- `UNUserNotificationCenterDelegate` under Swift 6: `nonisolated` methods, a `Sendable` value
  read first, `nonisolated(unsafe)` for UIKit's handler, `MainActor.assumeIsolated` on main.
- `@UIApplicationDelegateAdaptor` in a SwiftUI app, for what SwiftUI has no hook for.
- An overlay above every tab and screen for the in-app banner, with a timed dismissal `Task`.

---

## Data Flow

```text
  server ──WebSocket──▶ URLSessionStreamSocket ──AsyncStream──▶ MarketStream (@MainActor)
                                                                   │ snapshot / quotes
                                                                   ├──────────────▶ PriceTicker ─▶ CurrentValueSubject ─▶ screens
                                                                   │ alert                ▲
                                                                   ▼                      │ REST poll, only while reconnecting / gave up
                                                          AlertsRepository ── fired ──▶ AlertCenter ─▶ banner, bell
                                                                   ▲
  APNs (later) / simctl push ──▶ PushCenter ── shouldPresent? (claimForDisplay) ┘
                                     └── tap ──▶ AlertCenter.open ──▶ Router.openCoinFromAlert + mark read
```

---

## Verification

- `xcodebuild test`: **422 tests in 61 suites pass**, three runs in a row, in about 2 s.
- **Mutation check:** 14 of 14 broken rules caught (table above).
- **Live check** (simulator, iPhone 17 Pro, Compose on 8096):
  - **Live:** the chip said *Live*; Prometheus `sum(ct_stream_connections)` = 1; no
    `/v1/market/quotes` requests (only the proxy's `/ready` checks).
  - **Paused:** the chip said *Paused*, the connection stayed (1), prices froze (BTC unchanged
    at £36,880.32). Back to Standard: *Live* again.
  - **Background:** connections went to 0 at the next scrape; back in the foreground, 1.
  - **Both API replicas stopped:** *Reconnecting*, last prices kept. Started again: the two
    fresh API processes served 3 quote polls before the socket's backoff ended, then none, and
    the chip went back to *Live*.
  - **Signed in** (you signed in as the demo account): the device row appeared on the server
    (`IOS`, no push token, `en-PK`, `Asia/Karachi`); the bell showed the 1 unread notification
    left from the Android check.
  - **Alerts:** "ETH above $1,000" and "BTC below $100,000" created from Coin Detail fired on
    the server within a second; the bell counted each (2, then 3). The permission prompt
    appeared right after the first save (you tapped Allow).
  - **Banner:** an alert made from the API side ("Solana above $1") showed the banner over the
    Market; for "XRP above $0.1", *View* opened XRP's detail and the server marked it read.
  - **Push** (`simctl push`): a twin of the XRP notification in the foreground stayed quiet;
    new ids in the foreground showed the system banner (one of three wasn't on the screenshot a
    second later; two were); in the background the banner appeared and a tap opened Solana;
    tapping a Solana push while Solana was on top didn't stack a second copy (one Back led to
    XRP); with the app killed, tapping "3 price alerts" launched it on the notifications list.
  - **Screens:** a notification row opened Ethereum; the alerts list showed "Once · Fired ·
    resume to watch again" and "4 of 50"; delete asked first (which found finding 6); resuming
    BTC set it active and it fired again (count 2).
  - Signed out on the simulator; the demo account was put back as it was (no stars, no
    transactions, USD, no alerts, the one old notification, only the Android device).

---

## Important Files Added

- `Core/Stream/`: `StreamMessages`, `StreamConnector`, `MarketStream`
- `Core/Push/`: `PushCenter`, `PushRegistrar`
- `Core/Networking/AlertsService.swift`, `Core/Networking/API/AlertDTOs.swift`
- `Domain/Model/PriceAlert.swift`, `Domain/Model/LiveStatus.swift`
- `Data/Mapper/AlertMapper.swift`, `Data/Repository/AlertsRepository.swift`
- `Feature/Alerts/`: `AlertsView(Model)`, `AlertEditorView(Model)`, `NotificationsView(Model)`,
  `AlertCenter`, `AlertBannerView`, `BellButton`
- Tests: `Stream/MarketStreamTests`, `Alerts/AlertsTests`, `Support/StreamFakes`
  (`FakeLiveStream`, `FakeSocket`, `FakeConnector`, `ManualClock`, `FakeAlertsService`),
  and the API's `stream_*_v1`, `alerts_v1`, `notifications_v1`, `me_devices_v1` fixtures

Changed: `PriceTicker` (stream first), `AuthSession` (token changes published),
`APIClient` (`freshAccessToken`), `MarketRepository` (`liveStatus`), `Router`
(`openCoinFromAlert`), `Route` / `SheetRoute`, `AppEnvironment`, `CryptoTrackerApp`
(`AppDelegate`), `RootView` (banner overlay, device registration on return), Market, Coin
Detail and Settings screens.

## Important Types Added

- `ServerMessage`, `ClientMessage`, `StreamEvent`, `StreamSocket`, `StreamConnector`,
  `StreamStatus`, `StreamBatch`, `LiveQuoteStream`, `MarketStream`, `LiveStatus`.
- `PriceAlert`, `AlertKind`, `AlertStatus`, `AlertDraft`, `AlertRules`, `AppNotification`,
  `NotificationsPage`, `AlertsService`, `AlertsRepository`, `AlertCenter`.
- `AlertPush`, `PushHandling`, `PushCenter`, `PushTokenSource`, `PushRegistrar`.

## Folder Structure Changes

```
CryptoTracker/Core/Stream/            new
CryptoTracker/Core/Push/              new
CryptoTracker/Feature/Alerts/         new
CryptoTrackerTests/Stream, Alerts     new
```

## Interview Notes

- A WebSocket client is mostly about the unhappy paths: the server forgets you on every
  reconnect, so resend your state after hello; let the server pace reconnects; treat silence
  as death; don't let a guest send what only a signed-in session needs.
- Polling didn't disappear, it became the fallback, and the screens never knew which one fed
  them.
- Not everything should be offline-first: data the server *acts on* (an alert it watches) is
  online, with idempotent ids for safe retries.
- The same event over two channels needs one dedupe point, keyed by an id both carry.
- Ask for notification permission when the person can see why.
- Inject the clock and the jitter, and a 30-second rule is a microsecond test.

## Learning Checklist

- [x] Read a WebSocket with `URLSessionWebSocketTask` as an `AsyncStream`.
- [x] Reconnect with the server's wait, a capped jittered backoff, and a heartbeat watchdog.
- [x] Keep REST polling as a fallback behind the same Combine publisher.
- [x] Test time-based code with an injected `Clock` and a fake socket.
- [x] Build alerts, a paged notifications list and a cross-screen banner.
- [x] Handle notification presentation and taps under Swift 6 strict concurrency.
- [x] Register a device idempotently, at most once a day.
- [x] Test pushes on the simulator with `simctl push`.

## Future Improvements

- Real push: an APNs key (paid developer account) and Firebase Messaging behind
  `PushTokenSource`; nothing else changes.
- Editing an alert's line in place (the API refuses; today it's delete and create).
- A widget with watchlist prices, reading the same stream through an app group.
