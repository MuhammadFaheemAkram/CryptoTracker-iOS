//
//  MarketRepository.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation

/// Access to market data, as the domain layer needs it: one load, then a stream.
///
/// The protocol lives here rather than next to its implementation on purpose: use cases
/// then depend on a description of what they need, and the concrete data source is a
/// choice made once at the composition root. It is also what lets tests substitute a fake
/// with no network, no bundle and no timer.
///
/// The two halves are deliberately different shapes:
///
/// - `loadSeed()` is `async` because it produces **one** value and can fail.
/// - `quotes` is a publisher because it produces **many** values and never fails.
///
/// Reaching for the wrong one is the mistake this split exists to prevent.
///
/// ### Isolation
///
/// `@MainActor` because the streaming half is Combine, whose `Subject` and `AnyPublisher`
/// carry no `Sendable` annotations. Isolating the stream to the main actor avoids wrapping
/// them in unchecked-Sendable boxes, and costs nothing: the I/O that would benefit from a
/// background thread sits behind `MarketService`, which stays nonisolated.
@MainActor
protocol MarketRepository: Sendable {

    /// Loads coin metadata together with an opening quote for each coin, and seeds the
    /// live stream with those prices so both halves start from the same numbers.
    func loadSeed() async throws -> MarketSeed

    /// The coin catalogue, held here rather than in any one view model.
    ///
    /// Market, Watchlist and Coin Detail all need the same metadata. Loading it once and
    /// publishing it means one fetch per launch and one version of the truth, instead of
    /// three screens each deciding when to fetch.
    var coins: AnyPublisher<[Coin], Never> { get }

    /// Direct lookup, for a screen that opens on a single coin.
    func coin(id: String) -> Coin?

    /// The live market: replays the current snapshot on subscribe, then emits on each tick.
    var quotes: AnyPublisher<[String: Quote], Never> { get }

    /// Whether the market is currently moving.
    var isLive: Bool { get }

    /// Phase 7B: whether the prices on screen can be trusted right now (Live / Reconnecting / Delayed…).
    var liveStatus: AnyPublisher<LiveStatus, Never> { get }
    var currentLiveStatus: LiveStatus { get }

    var interval: TickInterval { get }

    /// Starts or resumes live updates at the current interval.
    func startLiveUpdates()

    /// Halts live updates — used when the app leaves the foreground.
    func stopLiveUpdates()

    /// Changes the cadence, restarting the stream if it is running.
    func setInterval(_ interval: TickInterval)

    /// Phase 7A: one range of a coin's history from the server, in USD, oldest first.
    func loadChart(coinID: String, range: ChartRange) async throws -> [PricePoint]
}
