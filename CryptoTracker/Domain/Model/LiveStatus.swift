//
//  LiveStatus.swift
//  CryptoTracker
//
//  Phase 7B: can the prices on screen be trusted right now?
//

import Foundation

/// What the Market's chip says. Not just "is the socket open": a perfectly healthy connection can carry old
/// prices (the exchanges stopped feeding the server), and the server marks those quotes stale.
nonisolated enum LiveStatus: Equatable, Sendable {
    /// The app isn't on screen.
    case off
    /// Opening the first connection.
    case connecting
    /// Prices arrive as they move.
    case live
    /// The Paused setting: connected, no prices (alerts still arrive).
    case paused
    /// The connection dropped; prices come by REST meanwhile.
    case reconnecting
    /// Prices may be old: most quotes are stale, or the server asked us not to reconnect.
    case delayed

    var title: String {
        switch self {
        case .off, .paused: "Paused"
        case .connecting: "Connecting"
        case .live: "Live"
        case .reconnecting: "Reconnecting"
        case .delayed: "Delayed"
        }
    }

    /// For VoiceOver: the chip's colour alone says nothing.
    var accessibilityLabel: String {
        switch self {
        case .off, .paused: "Live updates paused"
        case .connecting: "Connecting to live prices"
        case .live: "Prices are updating live"
        case .reconnecting: "Reconnecting; prices are refreshed every few seconds meanwhile"
        case .delayed: "Prices may be delayed"
        }
    }

    /// The stream's state plus the prices themselves. More than half the coins stale = the market itself is
    /// delayed, whatever the socket says.
    static func of(_ status: StreamStatus, quotes: [String: Quote]) -> LiveStatus {
        let mostlyStale = !quotes.isEmpty && quotes.values.filter(\.isStale).count * 2 > quotes.count
        switch status {
        case .off: return .off
        case .paused: return .paused
        case .connecting: return .connecting
        case .live: return mostlyStale ? .delayed : .live
        case .reconnecting: return .reconnecting
        case .gaveUp: return .delayed
        }
    }
}
