//
//  NotificationsViewModel.swift
//  CryptoTracker
//
//  Phase 7B: alerts that fired, newest first.
//

import Combine
import Foundation
import Observation

@MainActor
@Observable
final class NotificationsViewModel {
    enum Content: Equatable {
        case signedOut
        case loading
        case failed(AppError)
        case loaded
    }

    private(set) var content: Content = .loading
    private(set) var items: [AppNotification] = []
    private(set) var unreadCount = 0
    private(set) var isLoadingMore = false
    /// A failed mark-read / mark-all. The list stays as it was.
    var actionError: AppError?

    var hasMore: Bool { nextCursor != nil }

    private let repository: AlertsRepository
    private var nextCursor: String?
    private var isSignedIn: Bool
    private var cancellables = Set<AnyCancellable>()

    init(repository: AlertsRepository, session: AuthSession) {
        self.repository = repository
        self.isSignedIn = session.current.isSignedIn
        if !isSignedIn { content = .signedOut }

        // One fired while this screen is open: at the top at once, no pull needed.
        repository.fired
            .sink { [weak self] notification in
                guard let self, case .loaded = content, !items.contains(where: { $0.id == notification.id }) else { return }
                items.insert(notification, at: 0)
            }
            .store(in: &cancellables)

        repository.unreadCount
            .sink { [weak self] count in self?.unreadCount = count }
            .store(in: &cancellables)

        session.state
            .map(\.isSignedIn)
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] signedIn in
                guard let self else { return }
                isSignedIn = signedIn
                items = []
                nextCursor = nil
                content = signedIn ? .loading : .signedOut
                if signedIn { Task { await self.load() } }
            }
            .store(in: &cancellables)
    }

    /// The first page (also pull-to-refresh).
    func load() async {
        guard isSignedIn else {
            content = .signedOut
            return
        }
        if items.isEmpty { content = .loading }
        do {
            let page = try await repository.notifications(cursor: nil)
            items = page.items
            nextCursor = page.nextCursor
            content = .loaded
        } catch is CancellationError {
            return
        } catch {
            if !items.isEmpty { return } // keep what's shown
            content = .failed(error as? AppError ?? .network)
        }
    }

    /// The next page, when the last row appears.
    func loadMore() async {
        guard let cursor = nextCursor, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let page = try await repository.notifications(cursor: cursor)
            let known = Set(items.map(\.id))
            items += page.items.filter { !known.contains($0.id) } // a live arrival may already be in the list
            nextCursor = page.nextCursor
        } catch {
            // The row stays at the bottom; scrolling to it again retries.
        }
    }

    /// Tapped: mark it read (the screen then opens the coin).
    func open(_ notification: AppNotification) {
        guard !notification.isRead else { return }
        setRead(notification.id)
        Task {
            do {
                try await repository.markRead(notification.id)
            } catch {
                actionError = error as? AppError ?? .network
            }
        }
    }

    func markAllRead() {
        Task {
            do {
                try await repository.markAllRead()
                items = items.map { var item = $0; item.isRead = true; return item }
            } catch {
                actionError = error as? AppError ?? .network
            }
        }
    }

    private func setRead(_ id: String) {
        items = items.map { item in
            guard item.id == id else { return item }
            var read = item
            read.isRead = true
            return read
        }
    }
}
