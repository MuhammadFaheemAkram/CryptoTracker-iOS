//
//  ObserveQuotesUseCase.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation

/// Turns the raw price stream into a stream that also knows which way each price moved.
///
/// ```text
/// ticker.quotes   ──[BTC 67240]──[BTC 67290]──[BTC 67260]──▶
///                        │             │            │
///                      scan          scan         scan        carries the previous
///                        │             │            │         snapshot forward
///                        ▼             ▼            ▼
/// QuoteSnapshot   ──[BTC .flat]──[BTC .up ]──[BTC .down]──▶
/// ```
///
/// `scan` is the operator for "compare each value with the last one": it threads an
/// accumulator through the stream, exactly like `reduce` except it emits at every step
/// instead of only at the end.
///
/// The comparison lives here rather than in `MarketViewModel` because three screens need
/// it — Market, Watchlist and Coin Detail all flash on the same rule. Deriving it once
/// also means one subscription's worth of work regardless of how many screens are open.
@MainActor
struct ObserveQuotesUseCase {
    private let repository: MarketRepository

    init(repository: MarketRepository) {
        self.repository = repository
    }

    func execute() -> AnyPublisher<QuoteSnapshot, Never> {
        repository.quotes
            .scan(QuoteSnapshot.empty) { previous, next in
                previous.advanced(to: next)
            }
            .eraseToAnyPublisher()
    }
}
