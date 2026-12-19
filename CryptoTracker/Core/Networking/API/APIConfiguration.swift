//
//  APIConfiguration.swift
//  CryptoTracker
//
//  Phase 7A: where the CryptoTracker API lives.
//

import Foundation

/// The API's base URL, ending in `/v1/` so every path is relative ("market/coins", "me/watchlist").
///
/// Read, in order:
/// 1. the `CRYPTOTRACKER_API_BASE_URL` environment variable (a scheme's Run arguments, or a UI test);
/// 2. `CryptoTrackerAPIBaseURL` in Info.plist, which the build fills from `Config/CryptoTracker.xcconfig`
///    (and an untracked `Config/Local.xcconfig` for a personal address);
/// 3. the Compose stack on this Mac, so a build with no configuration at all still runs in the simulator.
nonisolated enum APIConfiguration {
    static let fallbackBaseURL = URL(string: "http://127.0.0.1:8096/v1/")!

    static var baseURL: URL {
        if let override = ProcessInfo.processInfo.environment["CRYPTOTRACKER_API_BASE_URL"],
           let url = URL(string: override) {
            return url
        }
        if let configured = Bundle.main.object(forInfoDictionaryKey: "CryptoTrackerAPIBaseURL") as? String,
           !configured.isEmpty,
           !configured.contains("$("), // the build setting wasn't expanded: no xcconfig
           let url = URL(string: configured) {
            return url
        }
        return fallbackBaseURL
    }
}
