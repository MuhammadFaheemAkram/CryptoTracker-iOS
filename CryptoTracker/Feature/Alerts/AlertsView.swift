//
//  AlertsView.swift
//  CryptoTracker
//
//  Phase 7B: the list of price alerts (Settings → Price alerts).
//

import SwiftUI

struct AlertsView: View {
    @Environment(Router.self) private var router
    @State private var model: AlertsViewModel
    /// Deleting asks first. An `.alert`, not a `confirmationDialog`: on iOS 26 the dialog is a popover anchored
    /// to its view, and inside a List it can point at the wrong row.
    @State private var pendingDelete: AlertRow?

    init(model: AlertsViewModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        content
            .screenBackground()
            .navigationTitle("Price alerts")
            .toolbar {
                if model.content != .signedOut {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            router.present(.newAlert(coinID: nil))
                        } label: {
                            Image(systemName: "plus")
                        }
                        .disabled(model.isAtLimit)
                        .accessibilityLabel("New price alert")
                    }
                }
            }
            .task { await model.load() }
            .refreshable { await model.load() }
            .alert(
                "Delete this alert?",
                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                presenting: pendingDelete
            ) { row in
                Button("Delete", role: .destructive) { model.delete(row.id) }
                Button("Cancel", role: .cancel) {}
            } message: { row in
                // Not `target.lowercased()`: that lowercases the currency too ("us$1,000", found in the live check).
                Text("\(row.name) · \(row.target). Notifications it already sent stay in the list.")
            }
            .alert(
                "Couldn't change the alert",
                isPresented: Binding(get: { model.actionError != nil }, set: { if !$0 { model.actionError = nil } }),
                presenting: model.actionError
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { error in
                Text(error.errorDescription ?? "Try again in a moment.")
            }
    }

    @ViewBuilder
    private var content: some View {
        switch model.content {
        case .signedOut:
            EmptyStateView(
                symbolName: "bell.badge",
                title: "Sign in for price alerts",
                message: "The server watches every price for you, also while your phone sleeps, so alerts belong to an account.",
                actionTitle: "Sign in",
                action: { router.present(.signIn) }
            )
        case .loading:
            LoadingView()
        case .failed(let error):
            ErrorView(error: error) { Task { await model.load() } }
        case .loaded(let rows) where rows.isEmpty:
            EmptyStateView(
                symbolName: "bell",
                title: "No price alerts yet",
                message: "\"Bitcoin above €65,000\", \"Solana down 10 % in 24 h\": you'll get a notification the moment it happens.",
                actionTitle: "New alert",
                action: { router.present(.newAlert(coinID: nil)) }
            )
        case .loaded(let rows):
            list(rows)
        }
    }

    private func list(_ rows: [AlertRow]) -> some View {
        List {
            Section {
                ForEach(rows) { row in
                    AlertRowView(
                        row: row,
                        isBusy: model.busyIDs.contains(row.id),
                        onPause: { model.setPaused(row.id, paused: $0) }
                    )
                    .listRowBackground(Color.clear)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            pendingDelete = row
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            } footer: {
                Text(model.isAtLimit
                     ? "That's the most alerts one account can have (\(model.limit)). Delete one to add another."
                     : "\(rows.count) of \(model.limit). Swipe left to delete.")
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }
}

private struct AlertRowView: View {
    let row: AlertRow
    let isBusy: Bool
    let onPause: (Bool) -> Void

    /// The switch reads "watching": on = active. A one-time alert that fired is off until resumed.
    private var isWatching: Bool { row.alert.status == .active }

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            CoinGlyph(symbol: row.symbol, seed: row.alert.coinID, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(row.symbol) · \(row.target)")
                    .font(Theme.Typography.headline)
                    .foregroundStyle(isWatching ? Theme.Colors.textPrimary : Theme.Colors.textSecondary)
                Text(row.detail)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            Spacer()
            Toggle("Watching", isOn: Binding(get: { isWatching }, set: { onPause(!$0) }))
                .labelsHidden()
                .disabled(isBusy)
                .accessibilityLabel(isWatching ? "Pause this alert" : "Resume this alert")
        }
        .padding(.vertical, Theme.Spacing.xs)
        .accessibilityElement(children: .combine)
    }
}
