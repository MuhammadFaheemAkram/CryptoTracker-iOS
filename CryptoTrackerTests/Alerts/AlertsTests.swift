//
//  AlertsTests.swift
//  CryptoTrackerTests
//
//  Phase 7B: price alerts, notifications, the banner and push.
//

import Combine
import Foundation
import Testing
@testable import CryptoTracker

private let en = Locale(identifier: "en_US")

// MARK: - Rules and wording

@Suite("Alert rules")
struct AlertRulesTests {

    @Test("A price: blank, not a number, zero and too many digits each say what's wrong")
    func priceRules() {
        #expect(AlertRules.priceError("", locale: en) == "Enter a price")
        #expect(AlertRules.priceError("abc", locale: en) == "That is not a number")
        #expect(AlertRules.priceError("0", locale: en) == "The price must be more than zero")
        #expect(AlertRules.priceError("65,000.50", locale: en) == nil)
        #expect(AlertRules.priceError("0.000000000000000001", locale: en) == nil)  // 18 decimals: fine
        #expect(AlertRules.priceError("123456789012345678901", locale: en) == "That's too many digits") // 21 digits
    }

    @Test("A percentage: 0.01 to 1000 up, at most 99 down")
    func percentRules() {
        #expect(AlertRules.percentError("", kind: .changeUp, locale: en) == "Enter a percentage")
        #expect(AlertRules.percentError("x", kind: .changeUp, locale: en) == "That is not a number")
        #expect(AlertRules.percentError("0.001", kind: .changeUp, locale: en) == "At least 0.01 %")
        #expect(AlertRules.percentError("0.01", kind: .changeUp, locale: en) == nil)
        #expect(AlertRules.percentError("1000", kind: .changeUp, locale: en) == nil)
        #expect(AlertRules.percentError("1000.5", kind: .changeUp, locale: en) == "At most 1,000 %")
        #expect(AlertRules.percentError("99", kind: .changeDown, locale: en) == nil)
        #expect(AlertRules.percentError("99.5", kind: .changeDown, locale: en) == "A coin can fall at most 99 %")
    }

    @Test("A comma decimal is read the way the person's locale writes it")
    func germanDecimal() {
        #expect(AlertRules.priceError("65.000,50", locale: Locale(identifier: "de_DE")) == nil)
        #expect(AlertRules.parsePercent("7,5", locale: Locale(identifier: "de_DE")) == 7.5)
    }
}

@Suite("Alert wording")
struct AlertTextTests {

    private func alert(_ kind: AlertKind, price: Decimal? = nil, currency: Currency? = nil, percent: Double? = nil,
                       repeats: Bool = false, status: AlertStatus = .active, armed: Bool = true, fired: Int = 0) -> PriceAlert {
        PriceAlert(id: "a", coinID: "bitcoin", kind: kind, price: price, currency: currency, percent: percent,
                   repeats: repeats, status: status, armed: armed, triggerCount: fired)
    }

    @Test("Targets: the line in its own currency, or the move in 24 h")
    func targets() {
        #expect(AlertText.target(alert(.priceAbove, price: 65_000, currency: .eur), locale: en).hasPrefix("Above €65,000"))
        #expect(AlertText.target(alert(.priceBelow, price: 60_000, currency: .usd), locale: en).hasPrefix("Below $60,000"))
        #expect(AlertText.target(alert(.changeUp, percent: 10)) == "Up 10 % in 24 h")
        #expect(AlertText.target(alert(.changeDown, percent: 7.5)) == "Down 7.5 % in 24 h")
    }

    @Test("The second line: how it fires and where it stands")
    func details() {
        #expect(AlertText.detail(alert(.priceAbove)) == "Once")
        #expect(AlertText.detail(alert(.priceAbove, repeats: true, status: .paused)) == "Repeats · Paused")
        #expect(AlertText.detail(alert(.priceAbove, status: .triggered, fired: 1)) == "Once · Fired · resume to watch again")
        #expect(AlertText.detail(alert(.priceAbove, repeats: true, armed: false, fired: 3))
                == "Repeats · Fired · waiting for the price to move back · fired 3 times")
        #expect(AlertText.detail(alert(.priceAbove, repeats: true, fired: 1)) == "Repeats · fired once")
    }
}

// MARK: - Mapping

@Suite("Alert mapping")
struct AlertMapperTests {

    @Test("The alert list fixture maps, kinds and states included")
    func alertList() throws {
        let dto = try JSONDecoder().decode(AlertsResponseDTO.self, from: testResource("alerts_v1"))
        let alerts = dto.alerts.compactMap(AlertMapper.alert(from:))

        #expect(alerts.count == dto.alerts.count)
        let doge = try #require(alerts.first { $0.coinID == "dogecoin" })
        #expect(doge.kind == .changeDown)
        #expect(doge.percent == 7.5)
        #expect(doge.status == .paused)
        #expect(doge.price == nil)
        let priced = try #require(alerts.first { $0.kind.isPrice })
        #expect(priced.price != nil)
        #expect(priced.currency != nil)
    }

    @Test("A kind from a newer server is skipped, not a failure")
    func unknownKind() {
        let dto = AlertDTO(id: "x", coinId: "bitcoin", kind: "VOLUME_SPIKE", price: nil, currency: nil, percent: nil,
                           repeat: nil, status: nil, armed: nil, triggerCount: nil)
        #expect(AlertMapper.alert(from: dto) == nil)
    }

    @Test("A price alert sends only price and currency; money normalised")
    func priceCreate() throws {
        let draft = AlertDraft(coinID: "bitcoin", kind: .priceAbove, price: Decimal(string: "65000.50")!, currency: .eur, percent: 12)
        let dto = AlertMapper.createDTO(from: draft, id: "id-1")

        #expect(dto.price == "65000.5")
        #expect(dto.currency == "EUR")
        #expect(dto.percent == nil)
        let json = String(decoding: try JSONEncoder().encode(dto), as: UTF8.self)
        #expect(!json.contains("percent"))
    }

    @Test("A change alert sends only the percentage, kept to 2 decimals")
    func changeCreate() {
        let draft = AlertDraft(coinID: "solana", kind: .changeUp, price: 5, currency: .usd, percent: 10.456, repeats: true)
        let dto = AlertMapper.createDTO(from: draft, id: "id-2")

        #expect(dto.percent == 10.46)
        #expect(dto.price == nil)
        #expect(dto.currency == nil)
        #expect(dto.repeat == true)
    }

    @Test("Notifications: read or not, and the coin to open")
    func notifications() throws {
        let dto = try JSONDecoder().decode(NotificationsPageDTO.self, from: testResource("notifications_v1"))
        let page = AlertMapper.page(from: dto)

        #expect(page.items.count == dto.notifications.count)
        #expect(page.unreadCount == dto.unreadCount)
        #expect(page.items.first?.coinID == "bitcoin")
        #expect(page.items.first?.title == "Bitcoin above €65,000")
        #expect(page.items.map(\.isRead) == dto.notifications.map { $0.readAt != nil })
    }

    @Test("The device body always carries every key, a missing push token as null")
    func deviceBody() throws {
        let body = DeviceRegisterDTO(platform: "IOS", pushToken: nil, appVersion: "1.0", osVersion: "26.0", locale: nil, timeZone: "Europe/London")
        let object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(body)) as? [String: Any])
        #expect(Set(object.keys) == ["platform", "pushToken", "appVersion", "osVersion", "locale", "timeZone"])
        #expect(object["pushToken"] is NSNull)
    }

    @Test("The devices fixture decodes (the token itself never comes back)")
    func devices() throws {
        let devices = try JSONDecoder().decode([DeviceDTO].self, from: testResource("me_devices_v1"))
        #expect(devices.first?.hasPushToken == true)
    }
}

// MARK: - The repository

@Suite("Alerts repository", .serialized)
@MainActor
struct AlertsRepositoryTests {

    private func make(signedIn: Bool = true) -> (AlertsRepository, FakeAlertsService, PassthroughSubject<NotificationDTO, Never>, AuthSession) {
        let service = FakeAlertsService()
        let stream = PassthroughSubject<NotificationDTO, Never>()
        let session = makeSession(signedIn: signedIn)
        let repository = AlertsRepository(service: service, streamAlerts: stream.eraseToAnyPublisher(), session: session)
        return (repository, service, stream, session)
    }

    private func alertDTO(_ id: String, kind: String = "PRICE_ABOVE", status: String = "ACTIVE") -> AlertDTO {
        AlertDTO(id: id, coinId: "bitcoin", kind: kind, price: "65000", currency: "USD", percent: nil,
                 repeat: false, status: status, armed: true, triggerCount: 0)
    }

    @Test("Refreshing loads the list and the server's limit")
    func refresh() async throws {
        let (repository, service, _, _) = make()
        service.alertsAnswer = AlertsResponseDTO(alerts: [alertDTO("a"), alertDTO("b")], limit: 20)
        #expect(repository.currentAlerts == nil) // not loaded ≠ empty

        try await repository.refreshAlerts()

        #expect(repository.currentAlerts?.map(\.id) == ["a", "b"])
        #expect(repository.limit == 20)
    }

    @Test("Creating sends a phone-made id and puts the alert first")
    func create() async throws {
        let (repository, service, _, _) = make()
        service.alertsAnswer = AlertsResponseDTO(alerts: [alertDTO("old")], limit: 50)
        try await repository.refreshAlerts()

        let saved = try await repository.create(AlertDraft(coinID: "solana", kind: .changeUp, percent: 10))

        #expect(service.created.count == 1)
        #expect(UUID(uuidString: service.created[0].id) != nil)
        #expect(saved.id == service.created[0].id)
        #expect(repository.currentAlerts?.map(\.id) == [saved.id, "old"])
    }

    @Test("Pause and delete change the list only after the server agrees")
    func pauseAndDelete() async throws {
        let (repository, service, _, _) = make()
        service.alertsAnswer = AlertsResponseDTO(alerts: [alertDTO("a"), alertDTO("b")], limit: 50)
        try await repository.refreshAlerts()

        try await repository.setPaused("a", paused: true)
        #expect(service.patched.first?.status == "PAUSED")
        #expect(repository.currentAlerts?.first?.status == .paused)

        service.failure = .network
        await #expect(throws: AppError.network) { try await repository.delete("b") }
        #expect(repository.currentAlerts?.count == 2) // offline: nothing pretends it happened

        service.failure = nil
        try await repository.delete("b")
        #expect(repository.currentAlerts?.map(\.id) == ["a"])
    }

    @Test("Each notification id is claimed once")
    func claimOnce() {
        let (repository, _, _, _) = make()
        #expect(repository.claimForDisplay("n-1"))
        #expect(!repository.claimForDisplay("n-1"))
        #expect(repository.claimForDisplay("n-2"))
    }

    @Test("The memory of shown ids is bounded: the oldest is forgotten past 200")
    func claimBounded() {
        let (repository, _, _, _) = make()
        for index in 0...200 { _ = repository.claimForDisplay("n-\(index)") }

        #expect(repository.claimForDisplay("n-0"))   // forgotten
        #expect(!repository.claimForDisplay("n-200")) // remembered
    }

    @Test("An alert from the stream fires once and counts as unread; its twin is ignored")
    func streamAlert() async {
        let (repository, _, stream, _) = make()
        let fired = PublisherProbe(repository.fired)
        _ = await waitUntil { true }
        let before = repository.currentUnreadCount

        stream.send(.fixture(id: "n-7"))
        stream.send(.fixture(id: "n-7"))

        #expect(fired.values.map(\.id) == ["n-7"])
        #expect(repository.currentUnreadCount == before + 1)
    }

    @Test("A notification already in the list doesn't pop up when its push or frame arrives later")
    func listClaims() async throws {
        let (repository, service, stream, _) = make()
        service.pages[nil] = NotificationsPageDTO(notifications: [.fixture(id: "n-1")], unreadCount: 1, nextCursor: nil)
        let fired = PublisherProbe(repository.fired)

        let page = try await repository.notifications(cursor: nil)
        stream.send(.fixture(id: "n-1"))

        #expect(page.items.map(\.id) == ["n-1"])
        #expect(repository.currentUnreadCount == 1)
        #expect(fired.count == 0)
    }

    @Test("Mark read asks the server for the count; mark all sets it to zero")
    func markRead() async throws {
        let (repository, service, _, _) = make()
        service.unreadCount = 3
        await repository.refreshUnreadQuietly()
        #expect(repository.currentUnreadCount == 3)

        try await repository.markRead("n-1")
        #expect(service.markedRead == ["n-1"])
        #expect(repository.currentUnreadCount == 2)

        try await repository.markAllRead()
        #expect(repository.currentUnreadCount == 0)
    }

    @Test("Signing in learns the unread count from a one-item page")
    func signInLearnsCount() async {
        let (repository, service, _, session) = make(signedIn: false)
        service.unreadCount = 4

        session.beginSignIn(AuthTokens(accessToken: "t", refreshToken: "r"))
        session.setAccount(Account(id: "u-2", email: "a@b.c", name: "A"))

        #expect(await waitUntil { repository.currentUnreadCount == 4 })
        #expect(service.notificationCalls.contains { $0.limit == 1 })
    }

    @Test("Signing out forgets the previous person's alerts and count at once")
    func signOutResets() async throws {
        let (repository, service, _, session) = make()
        service.alertsAnswer = AlertsResponseDTO(alerts: [alertDTO("a")], limit: 50)
        service.unreadCount = 2
        try await repository.refreshAlerts()
        await repository.refreshUnreadQuietly()

        session.signOut()

        #expect(repository.currentAlerts == nil)
        #expect(repository.currentUnreadCount == 0)
    }

    @Test("A failed count keeps the last one: it's a badge, not a record")
    func failedCountKept() async {
        let (repository, service, _, _) = make()
        service.unreadCount = 5
        await repository.refreshUnreadQuietly()
        service.failure = .network

        await repository.refreshUnreadQuietly()

        #expect(repository.currentUnreadCount == 5)
    }
}

// MARK: - Screens

@Suite("Alert screens", .serialized)
@MainActor
struct AlertScreensTests {

    private func market() async throws -> StubMarketRepository {
        let market = StubMarketRepository()
        _ = try await market.loadSeed()
        return market
    }

    private func editor(
        coinID: String? = "bitcoin",
        service: FakeAlertsService = FakeAlertsService(),
        currency: Currency = .usd,
        onSaved: @escaping () -> Void = {}
    ) async throws -> AlertEditorViewModel {
        let market = try await market()
        let repository = AlertsRepository(service: service, streamAlerts: Empty().eraseToAnyPublisher(), session: makeSession(signedIn: true))
        return AlertEditorViewModel(
            coinID: coinID,
            repository: repository,
            observeCoins: ObserveCoinsUseCase(repository: market),
            observeQuotes: ObserveQuotesUseCase(repository: market),
            observeCurrency: makeCurrencyUseCase(settings: makeTestSettingsStore(currency: currency)),
            locale: en,
            onSaved: onSaved
        )
    }

    @Test("The editor starts in the viewing currency and shows the current price")
    func editorStarts() async throws {
        let model = try await editor(currency: .eur)
        #expect(model.currency == .eur)
        #expect(await waitUntil { model.nowText != nil })
        // 67,240.50 USD × 0.9 = 60,516.45 EUR
        #expect(model.nowText == "BTC is at €60,516.45 now")
    }

    @Test("No draft until the form is valid; errors appear only after Save or typing")
    func editorDraft() async throws {
        let model = try await editor()
        #expect(model.draft() == nil)
        #expect(model.priceError == nil) // untouched and blank: no red text yet

        model.priceText = "0"
        #expect(model.priceError == "The price must be more than zero")
        model.priceText = "70,000"
        #expect(model.draft()?.price == 70_000)
        #expect(model.draft()?.currency == .usd)

        model.kind = .changeDown
        model.percentText = "120"
        #expect(model.percentError == "A coin can fall at most 99 %")
        model.percentText = "15"
        #expect(model.draft()?.percent == 15)
        #expect(model.draft()?.price == nil)
    }

    @Test("Saving with no coin says so")
    func editorNeedsCoin() async throws {
        let model = try await editor(coinID: nil)
        model.priceText = "1"
        #expect(await model.save() == false)
        #expect(model.coinError == "Choose a coin")
    }

    @Test("Saving creates the alert and tells the app (the permission moment)")
    func editorSaves() async throws {
        let service = FakeAlertsService()
        var savedCount = 0
        let model = try await editor(service: service, onSaved: { savedCount += 1 })
        model.priceText = "70000"
        model.repeats = true

        #expect(await model.save())
        #expect(service.created.first?.price == "70000")
        #expect(service.created.first?.repeat == true)
        #expect(savedCount == 1)
    }

    @Test("A refused save keeps the sheet open with the reason")
    func editorFailure() async throws {
        let service = FakeAlertsService()
        service.failure = .server(message: "You have 50 alerts, the most allowed.", code: "ALERTS_FULL", statusCode: 422)
        var savedCount = 0
        let model = try await editor(service: service, onSaved: { savedCount += 1 })
        model.priceText = "70000"

        #expect(await model.save() == false)
        #expect(model.saveError?.errorDescription == "You have 50 alerts, the most allowed.")
        #expect(savedCount == 0)
    }

    @Test("Use current price fills the field in the chosen currency")
    func useCurrentPrice() async throws {
        let model = try await editor()
        #expect(await waitUntil { model.currentPrice != nil })
        model.useCurrentPrice()
        #expect(model.priceText == "67240.5") // an editable field: no grouping, no trailing zero
    }

    @Test("The list: signed out offers sign-in; loaded rows carry names and wording; the limit disables +")
    func alertsList() async throws {
        let market = try await market()
        let service = FakeAlertsService()
        service.alertsAnswer = AlertsResponseDTO(alerts: [
            AlertDTO(id: "a", coinId: "solana", kind: "CHANGE_UP", price: nil, currency: nil, percent: 10, repeat: false, status: "ACTIVE", armed: true, triggerCount: 0),
        ], limit: 1)

        let guest = makeSession(signedIn: false)
        let guestModel = AlertsViewModel(
            repository: AlertsRepository(service: service, streamAlerts: Empty().eraseToAnyPublisher(), session: guest),
            observeCoins: ObserveCoinsUseCase(repository: market), session: guest)
        #expect(guestModel.content == .signedOut)

        let session = makeSession(signedIn: true)
        let model = AlertsViewModel(
            repository: AlertsRepository(service: service, streamAlerts: Empty().eraseToAnyPublisher(), session: session),
            observeCoins: ObserveCoinsUseCase(repository: market), session: session)
        await model.load()

        guard case .loaded(let rows) = model.content else { Issue.record("not loaded"); return }
        #expect(rows.first?.symbol == "SOL")
        #expect(rows.first?.target == "Up 10 % in 24 h")
        #expect(model.isAtLimit)
    }

    @Test("Notifications: paging, a live arrival on top, open marks read, mark all")
    func notificationsScreen() async throws {
        let service = FakeAlertsService()
        service.unreadCount = 2
        service.pages[nil] = NotificationsPageDTO(notifications: [.fixture(id: "n-3"), .fixture(id: "n-2")], unreadCount: 2, nextCursor: "c1")
        service.pages["c1"] = NotificationsPageDTO(notifications: [.fixture(id: "n-2"), .fixture(id: "n-1", read: true)], unreadCount: 2, nextCursor: nil)
        let stream = PassthroughSubject<NotificationDTO, Never>()
        let session = makeSession(signedIn: true)
        let repository = AlertsRepository(service: service, streamAlerts: stream.eraseToAnyPublisher(), session: session)
        let model = NotificationsViewModel(repository: repository, session: session)

        await model.load()
        #expect(model.items.map(\.id) == ["n-3", "n-2"])
        #expect(model.hasMore)
        await model.loadMore()
        #expect(model.items.map(\.id) == ["n-3", "n-2", "n-1"]) // n-2 not twice
        #expect(!model.hasMore)

        stream.send(.fixture(id: "n-4"))
        #expect(model.items.first?.id == "n-4")

        model.open(model.items[1])
        #expect(model.items[1].isRead)
        #expect(await waitUntil { service.markedRead == ["n-3"] })

        model.markAllRead()
        #expect(await waitUntil { model.items.allSatisfy(\.isRead) })
        #expect(service.markAllCount == 1)
    }
}

// MARK: - Banner, bell and push

@Suite("Alert center and push", .serialized)
@MainActor
struct AlertCenterTests {

    private func make(signedIn: Bool = true, bannerDuration: Duration = .seconds(60))
        -> (AlertCenter, Router, FakeAlertsService, PassthroughSubject<NotificationDTO, Never>, AuthSession) {
        let service = FakeAlertsService()
        let stream = PassthroughSubject<NotificationDTO, Never>()
        let session = makeSession(signedIn: signedIn)
        let router = Router()
        let repository = AlertsRepository(service: service, streamAlerts: stream.eraseToAnyPublisher(), session: session)
        let center = AlertCenter(repository: repository, session: session, router: router, bannerDuration: bannerDuration)
        return (center, router, service, stream, session)
    }

    @Test("An alert from the stream shows the banner; View opens the coin and marks it read")
    func bannerView() async {
        let (center, router, service, stream, _) = make()
        stream.send(.fixture(id: "n-1", coinID: "solana"))
        #expect(center.banner?.id == "n-1")

        center.openBanner()

        #expect(center.banner == nil)
        #expect(router[.market] == [.coinDetail(id: "solana")])
        #expect(await waitUntil { service.markedRead == ["n-1"] })
    }

    @Test("The banner goes away by itself")
    func bannerTimesOut() async {
        let (center, _, _, stream, _) = make(bannerDuration: .milliseconds(30))
        stream.send(.fixture(id: "n-1"))
        #expect(center.banner != nil)
        #expect(await waitUntil { center.banner == nil })
    }

    @Test("Opening a coin from an alert doesn't stack it twice, and closes a sheet in the way")
    func noDuplicateCoin() {
        let router = Router()
        router.push(.coinDetail(id: "bitcoin"))
        router.present(.signIn)

        router.openCoinFromAlert("bitcoin")
        #expect(router[.market] == [.coinDetail(id: "bitcoin")])
        #expect(router.presentedSheet == nil)

        router.openCoinFromAlert("ethereum")
        #expect(router[.market] == [.coinDetail(id: "bitcoin"), .coinDetail(id: "ethereum")])
    }

    @Test("The bell: the list when signed in, sign-in for a guest")
    func bell() {
        let (signedIn, router, _, _, _) = make()
        signedIn.openBell()
        #expect(router[.market] == [.notifications])

        let (guest, guestRouter, _, _, _) = make(signedIn: false)
        guest.openBell()
        #expect(guestRouter.presentedSheet == .signIn)
    }

    @Test("Signing out takes a banner about the previous person's alert away")
    func signOutClearsBanner() {
        let (center, _, _, stream, session) = make()
        stream.send(.fixture(id: "n-1"))
        session.signOut()
        #expect(center.banner == nil)
    }

    @Test("A push the stream already showed isn't shown again; a new one is")
    func pushDedup() {
        let (center, _, _, stream, _) = make()
        stream.send(.fixture(id: "n-1"))
        let twin = AlertPush(userInfo: ["type": "alert", "coinId": "bitcoin", "notificationId": "n-1"])!
        let fresh = AlertPush(userInfo: ["type": "alert", "coinId": "bitcoin", "notificationId": "n-2"])!

        #expect(!center.shouldPresent(twin))
        #expect(center.shouldPresent(fresh))
    }

    @Test("A tapped push opens its coin; a 'several alerts' push opens the list")
    func pushTap() async {
        let (center, router, service, _, _) = make()
        center.open(AlertPush(userInfo: ["type": "alert", "coinId": "ethereum", "notificationId": "n-5"])!)
        #expect(router[.market] == [.coinDetail(id: "ethereum")])
        #expect(await waitUntil { service.markedRead == ["n-5"] })

        center.open(AlertPush(userInfo: ["type": "alerts", "count": "3", "notificationId": "n-6"])!)
        #expect(router[.market].last == .notifications)
    }

    @Test("Push data: ours is read, anything else is left alone")
    func pushParsing() {
        let alert = AlertPush(userInfo: ["type": "alert", "coinId": "bitcoin", "alertId": "a", "notificationId": "n"])
        #expect(alert?.coinID == "bitcoin")
        #expect(alert?.notificationID == "n")
        #expect(AlertPush(userInfo: ["type": "alerts", "count": "2"])?.kind == .several)
        #expect(AlertPush(userInfo: ["aps": ["alert": "hi"]]) == nil)
        #expect(AlertPush(userInfo: ["type": "chat"]) == nil)
    }
}

// MARK: - Device registration

@Suite("Push registrar", .serialized)
@MainActor
struct PushRegistrarTests {

    private final class TokenBox: PushTokenSource, @unchecked Sendable {
        var value: String?
        func token() async -> String? { value }
    }

    private struct Harness {
        let registrar: PushRegistrar
        let service: FakeAlertsService
        let session: AuthSession
        let tokens: TokenBox
        let clock: () -> Date
        let setNow: (Date) -> Void
    }

    private func make(signedIn: Bool = true) -> Harness {
        let service = FakeAlertsService()
        let session = makeSession(signedIn: signedIn)
        let tokens = TokenBox()
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let registrar = PushRegistrar(
            service: service, session: session, tokenSource: tokens, installationID: "inst-1",
            defaults: UserDefaults(suiteName: "push-\(UUID().uuidString)")!,
            now: { now },
            deviceInfo: { .init(appVersion: "1.0", osVersion: "26.0", locale: "en-GB", timeZone: "Europe/London") }
        )
        return Harness(registrar: registrar, service: service, session: session, tokens: tokens,
                       clock: { now }, setNow: { now = $0 })
    }

    @Test("Signed in, the device is registered with every field, the token null")
    func registers() async {
        let h = make()
        #expect(await waitUntil { h.service.registered.count == 1 }) // the sign-in at init

        let sent = h.service.registered[0]
        #expect(sent.id == "inst-1")
        #expect(sent.body == DeviceRegisterDTO(platform: "IOS", pushToken: nil, appVersion: "1.0", osVersion: "26.0", locale: "en-GB", timeZone: "Europe/London"))
    }

    @Test("Coming back the same day sends nothing; a day later sends again")
    func oncePerDay() async {
        let h = make()
        #expect(await waitUntil { h.service.registered.count == 1 })

        #expect(await h.registrar.registerIfNeeded() == false)
        h.setNow(h.clock().addingTimeInterval(PushRegistrar.refreshAfter + 1))
        #expect(await h.registrar.registerIfNeeded())
        #expect(h.service.registered.count == 2)
    }

    @Test("A new token or a new person sends at once")
    func changesSend() async {
        let h = make()
        #expect(await waitUntil { h.service.registered.count == 1 })

        h.tokens.value = "apns-token"
        #expect(await h.registrar.registerIfNeeded())
        #expect(h.service.registered.last?.body.pushToken == "apns-token")

        h.session.signOut()
        h.session.beginSignIn(AuthTokens(accessToken: "t2", refreshToken: "r2"))
        h.session.setAccount(Account(id: "user-2", email: "b@c.d", name: "B"))
        #expect(await waitUntil { h.service.registered.count == 3 })
    }

    @Test("A guest registers nothing; a failure is tried again next time")
    func guestAndFailure() async {
        let guest = make(signedIn: false)
        #expect(await guest.registrar.registerIfNeeded() == false)
        #expect(guest.service.registered.isEmpty)

        let h = make()
        #expect(await waitUntil { h.service.registered.count == 1 })
        h.tokens.value = "new"
        h.service.failure = .network
        #expect(await h.registrar.registerIfNeeded() == false)
        h.service.failure = nil
        #expect(await h.registrar.registerIfNeeded())
    }

    @Test("The locale goes as language-region only")
    func localeTag() {
        #expect(PushRegistrar.localeTag(Locale(identifier: "en_GB")) == "en-GB")
        #expect(PushRegistrar.localeTag(Locale(identifier: "de")) == "de")
        #expect(PushRegistrar.localeTag(Locale(identifier: "zh_Hans_CN")) == "zh-CN")
        #expect(PushRegistrar.localeTag(Locale(identifier: "en_GB@calendar=japanese")) == "en-GB")
    }
}
