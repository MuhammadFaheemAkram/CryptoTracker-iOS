//
//  WatchlistView.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// Phase 1 shell for the Watchlist tab.
///
/// The empty state below is not a placeholder — it is the state Phase 4 ships with once
/// SwiftData is backing the list and the user simply has not starred anything yet.
struct WatchlistView: View {
    @Environment(Router.self) private var router

    var body: some View {
        EmptyStateView(
            symbolName: "star",
            title: "No coins watched yet",
            message: "Star a coin in the market and it lands here — updating live against the "
                + "same price stream.",
            actionTitle: "Go to the market",
            action: { router.select(.market) }
        )
        .frame(maxHeight: .infinity)
        .navigationTitle(AppTab.watchlist.title)
        .screenBackground()
    }
}

#Preview {
    NavigationStack {
        WatchlistView()
    }
    .environment(AppEnvironment.preview().router)
}
