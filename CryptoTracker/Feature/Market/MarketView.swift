//
//  MarketView.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// The market list.
///
/// The view is a renderer: it switches on one state value and sends intents. It holds no
/// copy of the rows, does no filtering or sorting, and knows nothing about where coins come
/// from. Phase 3 puts a live price stream behind the same view model and this file barely
/// changes — which is the point of keeping derivation out of the body.
struct MarketView: View {
    @State private var model: MarketViewModel

    init(model: MarketViewModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        content
            .navigationTitle(AppTab.market.title)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    SortMenu(selection: $model.sortOption)
                }
            }
            .searchable(
                text: $model.searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Search name or ticker"
            )
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .screenBackground()
            .task {
                // `.task` re-runs when the view returns; only the first pass should load.
                guard model.state.isLoading else { return }
                await model.load()
            }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            CoinListSkeleton()
                .frame(maxHeight: .infinity, alignment: .top)

        case .loaded(let rows):
            list(rows)

        case .empty:
            EmptyStateView(
                symbolName: "magnifyingglass",
                title: "No matches",
                message: "Nothing in the market matches “\(model.searchText)”.",
                actionTitle: "Clear search",
                action: { model.searchText = "" }
            )
            .frame(maxHeight: .infinity)

        case .error(let error):
            ErrorView(error: error) {
                Task { await model.load() }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func list(_ rows: [MarketCoin]) -> some View {
        List {
            Section {
                ForEach(rows) { row in
                    NavigationLink(value: Route.coinDetail(id: row.id)) {
                        CoinRow(model: CoinRowModel(row, currency: model.currency))
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(Theme.Colors.separator)
                }
            } footer: {
                Text("\(rows.count) coins · seeded from bundled JSON. Live prices arrive in Phase 3.")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, Theme.Spacing.md)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .refreshable { await model.load() }
    }
}

#Preview("Market") {
    NavigationStack {
        MarketView(model: AppEnvironment.preview().makeMarketViewModel())
    }
    .environment(AppEnvironment.preview().router)
}
