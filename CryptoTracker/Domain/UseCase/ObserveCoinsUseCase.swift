//
//  ObserveCoinsUseCase.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation

/// Streams the coin catalogue.
///
/// Static data delivered as a stream, which looks odd until you consider the alternative:
/// the catalogue is empty until the seed loads, and three screens need to know when that
/// happens. A publisher says "here it is, and here it is again if it ever changes"; a
/// getter would need each screen to poll or to be told.
@MainActor
struct ObserveCoinsUseCase {
    private let repository: MarketRepository

    init(repository: MarketRepository) {
        self.repository = repository
    }

    func execute() -> AnyPublisher<[Coin], Never> {
        repository.coins
    }

    func coin(id: String) -> Coin? {
        repository.coin(id: id)
    }
}
