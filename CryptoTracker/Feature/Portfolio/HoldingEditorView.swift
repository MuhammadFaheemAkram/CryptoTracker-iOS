//
//  HoldingEditorView.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// The add / edit holding sheet.
///
/// A `Form`, because this is exactly what forms are for and reimplementing one would mean
/// reimplementing keyboard avoidance, field focus and grouped styling for no gain.
struct HoldingEditorView: View {
    @State private var model: HoldingEditorViewModel
    private let onFinish: () -> Void

    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case amount
        case buyPrice
    }

    init(model: HoldingEditorViewModel, onFinish: @escaping () -> Void) {
        _model = State(initialValue: model)
        self.onFinish = onFinish
    }

    var body: some View {
        NavigationStack {
            Form {
                coinSection
                amountSection
                if let message = model.validationMessage, !message.isEmpty {
                    validationRow(message)
                }
                if let error = model.saveError {
                    errorRow(error)
                }
                previewSection
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle(model.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { onFinish() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if model.save() { onFinish() }
                    }
                    .fontWeight(.semibold)
                    .disabled(!model.canSave)
                }
            }
        }
    }

    // MARK: - Sections

    private var coinSection: some View {
        Section("Coin") {
            Picker("Coin", selection: Binding(
                get: { model.selectedCoinID ?? "" },
                set: { model.select($0) }
            )) {
                if model.selectedCoinID == nil {
                    Text("Choose a coin").tag("")
                }
                ForEach(model.coins) { coin in
                    Text("\(coin.symbol.uppercased()) · \(coin.name)").tag(coin.id)
                }
            }
            .pickerStyle(.navigationLink)

            if let coin = model.selectedCoin, let price = model.currentPriceText {
                LabeledContent {
                    Text(price)
                        .font(Theme.Typography.price)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .contentTransition(.numericText())
                } label: {
                    HStack(spacing: Theme.Spacing.sm) {
                        CoinGlyph(symbol: coin.symbol, seed: coin.id, size: 26)
                        Text("Current price")
                    }
                }
            }
        }
    }

    private var amountSection: some View {
        Section {
            LabeledContent("Amount") {
                TextField("0.0", text: $model.amountText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .focused($focusedField, equals: .amount)
                    .font(Theme.Typography.price)
            }

            LabeledContent("Buy price") {
                TextField("0.00", text: $model.buyPriceText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .focused($focusedField, equals: .buyPrice)
                    .font(Theme.Typography.price)
            }

            if model.currentPrice != nil {
                Button("Use current price") {
                    model.useCurrentPrice()
                    focusedField = nil
                }
                .font(Theme.Typography.callout)
            }
        } header: {
            Text("Holding")
        } footer: {
            Text("Leave the buy price empty for coins that cost you nothing — an airdrop "
                 + "counts as pure profit.")
        }
    }

    @ViewBuilder
    private var previewSection: some View {
        if let preview = model.previewValue {
            Section("Worth now") {
                Text(preview)
                    .font(Theme.Typography.priceLarge)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .contentTransition(.numericText())
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    private func validationRow(_ message: String) -> some View {
        Label(message, systemImage: "info.circle")
            .font(Theme.Typography.footnote)
            .foregroundStyle(Theme.Colors.textSecondary)
            .listRowBackground(Color.clear)
    }

    private func errorRow(_ error: AppError) -> some View {
        Label(error.errorDescription ?? "Couldn't save", systemImage: error.symbolName)
            .font(Theme.Typography.footnote)
            .foregroundStyle(Theme.Colors.negative)
            .listRowBackground(Color.clear)
    }
}

#Preview("Add holding") {
    let environment = AppEnvironment.preview()
    return HoldingEditorView(
        model: environment.makeHoldingEditorViewModel(for: .addHolding(coinID: "bitcoin")),
        onFinish: {}
    )
    .task { _ = try? await environment.loadMarket.execute() }
}
