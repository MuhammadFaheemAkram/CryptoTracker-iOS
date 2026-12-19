//
//  AlertEditorView.swift
//  CryptoTracker
//
//  Phase 7B: the New alert sheet.
//

import SwiftUI

/// Presented from the root, like the transaction editor: the alerts list, Coin Detail and the empty state can
/// all ask for it. The coin and the kind can't be edited later (the API refuses; delete and create instead), so
/// this is a "new" form only.
struct AlertEditorView: View {
    @State private var model: AlertEditorViewModel
    private let onFinish: () -> Void
    @FocusState private var focused: Bool

    init(model: AlertEditorViewModel, onFinish: @escaping () -> Void) {
        _model = State(initialValue: model)
        self.onFinish = onFinish
    }

    var body: some View {
        NavigationStack {
            Form {
                coinSection
                kindSection
                targetSection
                Section {
                    Toggle("Repeat", isOn: $model.repeats)
                } footer: {
                    Text(model.repeats
                         ? "Fires every time the price comes back to the line (after moving back past it a little, so a price wobbling on the line notifies once)."
                         : "Fires once, then waits until you resume it.")
                }
                if let error = model.saveError {
                    Label(error.errorDescription ?? "Couldn't save the alert", systemImage: error.symbolName)
                        .font(Theme.Typography.footnote)
                        .foregroundStyle(Theme.Colors.negative)
                        .listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle("New alert")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { onFinish() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if model.isSaving {
                        ProgressView()
                    } else {
                        Button("Save") {
                            Task { if await model.save() { onFinish() } }
                        }
                        .fontWeight(.semibold)
                    }
                }
            }
        }
    }

    private var coinSection: some View {
        Section("Coin") {
            Picker("Coin", selection: Binding(
                get: { model.coinID ?? "" },
                set: { model.coinID = $0.isEmpty ? nil : $0 }
            )) {
                if model.coinID == nil {
                    Text("Choose a coin").tag("")
                }
                ForEach(model.coins) { coin in
                    Text("\(coin.symbol.uppercased()) · \(coin.name)").tag(coin.id)
                }
            }
            .pickerStyle(.navigationLink)
            if let error = model.coinError {
                errorText(error)
            }
        }
    }

    private var kindSection: some View {
        Section {
            Picker("When", selection: $model.kind) {
                ForEach(AlertKind.allCases) { kind in
                    Text(kind.label).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
    }

    private var targetSection: some View {
        Section {
            if model.kind.isPrice {
                field(model.kind == .priceAbove ? "Above" : "Below", text: $model.priceText, placeholder: "0.00", error: model.priceError)
                Picker("Currency", selection: $model.currency) {
                    ForEach(model.currencies) { currency in
                        Text("\(currency.flag) \(currency.code)").tag(currency)
                    }
                }
                if model.currentPrice != nil {
                    Button("Use current price") {
                        model.useCurrentPrice()
                        focused = false
                    }
                    .font(Theme.Typography.callout)
                }
            } else {
                field(model.kind == .changeUp ? "Up by (%)" : "Down by (%)", text: $model.percentText, placeholder: "10", error: model.percentError)
            }
            if let now = model.nowText {
                Text(now)
                    .font(Theme.Typography.footnote)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .contentTransition(.numericText())
            }
        } footer: {
            Text(model.footer)
        }
    }

    private func field(_ label: String, text: Binding<String>, placeholder: String, error: String?) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            LabeledContent(label) {
                TextField(placeholder, text: text)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .focused($focused)
                    .font(Theme.Typography.price)
            }
            if let error {
                errorText(error)
            }
        }
    }

    private func errorText(_ text: String) -> some View {
        Text(text)
            .font(Theme.Typography.caption)
            .foregroundStyle(Theme.Colors.negative)
    }
}
