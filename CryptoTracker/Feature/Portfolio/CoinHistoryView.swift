//
//  CoinHistoryView.swift
//  CryptoTracker
//
//  Phase 7A: one coin's transactions.
//

import SwiftUI

struct CoinHistoryView: View {
    @Environment(Router.self) private var router
    @State private var model: CoinHistoryViewModel

    init(model: CoinHistoryViewModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        List {
            if model.rows.isEmpty {
                Text("No transactions for this coin.")
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .listRowBackground(Color.clear)
            }
            ForEach(model.rows) { row in
                Button {
                    router.present(.editTransaction(id: row.id))
                } label: {
                    HistoryRow(row: row)
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        model.delete(id: row.id)
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle(model.title)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    ForEach(TransactionType.allCases) { type in
                        Button(type.title) {
                            router.present(.addTransaction(coinID: model.coinID, type: type))
                        }
                    }
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Add a transaction")
            }
        }
        .alert(
            "Couldn't delete it",
            isPresented: Binding(
                get: { model.actionError != nil },
                set: { if !$0 { model.dismissError() } }
            ),
            presenting: model.actionError
        ) { _ in
            Button("OK", role: .cancel) { model.dismissError() }
        } message: { error in
            Text(error.errorDescription ?? "Try again in a moment.")
        }
    }
}

private struct HistoryRow: View {
    let row: TransactionRow

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Theme.Spacing.xs) {
                    Text(row.title)
                        .font(Theme.Typography.headline)
                        .foregroundStyle(Theme.Colors.textPrimary)
                    if row.transaction.isPending {
                        Image(systemName: "icloud.slash")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Colors.textTertiary)
                            .accessibilityLabel("Not synced yet")
                    }
                }
                Text(row.detail)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                Text(row.transaction.executedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(Theme.Typography.caption2)
                    .foregroundStyle(Theme.Colors.textTertiary)
                if let note = row.transaction.note {
                    Text(note)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .lineLimit(2)
                }
            }
            Spacer()
            Text(row.total)
                .font(Theme.Typography.priceSmall)
                .foregroundStyle(Theme.Colors.textPrimary)
        }
        .padding(.vertical, Theme.Spacing.xs)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
