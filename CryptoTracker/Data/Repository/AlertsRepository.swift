//
//  AlertsRepository.swift
//  CryptoTracker
//
//  Phase 7B: the signed-in person's price alerts and notifications.
//

import Combine
import Foundation

/// Price alerts and notifications, held for the screens.
///
/// ### Online only, on purpose
/// Everything else in this app is offline-first: the watchlist and the ledger are saved on the phone and
/// synced later. An alert is different. It is a request to the server ("watch this for me"), and the server is
/// what watches. An alert queued on the phone while offline would be an alert nobody watches, shown as if it
/// were. So these calls go straight to the server, a failure says so, and the phone-made id still makes a retry
/// safe (the same id is the same alert).
///
/// ### Shown once
/// A fired alert can reach the phone twice: on the open stream (at once) and as a push (a moment later). Both
/// paths ask `claimForDisplay(id)` first; only the first to ask shows it.
@MainActor
final class AlertsRepository {
    private let service: AlertsService

    private let alertsSubject = CurrentValueSubject<[PriceAlert]?, Never>(nil)
    private let unreadSubject = CurrentValueSubject<Int, Never>(0)
    private let firedSubject = PassthroughSubject<AppNotification, Never>()

    /// The list, newest first. nil = not loaded yet (or the account changed): the screen shows a spinner, not
    /// "no alerts".
    var alerts: AnyPublisher<[PriceAlert]?, Never> { alertsSubject.eraseToAnyPublisher() }
    var currentAlerts: [PriceAlert]? { alertsSubject.value }
    /// The most alerts one person may have (the server says; 50).
    private(set) var limit = 50

    /// For the Market's bell.
    var unreadCount: AnyPublisher<Int, Never> { unreadSubject.removeDuplicates().eraseToAnyPublisher() }
    var currentUnreadCount: Int { unreadSubject.value }

    /// Alerts that fired while the app is open (from the stream), each once: the in-app banner shows them.
    var fired: AnyPublisher<AppNotification, Never> { firedSubject.eraseToAnyPublisher() }

    /// Notification ids already shown (by the stream, a push, or the list). Bounded: only the last few matter,
    /// since a push for an old notification is given up by the server after 10 minutes anyway.
    private var shown: [String] = []
    private var shownSet: Set<String> = []
    private static let shownMemory = 200

    private var cancellables = Set<AnyCancellable>()

    init(service: AlertsService, streamAlerts: AnyPublisher<NotificationDTO, Never>, session: AuthSession) {
        self.service = service

        // An alert fired while the app is open: show it once, and count it as unread.
        streamAlerts
            .sink { [weak self] dto in self?.receive(AlertMapper.notification(from: dto)) }
            .store(in: &cancellables)

        // Signed in: learn the unread count for the bell. Another person (or nobody): forget the previous
        // person's alerts at once, so nobody sees someone else's list for a moment.
        session.state
            .map { $0.isSignedIn ? $0.account?.id : nil }
            .removeDuplicates()
            .sink { [weak self] accountID in
                guard let self else { return }
                alertsSubject.send(nil)
                unreadSubject.send(0)
                if accountID != nil { Task { await self.refreshUnreadQuietly() } }
            }
            .store(in: &cancellables)
    }

    // MARK: - Alerts

    func refreshAlerts() async throws {
        let answer = try await service.alerts()
        limit = answer.limit ?? limit
        alertsSubject.send(answer.alerts.compactMap(AlertMapper.alert(from:)))
    }

    @discardableResult
    func create(_ draft: AlertDraft) async throws -> PriceAlert {
        let id = UUID().uuidString.lowercased()
        let dto = try await service.createAlert(AlertMapper.createDTO(from: draft, id: id))
        guard let saved = AlertMapper.alert(from: dto) else { throw AppError.decoding }
        // Newest first, as the server lists them. (A retry that answered 200 is the same id: no duplicate.)
        alertsSubject.send([saved] + (alertsSubject.value ?? []).filter { $0.id != saved.id })
        return saved
    }

    func setPaused(_ id: String, paused: Bool) async throws {
        let status: AlertStatus = paused ? .paused : .active
        let dto = try await service.updateAlert(id: id, AlertPatchDTO(status: status.rawValue))
        guard let saved = AlertMapper.alert(from: dto) else { throw AppError.decoding }
        alertsSubject.send(alertsSubject.value?.map { $0.id == id ? saved : $0 })
    }

    func delete(_ id: String) async throws {
        try await service.deleteAlert(id: id)
        alertsSubject.send(alertsSubject.value?.filter { $0.id != id })
    }

    // MARK: - Notifications

    func notifications(cursor: String?) async throws -> NotificationsPage {
        let page = AlertMapper.page(from: try await service.notifications(limit: nil, cursor: cursor))
        unreadSubject.send(page.unreadCount)
        // Seen in the list = no need to pop it up again if its push arrives late.
        page.items.forEach { _ = claimForDisplay($0.id) }
        return page
    }

    func markRead(_ id: String) async throws {
        try await service.markRead(id: id)
        // Ask for the count rather than subtracting 1: the notification may already have been read (on another
        // phone, or a second tap), and the server is the one that knows.
        await refreshUnreadQuietly()
    }

    func markAllRead() async throws {
        _ = try await service.markAllRead()
        unreadSubject.send(0)
    }

    /// True the first time an id is asked about; false after (already on screen, or in the list).
    func claimForDisplay(_ notificationID: String) -> Bool {
        guard !shownSet.contains(notificationID) else { return false }
        shownSet.insert(notificationID)
        shown.append(notificationID)
        if shown.count > Self.shownMemory {
            shownSet.remove(shown.removeFirst())
        }
        return true
    }

    /// The unread count from one tiny page. A failure keeps the last count: it's a badge, not a record.
    func refreshUnreadQuietly() async {
        guard let page = try? await service.notifications(limit: 1, cursor: nil) else { return }
        unreadSubject.send(page.unreadCount)
    }

    /// A push arrived while the app was open, or one was tapped: the bell should count it.
    func pushArrived() {
        Task { await refreshUnreadQuietly() }
    }

    private func receive(_ notification: AppNotification) {
        guard claimForDisplay(notification.id) else { return }
        unreadSubject.send(unreadSubject.value + 1)
        firedSubject.send(notification)
    }
}
