//
//  PortfolioView.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// Phase 1 shell for the Portfolio tab.
///
/// Phase 5 adds SwiftData holdings and a `CombineLatest(quotes, holdings)` pipeline that
/// revalues the whole portfolio on every tick.
struct PortfolioView: View {
    @Environment(Router.self) private var router

    var body: some View {
        EmptyStateView(
            symbolName: "chart.pie",
            title: "No holdings yet",
            message: "Add what you hold and CryptoTracker values it continuously — total, "
                + "profit and loss, all moving with the market.",
            actionTitle: "Go to the market",
            action: { router.select(.market) }
        )
        .frame(maxHeight: .infinity)
        .navigationTitle(AppTab.portfolio.title)
        .screenBackground()
    }
}

#Preview {
    NavigationStack {
        PortfolioView()
    }
    .environment(AppEnvironment.preview().router)
}
