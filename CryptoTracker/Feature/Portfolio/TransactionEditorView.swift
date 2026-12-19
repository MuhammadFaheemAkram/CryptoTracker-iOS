//
//  TransactionEditorView.swift
//  CryptoTracker
//
//  Phase 7A: the form for a buy, a sale or a transfer in.
//

import SwiftUI

/// Presented from the root (any tab can ask for it). The type and the coin are fixed once saved: the API
/// refuses to change them (delete and add instead), so editing shows them read-only.
struct TransactionEditorView: View {
    @State private var model: TransactionEditorViewModel
    private let onFinish: () -> Void

    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case amount, price, fee, note
    }

    init(model: TransactionEditorViewModel, onFinish: @escaping () -> Void) {
        _model = State(initialValue: model)
        self.onFinish = onFinish
    }

    var body: some View {
        NavigationStack {
            Form {
                typeSection
                coinSection
                numbersSection
                detailsSection
                if let error = model.saveError {
                    errorRow(error)
                } else if let message = model.validation.firstMessage {
                    validationRow(message)
                }
                totalSection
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
                }
            }
        }
    }

    // MARK: - Sections

    @ViewBuilder
    private var typeSection: some View {
        if !model.mode.isEditing {
            Section {
                Picker("Type", selection: $model.form.type) {
                    ForEach(TransactionType.allCases) { type in
                        Text(type.title).tag(type)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
        }
    }

    private var coinSection: some View {
        Section("Coin") {
            if model.mode.isEditing, let coin = model.selectedCoin {
                LabeledContent(model.form.type.title) {
                    Text("\(coin.symbol.uppercased()) · \(coin.name)")
                }
            } else {
                Picker("Coin", selection: Binding(
                    get: { model.form.coinID ?? "" },
                    set: { model.form.coinID = $0.isEmpty ? nil : $0 }
                )) {
                    if model.form.coinID == nil {
                        Text("Choose a coin").tag("")
                    }
                    ForEach(model.coins) { coin in
                        Text("\(coin.symbol.uppercased()) · \(coin.name)").tag(coin.id)
                    }
                }
                .pickerStyle(.navigationLink)
            }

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
            if model.form.type == .sell, let held = model.heldNow, let coin = model.selectedCoin {
                LabeledContent("You hold") {
                    Text(MoneyFormatter.amount(held, symbol: coin.symbol, maxFractionDigits: 18))
                }
            }
        }
    }

    private var numbersSection: some View {
        Section {
            field("Amount", text: $model.form.amount, placeholder: "0.0", focus: .amount, error: model.validation.amountError)
            field(model.form.type == .sell ? "Price sold at" : "Price per coin", text: $model.form.price, placeholder: "0.00", focus: .price, error: model.validation.priceError)
            if model.currentPrice != nil {
                Button("Use current price") {
                    model.useCurrentPrice()
                    focusedField = nil
                }
                .font(Theme.Typography.callout)
            }
            field("Fee", text: $model.form.fee, placeholder: "Optional", focus: .fee, error: model.validation.feeError)
            Picker("Currency", selection: $model.form.currency) {
                ForEach(model.currencies) { currency in
                    Text("\(currency.flag) \(currency.code)").tag(currency)
                }
            }
        } header: {
            Text("Numbers")
        } footer: {
            Text(model.form.type == .transferIn
                 ? "Coins you received: an airdrop, a gift, from another wallet. The price is what they were worth (0 is fine)."
                 : "Prices and the fee are in the currency you paid in. Each is converted at its own day's rate.")
        }
    }

    private var detailsSection: some View {
        Section("Details") {
            DatePicker("Date", selection: $model.form.executedAt, in: ...Date.now)
            TextField("Note (optional)", text: $model.form.note, axis: .vertical)
                .lineLimit(1...4)
                .focused($focusedField, equals: .note)
        }
    }

    @ViewBuilder
    private var totalSection: some View {
        if let total = model.totalText {
            Section(model.totalLabel) {
                Text(total)
                    .font(Theme.Typography.priceLarge)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .contentTransition(.numericText())
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    // MARK: - Pieces

    private func field(_ label: String, text: Binding<String>, placeholder: String, focus: Field, error: String?) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            LabeledContent(label) {
                TextField(placeholder, text: text)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .focused($focusedField, equals: focus)
                    .font(Theme.Typography.price)
            }
            if let error {
                Text(error)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.negative)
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

#Preview("Add a purchase") {
    let environment = AppEnvironment.preview()
    return TransactionEditorView(
        model: environment.makeTransactionEditorViewModel(for: .addTransaction(coinID: "bitcoin", type: .buy)),
        onFinish: {}
    )
    .task { _ = try? await environment.loadMarket.execute() }
}
