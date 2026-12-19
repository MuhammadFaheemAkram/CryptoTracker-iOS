//
//  AlertCenter.swift
//  CryptoTracker
//
//  Phase 7B: the in-app banner and the bell's badge, for every screen.
//

import Combine
import Foundation
import Observation

/// What every screen needs to know about alerts: is someone signed in, how many are unread (the bell), and the
/// one that just fired (the banner on top of whatever screen is open).
@MainActor
@Observable
final class AlertCenter {
    private(set) var unreadCount = 0
    private(set) var isSignedIn = false
    /// The banner on screen, if any.
    private(set) var banner: AppNotification?

    /// Internal, not private: the push layer (`PushHandling`) asks it the same "shown already?" question.
    let repository: AlertsRepository
    private let router: Router
    /// How long a banner stays. Long enough to read two lines, short enough not to cover the screen for long.
    private let bannerDuration: Duration
    private var dismissTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()

    init(repository: AlertsRepository, session: AuthSession, router: Router, bannerDuration: Duration = .seconds(6)) {
        self.repository = repository
        self.router = router
        self.bannerDuration = bannerDuration
        self.isSignedIn = session.current.isSignedIn

        repository.unreadCount
            .sink { [weak self] count in self?.unreadCount = count }
            .store(in: &cancellables)

        session.state
            .map(\.isSignedIn)
            .removeDuplicates()
            .sink { [weak self] signedIn in
                self?.isSignedIn = signedIn
                if !signedIn { self?.dismissBanner() } // a banner about the previous person's alert
            }
            .store(in: &cancellables)

        repository.fired
            .sink { [weak self] notification in self?.show(notification) }
            .store(in: &cancellables)
    }

    /// A newer alert replaces the banner on screen (the older one is in the list).
    func show(_ notification: AppNotification) {
        banner = notification
        dismissTask?.cancel()
        dismissTask = Task { [weak self, bannerDuration] in
            try? await Task.sleep(for: bannerDuration)
            guard !Task.isCancelled else { return }
            self?.banner = nil
        }
    }

    func dismissBanner() {
        dismissTask?.cancel()
        dismissTask = nil
        banner = nil
    }

    /// The banner's "View": the coin, and the notification counts as read.
    func openBanner() {
        guard let notification = banner else { return }
        dismissBanner()
        open(notificationID: notification.id, coinID: notification.coinID)
    }

    /// The bell: the notifications list, or sign-in for a guest.
    func openBell() {
        if isSignedIn {
            router.push(.notifications)
        } else {
            router.present(.signIn)
        }
    }

    /// A banner's View or a push tap: open the coin (or the list, for a "several alerts" push), mark it read.
    func open(notificationID: String?, coinID: String?) {
        if let coinID {
            router.openCoinFromAlert(coinID)
        } else {
            router.push(.notifications)
        }
        guard let notificationID else { return }
        Task { try? await repository.markRead(notificationID) }
    }
}
