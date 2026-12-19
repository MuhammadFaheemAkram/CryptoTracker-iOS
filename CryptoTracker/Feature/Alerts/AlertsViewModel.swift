//
//  AlertsViewModel.swift
//  CryptoTracker
//
//  Phase 7B: the list of price alerts.
//

import Combine
import Foundation
import Observation

/// One alert, as the list shows it.
struct AlertRow: Identifiable, Equatable {
    let alert: PriceAlert
    let symbol: String
    let name: String
    /// "Above €65,000", "Down 7.5 % in 24 h".
    let target: String
    /// "Once · Paused", "Repeats · fired 3 times".
    let detail: String

    var id: String { alert.id }
}

/// How an alert reads. Plain functions, so a test checks the wording without a view.
enum AlertText {
    static func target(_ alert: PriceAlert, locale: Locale = .autoupdatingCurrent) -> String {
        switch alert.kind {
        case .priceAbove: "Above \(price(alert, locale: locale))"
        case .priceBelow: "Below \(price(alert, locale: locale))"
        case .changeUp: "Up \(percent(alert.percent)) in 24 h"
        case .changeDown: "Down \(percent(alert.percent)) in 24 h"
        }
    }

    /// The second line: how it fires, and where it stands.
    static func detail(_ alert: PriceAlert) -> String {
        var parts = [alert.repeats ? "Repeats" : "Once"]
        switch alert.status {
        case .paused:
            parts.append("Paused")
        case .triggered:
            parts.append("Fired · resume to watch again")
        case .active where !alert.armed:
            // A repeating alert that fired waits for the price to move back past the line first, so it doesn't
            // fire every second while the price hovers there.
            parts.append("Fired · waiting for the price to move back")
        case .active:
            break
        }
        if alert.triggerCount > 0 && alert.status != .triggered {
            parts.append(alert.triggerCount == 1 ? "fired once" : "fired \(alert.triggerCount) times")
        }
        return parts.joined(separator: " · ")
    }

    /// "10 %", "2.5 %": no trailing zeros.
    static func percent(_ value: Double?) -> String {
        guard let value else { return "—" }
        let number = value.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "en_US_POSIX")))
        return "\(number) %"
    }

    private static func price(_ alert: PriceAlert, locale: Locale) -> String {
        guard let price = alert.price else { return "—" }
        return MoneyFormatter.price(price, code: (alert.currency ?? .usd).code, locale: locale)
    }
}

@MainActor
@Observable
final class AlertsViewModel {
    enum Content: Equatable {
        /// Alerts belong to an account: the screen offers sign-in instead.
        case signedOut
        case loading
        case failed(AppError)
        case loaded([AlertRow])
    }

    private(set) var content: Content = .loading
    /// "3 of 50": the server's limit.
    private(set) var limit = 50
    /// Pause / resume / delete failed (offline, usually). Shown as an alert; the row stays as it was.
    var actionError: AppError?
    /// Rows with a request on the way: their switch is disabled, so a second tap can't race the first.
    private(set) var busyIDs: Set<String> = []

    var isAtLimit: Bool {
        if case .loaded(let rows) = content { return rows.count >= limit }
        return false
    }

    private let repository: AlertsRepository
    private let observeCoins: ObserveCoinsUseCase
    private var cancellables = Set<AnyCancellable>()
    private var isSignedIn: Bool

    init(repository: AlertsRepository, observeCoins: ObserveCoinsUseCase, session: AuthSession) {
        self.repository = repository
        self.observeCoins = observeCoins
        self.isSignedIn = session.current.isSignedIn
        if !isSignedIn { content = .signedOut }

        // The coins' names arrive with the market; the list re-renders when either side changes.
        repository.alerts
            .combineLatest(observeCoins.execute())
            .sink { [weak self] alerts, _ in self?.render(alerts) }
            .store(in: &cancellables)

        session.state
            .map(\.isSignedIn)
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] signedIn in
                guard let self else { return }
                isSignedIn = signedIn
                content = signedIn ? .loading : .signedOut
                if signedIn { Task { await self.load() } }
            }
            .store(in: &cancellables)
    }

    func load() async {
        guard isSignedIn else {
            content = .signedOut
            return
        }
        if case .loaded = content {} else { content = .loading }
        do {
            try await repository.refreshAlerts()
            limit = repository.limit
        } catch is CancellationError {
            return
        } catch {
            // A failed refresh over a loaded list keeps the list (it's still what the server had a moment ago).
            if case .loaded = content { return }
            content = .failed(error as? AppError ?? .network)
        }
    }

    func setPaused(_ id: String, paused: Bool) {
        guard !busyIDs.contains(id) else { return }
        busyIDs.insert(id)
        Task {
            defer { busyIDs.remove(id) }
            do {
                try await repository.setPaused(id, paused: paused)
            } catch {
                actionError = error as? AppError ?? .network
            }
        }
    }

    func delete(_ id: String) {
        guard !busyIDs.contains(id) else { return }
        busyIDs.insert(id)
        Task {
            defer { busyIDs.remove(id) }
            do {
                try await repository.delete(id)
            } catch {
                actionError = error as? AppError ?? .network
            }
        }
    }

    private func render(_ alerts: [PriceAlert]?) {
        guard isSignedIn else { return }
        guard let alerts else {
            if case .failed = content { return }
            content = .loading
            return
        }
        content = .loaded(alerts.map { alert in
            let coin = observeCoins.coin(id: alert.coinID)
            return AlertRow(
                alert: alert,
                symbol: coin?.symbol.uppercased() ?? alert.coinID,
                name: coin?.name ?? alert.coinID,
                target: AlertText.target(alert),
                detail: AlertText.detail(alert)
            )
        })
    }
}
