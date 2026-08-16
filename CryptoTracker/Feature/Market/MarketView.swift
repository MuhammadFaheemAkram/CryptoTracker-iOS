//
//  MarketView.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// The live market list.
///
/// The view is a renderer: it switches on one state value and sends intents. Between
/// Phase 2 and Phase 3 the prices behind it started moving on a timer, search gained a
/// debounce, and rows learned to flash — and this file gained a badge. That is the whole
/// point of keeping derivation in the view model.
struct MarketView: View {
    @State private var model: MarketViewModel

    init(model: MarketViewModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        content
            .navigationTitle(AppTab.market.title)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    LiveBadge(isLive: model.isLive)
                }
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
            .alert(
                "Couldn't update your watchlist",
                isPresented: Binding(
                    get: { model.watchError != nil },
                    set: { if !$0 { model.dismissWatchError() } }
                ),
                presenting: model.watchError
            ) { _ in
                Button("OK", role: .cancel) { model.dismissWatchError() }
            } message: { error in
                Text(error.recoverySuggestion ?? "Try again in a moment.")
            }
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
                action: { model.clearSearch() }
            )
            .frame(maxHeight: .infinity)

        case .error(let error):
            ErrorView(error: error) {
                Task { await model.load() }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func list(_ rows: [CoinRowModel]) -> some View {
        List {
            Section {
                ForEach(rows) { row in
                    NavigationLink(value: Route.coinDetail(id: row.id)) {
                        // The star is a `Button` inside a `NavigationLink`. `List` gives
                        // buttons priority over the row's own tap, so tapping the star
                        // toggles instead of pushing — outside a `List` this would need a
                        // different arrangement.
                        CoinRow(model: row) { model.toggleStar(row.id) }
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(Theme.Colors.separator)
                }
            } footer: {
                Text("\(rows.count) coins · prices simulated by a Combine ticker")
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

/// A pulsing dot that says the market is moving.
///
/// Worth its few lines: without it, a paused ticker and a market that happens to be flat
/// look identical, and the user has no way to tell the difference.
private struct LiveBadge: View {
    let isLive: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPulsing = false

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Circle()
                .fill(isLive ? Theme.Colors.positive : Theme.Colors.textTertiary)
                .frame(width: 6, height: 6)
                .opacity(isLive && isPulsing && !reduceMotion ? 0.35 : 1)
                .animation(
                    isLive && !reduceMotion
                        ? .easeInOut(duration: 0.9).repeatForever(autoreverses: true)
                        : .default,
                    value: isPulsing
                )
            Text(isLive ? "Live" : "Paused")
                .font(Theme.Typography.caption2)
                .foregroundStyle(isLive ? Theme.Colors.positive : Theme.Colors.textTertiary)
                // Toolbars hand leading items a minimal width, which truncates "Live" to
                // an ellipsis. `fixedSize` keeps the label whole.
                .fixedSize()
        }
        .padding(.horizontal, Theme.Spacing.sm)
        .padding(.vertical, 4)
        .background(
            (isLive ? Theme.Colors.positiveSoft : Theme.Colors.surfaceMuted),
            in: Capsule(style: .continuous)
        )
        .onAppear { isPulsing = true }
        .accessibilityLabel(isLive ? "Prices are updating live" : "Live updates paused")
    }
}

#Preview("Market") {
    let environment = AppEnvironment.preview()
    return NavigationStack {
        MarketView(model: environment.makeMarketViewModel())
    }
    .environment(environment)
    .environment(environment.router)
}
