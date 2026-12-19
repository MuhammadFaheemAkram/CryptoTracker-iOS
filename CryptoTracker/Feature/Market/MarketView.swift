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
    /// Phase 7B: the bell and its unread badge.
    private let alertCenter: AlertCenter?

    init(model: MarketViewModel, alertCenter: AlertCenter? = nil) {
        _model = State(initialValue: model)
        self.alertCenter = alertCenter
    }

    var body: some View {
        content
            .navigationTitle(AppTab.market.title)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    LiveBadge(status: model.liveStatus)
                }
                if let alertCenter {
                    ToolbarItem(placement: .topBarTrailing) {
                        BellButton(center: alertCenter)
                    }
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

/// A dot and a word that say whether the prices can be trusted right now.
///
/// Worth its few lines: without it, a paused market, a dropped connection and a market that happens to be flat
/// all look identical. Phase 7B gave it five states instead of two: Live (pulsing), Connecting, Reconnecting
/// (the REST poll stands in), Delayed (the prices themselves are old), Paused.
private struct LiveBadge: View {
    let status: LiveStatus

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPulsing = false

    private var isLive: Bool { status == .live }

    private var tint: Color {
        switch status {
        case .live: Theme.Colors.positive
        case .connecting, .reconnecting: Theme.Colors.accent
        case .delayed: Theme.Colors.negative
        case .off, .paused: Theme.Colors.textTertiary
        }
    }

    private var fill: Color {
        switch status {
        case .live: Theme.Colors.positiveSoft
        case .connecting, .reconnecting: Theme.Colors.accentSoft
        case .delayed: Theme.Colors.negativeSoft
        case .off, .paused: Theme.Colors.surfaceMuted
        }
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Circle()
                .fill(tint)
                .frame(width: 6, height: 6)
                .opacity(isLive && isPulsing && !reduceMotion ? 0.35 : 1)
                .animation(
                    isLive && !reduceMotion
                        ? .easeInOut(duration: 0.9).repeatForever(autoreverses: true)
                        : .default,
                    value: isPulsing
                )
            Text(status.title)
                .font(Theme.Typography.caption2)
                .foregroundStyle(tint)
                // Toolbars hand leading items a minimal width, which truncates "Live" to
                // an ellipsis. `fixedSize` keeps the label whole.
                .fixedSize()
        }
        .padding(.horizontal, Theme.Spacing.sm)
        .padding(.vertical, 4)
        .background(fill, in: Capsule(style: .continuous))
        .animation(.default, value: status)
        .onAppear { isPulsing = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(status.accessibilityLabel)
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
