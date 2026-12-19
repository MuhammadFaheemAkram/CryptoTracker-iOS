//
//  PriceAlert.swift
//  CryptoTracker
//
//  Phase 7B: price alerts and the notifications they write.
//

import Foundation

/// What a price alert watches. Two families, and the server refuses any other combination: a PRICE crossing a
/// line in a currency ("Bitcoin above €65,000"), or a 24 h CHANGE ("Solana up 10 %").
nonisolated enum AlertKind: String, CaseIterable, Identifiable, Sendable {
    case priceAbove = "PRICE_ABOVE"
    case priceBelow = "PRICE_BELOW"
    case changeUp = "CHANGE_UP"
    case changeDown = "CHANGE_DOWN"

    var id: String { rawValue }

    /// Takes a price and a currency (otherwise a percentage).
    var isPrice: Bool { self == .priceAbove || self == .priceBelow }

    /// The segmented control's short label.
    var label: String {
        switch self {
        case .priceAbove: "Above"
        case .priceBelow: "Below"
        case .changeUp: "Up %"
        case .changeDown: "Down %"
        }
    }
}

/// ACTIVE is watched; PAUSED isn't; TRIGGERED is a one-time alert that fired (done, until resumed).
nonisolated enum AlertStatus: String, Sendable {
    case active = "ACTIVE"
    case paused = "PAUSED"
    case triggered = "TRIGGERED"
}

/// One price alert. It lives on the SERVER (that's what watches every live price, also while the phone sleeps),
/// so unlike the watchlist and the ledger it has no SwiftData copy: see `AlertsRepository`.
nonisolated struct PriceAlert: Identifiable, Equatable, Sendable {
    /// Made on the phone (a UUID), so a retried create is recognised, never a second alert.
    let id: String
    let coinID: String
    let kind: AlertKind
    /// PRICE kinds: the line. Money stays `Decimal`.
    var price: Decimal?
    /// PRICE kinds: judged in this currency at today's rate ("above €65,000" stays euros when the dollar moves).
    var currency: Currency?
    /// CHANGE kinds: the 24 h move in percent, always positive (the kind says up or down).
    var percent: Double?
    /// Fires every time the price comes back to the line, not just once.
    var repeats = false
    var status: AlertStatus = .active
    /// A repeating alert that fired waits for the price to move back past the line before it can fire again.
    var armed = true
    var triggerCount = 0

    var isPaused: Bool { status == .paused }
}

/// What the person fills in; the repository adds the id.
nonisolated struct AlertDraft: Equatable, Sendable {
    let coinID: String
    let kind: AlertKind
    var price: Decimal?
    var currency: Currency?
    var percent: Double?
    var repeats = false
}

/// A fired alert, as the notifications list and the in-app banner show it.
nonisolated struct AppNotification: Identifiable, Equatable, Sendable {
    let id: String
    /// Tapping it opens this coin's detail (nil only for a kind a newer server adds).
    let coinID: String?
    /// Written by the server, ready to show: "Bitcoin above €65,000".
    let title: String
    /// "BTC is at €65,120.40 (+3.12% in 24 h)."
    let body: String
    let createdAt: Date
    var isRead: Bool
}

/// One page of notifications, newest first.
nonisolated struct NotificationsPage: Equatable, Sendable {
    let items: [AppNotification]
    let unreadCount: Int
    /// Pass back for the next page; nil = this was the last.
    let nextCursor: String?
}

/// The server's limits, so the editor says what's wrong before a round trip does (API_CONTRACT.md). The server
/// checks again; these only make the message instant.
nonisolated enum AlertRules {
    static let minPercent = 0.01
    static let maxPercent = 1_000.0
    /// A coin can't fall more than 100 %; the server stops at 99 % so the alert can ever fire.
    static let maxFallPercent = 99.0

    /// The price line, or nil = fine. Blank and not-a-number are told apart: "Enter a price" helps more.
    static func priceError(_ text: String, locale: Locale = .autoupdatingCurrent) -> String? {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return "Enter a price" }
        guard let value = DecimalInput.parse(text, locale: locale) else { return "That is not a number" }
        guard value > 0 else { return "The price must be more than zero" }
        // Money travels as text with at most 20 digits before the point and 18 after (the server's pattern).
        guard fitsServer(value) else { return "That's too many digits" }
        return nil
    }

    /// The 24 h move, or nil = fine.
    static func percentError(_ text: String, kind: AlertKind, locale: Locale = .autoupdatingCurrent) -> String? {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return "Enter a percentage" }
        guard let value = parsePercent(text, locale: locale) else { return "That is not a number" }
        let max = kind == .changeDown ? maxFallPercent : maxPercent
        if value < minPercent { return "At least 0.01 %" }
        if value > max { return kind == .changeDown ? "A coin can fall at most 99 %" : "At most 1,000 %" }
        return nil
    }

    static func parsePercent(_ text: String, locale: Locale = .autoupdatingCurrent) -> Double? {
        DecimalInput.parse(text, locale: locale).map { NSDecimalNumber(decimal: $0).doubleValue }
    }

    static func fitsServer(_ value: Decimal) -> Bool {
        let text = Ledger.text(value)
        return text.wholeMatch(of: /(0|[1-9][0-9]{0,19})(\.[0-9]{1,18})?/) != nil
    }
}
