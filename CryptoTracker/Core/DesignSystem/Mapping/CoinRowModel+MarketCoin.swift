//
//  CoinRowModel+MarketCoin.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// Turns a domain `MarketCoin` into what the row actually draws.
///
/// This is where currency and locale stop being a concern: the row receives a formatted
/// string and never learns that prices are `Decimal`, that USD needs two decimals and SHIB
/// six, or that the user changed currency in Settings.
///
/// It sits beside `PriceDirection+Theme` rather than in `Data/Mapper` because this is a
/// presentation mapping — domain to pixels — not a wire mapping.
extension CoinRowModel {
    init(
        _ marketCoin: MarketCoin,
        currency: DisplayCurrency,
        locale: Locale = .autoupdatingCurrent
    ) {
        self.init(
            id: marketCoin.coin.id,
            rank: marketCoin.coin.rank,
            symbol: marketCoin.coin.symbol.uppercased(),
            name: marketCoin.coin.name,
            // Phase 7A: really converted (price × today's rate), not a dollar figure with another symbol.
            priceText: MoneyFormatter.price(
                currency.fromUSD(marketCoin.quote.price),
                code: currency.code,
                locale: locale
            ),
            changePercent: marketCoin.quote.change24hPct,
            sparkline: marketCoin.coin.sparkline,
            direction: marketCoin.direction,
            isWatched: marketCoin.isWatched
        )
    }
}
