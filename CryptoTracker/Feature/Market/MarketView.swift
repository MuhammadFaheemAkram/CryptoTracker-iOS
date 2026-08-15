//
//  MarketView.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// Phase 1 shell for the Market tab.
///
/// Phase 2 replaces the body with a `MarketViewModel` rendering the seeded coin list;
/// Phase 3 puts the Combine ticker behind it so the rows update and flash on their own.
struct MarketView: View {
    @Environment(Router.self) private var router

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.xl) {
                HeroCard(
                    eyebrow: "Combine showcase",
                    title: "A market that updates itself",
                    subtitle: "Prices stream from a simulated ticker. Search, sort and currency "
                        + "all feed one reactive pipeline, so the list re-derives instead of "
                        + "being rebuilt by hand."
                )

                EmptyStateView(
                    symbolName: "chart.line.uptrend.xyaxis",
                    title: "The market arrives in Phase 2",
                    message: "This tab is the foundation shell — navigation, theme and the row "
                        + "component are in place, waiting on data.",
                    actionTitle: "Preview the design system",
                    action: { router.push(.designSystem) }
                )
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.bottom, Theme.Spacing.xxl)
        }
        .navigationTitle(AppTab.market.title)
        .scrollContentBackground(.hidden)
        .screenBackground()
    }
}

#Preview {
    NavigationStack {
        MarketView()
    }
    .environment(AppEnvironment.preview().router)
}
