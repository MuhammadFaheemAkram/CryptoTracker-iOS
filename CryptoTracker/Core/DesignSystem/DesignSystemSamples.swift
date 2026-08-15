//
//  DesignSystemSamples.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// Fixed sample data for previews and the in-app design-system gallery.
///
/// Not the app's demo data — Phase 2 introduces the bundled `coins_seed.json` that the
/// fake service decodes. These few rows exist so design-system components can be reviewed
/// without any of the app's data layers being wired up.
extension CoinRowModel {
    static let samples: [CoinRowModel] = [
        CoinRowModel(
            id: "bitcoin",
            rank: 1,
            symbol: "BTC",
            name: "Bitcoin",
            priceText: MoneyFormatter.price(Decimal(string: "67240.50")!, code: "USD"),
            changePercent: 2.41,
            sparkline: [64.2, 64.9, 64.1, 65.6, 65.2, 66.4, 66.1, 67.2],
            direction: .up,
            isWatched: true
        ),
        CoinRowModel(
            id: "ethereum",
            rank: 2,
            symbol: "ETH",
            name: "Ethereum",
            priceText: MoneyFormatter.price(Decimal(string: "3512.18")!, code: "USD"),
            changePercent: -1.24,
            sparkline: [3.62, 3.58, 3.60, 3.54, 3.55, 3.49, 3.52, 3.51],
            direction: .down,
            isWatched: false
        ),
        CoinRowModel(
            id: "solana",
            rank: 5,
            symbol: "SOL",
            name: "Solana",
            priceText: MoneyFormatter.price(Decimal(string: "148.92")!, code: "USD"),
            changePercent: 6.08,
            sparkline: [136, 138, 137, 141, 144, 143, 147, 149],
            direction: .up,
            isWatched: false
        ),
        CoinRowModel(
            id: "shiba-inu",
            rank: 14,
            symbol: "SHIB",
            name: "Shiba Inu",
            priceText: MoneyFormatter.price(Decimal(string: "0.0000241")!, code: "USD"),
            changePercent: 0,
            sparkline: [2.4100, 2.4101, 2.4099, 2.4100, 2.4101, 2.4100, 2.4099, 2.4100],
            direction: .flat,
            isWatched: false
        )
    ]
}
