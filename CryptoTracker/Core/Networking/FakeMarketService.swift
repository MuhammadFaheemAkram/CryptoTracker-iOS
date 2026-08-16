//
//  FakeMarketService.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// Serves the bundled market seed, standing in for a network call.
///
/// It behaves like a real service in the ways that matter to callers: it takes time, it
/// can fail, and it hands back DTOs that still need decoding and mapping. Screens
/// therefore have to handle loading and error states honestly rather than getting data
/// synchronously and pretending those states exist.
final class FakeMarketService: MarketService {
    static let seedResourceName = "coins_seed"

    /// Flip to exercise the error path end to end without editing any call site.
    private let shouldThrowError: Bool
    private let latency: Duration
    private let resourceName: String
    private let bundle: Bundle

    init(
        shouldThrowError: Bool = false,
        latency: Duration = .milliseconds(600),
        resourceName: String = FakeMarketService.seedResourceName,
        bundle: Bundle = .main
    ) {
        self.shouldThrowError = shouldThrowError
        self.latency = latency
        self.resourceName = resourceName
        self.bundle = bundle
    }

    func coins() async throws -> [CoinDTO] {
        try await Task.sleep(for: latency)
        if shouldThrowError { throw AppError.network }
        return try Self.decode(resourceName, from: bundle)
    }

    /// Decodes a bundled seed file.
    ///
    /// Key mapping is spelled out in `CoinDTO.CodingKeys` rather than left to
    /// `.convertFromSnakeCase` — see the note there. `SeedDecodingTests` pins every key,
    /// because a mismatch would otherwise surface as a blank screen at launch.
    static func decode(
        _ resourceName: String,
        from bundle: Bundle = .main
    ) throws -> [CoinDTO] {
        guard let url = bundle.url(forResource: resourceName, withExtension: "json") else {
            throw AppError.missingResource("\(resourceName).json")
        }

        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(MarketSeedDTO.self, from: data).coins
        } catch {
            // The underlying `DecodingError` names the offending key and path, which is
            // the only useful thing to know when a payload changes shape.
            assertionFailure("Failed to decode \(resourceName).json: \(error)")
            throw AppError.decoding
        }
    }
}
