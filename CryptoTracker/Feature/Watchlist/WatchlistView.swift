//
//  WatchlistView.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// The starred coins, live against the same price stream as the market.
///
/// Shares `CoinRow` with Market, without the star: on a screen where every row is watched,
/// a filled star on all of them says nothing. Removal is a swipe, which is where iOS users
/// look for it.
struct WatchlistView: View {
    @Environment(Router.self) private var router
    @State private var model: WatchlistViewModel

    init(model: WatchlistViewModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        content
            .navigationTitle(AppTab.watchlist.title)
            .toolbar {
                if !model.state.rows.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) { EditButton() }
                }
            }
            .screenBackground()
            .alert(
                "Couldn't update your watchlist",
                isPresented: Binding(
                    get: { model.actionError != nil },
                    set: { if !$0 { model.dismissError() } }
                ),
                presenting: model.actionError
            ) { _ in
                Button("OK", role: .cancel) { model.dismissError() }
            } message: { error in
                Text(error.recoverySuggestion ?? "Try again in a moment.")
            }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .empty:
            EmptyStateView(
                symbolName: "star",
                title: "No coins watched yet",
                message: "Star a coin in the market and it lands here — updating live against "
                    + "the same price stream.",
                actionTitle: "Go to the market",
                action: { router.select(.market) }
            )
            .frame(maxHeight: .infinity)

        case .loaded(let rows):
            list(rows)
        }
    }

    private func list(_ rows: [CoinRowModel]) -> some View {
        List {
            Section {
                ForEach(rows) { row in
                    NavigationLink(value: Route.coinDetail(id: row.id)) {
                        CoinRow(model: row, showsRank: false)
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(Theme.Colors.separator)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            model.remove(row.id)
                        } label: {
                            Label("Unwatch", systemImage: "star.slash")
                        }
                    }
                }
                .onDelete { model.remove(atOffsets: $0) }
                .onMove { model.move(fromOffsets: $0, toOffset: $1) }
            } footer: {
                Text("\(rows.count) watched · drag to reorder")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, Theme.Spacing.md)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }
}

#Preview("Watchlist") {
    let environment = AppEnvironment.preview()
    return NavigationStack {
        WatchlistView(model: environment.makeWatchlistViewModel())
    }
    .environment(environment)
    .environment(environment.router)
}
