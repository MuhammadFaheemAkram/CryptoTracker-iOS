//
//  AppError.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// The one error type that reaches the UI.
///
/// Lower layers map their own failures (decoding, SwiftData, the fake service) into a
/// case here, so views never branch on `NSError` domains and every failure has copy a
/// human wrote.
enum AppError: LocalizedError, Equatable, Sendable {
    /// The market feed could not be reached.
    case network
    /// A payload arrived but did not match the expected shape.
    case decoding
    /// A bundled resource is missing from the app.
    case missingResource(String)
    /// A requested coin, holding or watch entry no longer exists.
    case notFound
    /// The local store failed to read or write.
    case persistence(String)
    /// Something the user entered cannot be accepted. The message is written for them.
    case validation(String)
    /// Anything unclassified — always paired with a message for the log.
    case unknown(String)

    var errorDescription: String? {
        switch self {
        case .network:
            "Can't reach the market"
        case .decoding:
            "Unreadable market data"
        case .missingResource(let name):
            "Missing bundled data (\(name))"
        case .notFound:
            "Not found"
        case .persistence:
            "Couldn't save your changes"
        case .validation(let message):
            message
        case .unknown:
            "Something went wrong"
        }
    }

    var recoverySuggestion: String? {
        switch self {
        case .network:
            "Check your connection and pull to refresh."
        case .decoding, .missingResource:
            "This looks like a bug in the app rather than something you did."
        case .notFound:
            "It may have been removed. Try going back and opening it again."
        case .persistence:
            "Try again — if it keeps happening, restart the app."
        case .validation:
            // The headline already says exactly what to change; repeating it in smaller
            // text would only add noise.
            nil
        case .unknown:
            "Try again in a moment."
        }
    }

    /// SF Symbol used by `ErrorView`, chosen per case so failures are distinguishable
    /// at a glance.
    var symbolName: String {
        switch self {
        case .network: "wifi.exclamationmark"
        case .decoding, .missingResource: "doc.questionmark"
        case .notFound: "magnifyingglass"
        case .persistence: "externaldrive.badge.exclamationmark"
        case .validation: "exclamationmark.bubble"
        case .unknown: "exclamationmark.triangle"
        }
    }
}
