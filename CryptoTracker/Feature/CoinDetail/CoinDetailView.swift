//
//  CoinDetailView.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// Phase 1 shell for the coin detail screen.
///
/// It exists now so `Route.coinDetail(id:)` has a real destination and the per-tab
/// navigation stacks can be exercised end to end. Phase 4 gives it a live header, the
/// stat grid and a Swift Charts price chart fed from the ticker's accumulated history.
struct CoinDetailView: View {
    let coinID: String

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.xl) {
                HeroCard(
                    eyebrow: "Coin",
                    title: coinID.replacingOccurrences(of: "-", with: " ").capitalized,
                    subtitle: "A live price header, market stats and a Swift Charts price chart "
                        + "built from accumulated ticks arrive in Phase 4."
                )

                EmptyStateView(
                    symbolName: "chart.xyaxis.line",
                    title: "Detail arrives in Phase 4",
                    message: "The chart is fed by a bounded ring buffer of ticks, so it grows in "
                        + "front of you rather than loading all at once."
                )
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.bottom, Theme.Spacing.xxl)
        }
        .navigationTitle("Detail")
        .navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden)
        .screenBackground()
    }
}

#Preview {
    NavigationStack {
        CoinDetailView(coinID: "bitcoin")
    }
}
