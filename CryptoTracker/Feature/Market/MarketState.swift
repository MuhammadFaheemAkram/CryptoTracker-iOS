//
//  MarketState.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// Every state the Market screen can be in — as one value, not three flags.
///
/// `isLoading` + `rows` + `errorMessage` makes "loading, with rows, and an error" a
/// representable state that someone eventually renders. An enum makes it unrepresentable.
///
/// `.loaded` carries display models rather than domain ones because currency is an input
/// to the pipeline that produces this: the price string is part of the derived result, not
/// something the view recomputes on every frame.
enum MarketState: Equatable {
    case loading
    /// Loaded successfully, but nothing matches the current search.
    case empty
    case loaded([CoinRowModel])
    case error(AppError)

    var rows: [CoinRowModel] {
        if case .loaded(let rows) = self { return rows }
        return []
    }

    var isLoading: Bool {
        self == .loading
    }
}
