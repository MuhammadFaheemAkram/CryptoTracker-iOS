//
//  APIDate.swift
//  CryptoTracker
//
//  Phase 7A: the API's times, read and written.
//

import Foundation

/// The API writes ISO 8601 with a zone, with or without milliseconds ("2026-12-13T12:00:30.000Z",
/// "2026-12-11T15:45:00+01:00"). `ISO8601DateFormatter` needs to be told about fractional seconds, and a
/// formatter that expects them refuses a time without, so both are tried.
nonisolated enum APIDate {
    static func parse(_ text: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFraction.date(from: text) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: text)
    }

    /// Always UTC with "Z" and milliseconds: unambiguous, and what the server echoes back.
    static func format(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter.string(from: date)
    }
}
