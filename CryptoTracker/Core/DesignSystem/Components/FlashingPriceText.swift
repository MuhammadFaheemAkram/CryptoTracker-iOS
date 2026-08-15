//
//  FlashingPriceText.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// A price that reacts when it changes: the digits roll over with `.numericText()` and a
/// green or red wash pulses behind them.
///
/// This is the visible payoff of the Combine ticker in Phase 3 — the pipeline decides
/// *what* changed and in which direction, this view decides how that reads. The component
/// keeps its own flash state so a list of forty rows does not push forty pieces of
/// transient animation state up into a view model.
struct FlashingPriceText: View {
    let text: String
    var direction: PriceDirection = .flat
    var font: Font = Theme.Typography.price
    var color: Color = Theme.Colors.textPrimary

    /// A change is identified by a monotonic token, not by the direction alone: two
    /// consecutive upticks must restart the flash, and comparing `.up` to `.up` would not.
    private struct Flash: Equatable {
        let direction: PriceDirection
        let token: Int
    }

    @State private var flash: Flash?
    @State private var token = 0

    var body: some View {
        Text(text)
            .font(font)
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .contentTransition(.numericText())
            .animation(Theme.Motion.standard, value: text)
            .padding(.horizontal, Theme.Spacing.xs)
            .padding(.vertical, 1)
            .background {
                RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous)
                    .fill(flash?.direction.softTint ?? .clear)
            }
            .onChange(of: text) { _, _ in
                guard direction != .flat else { return }
                token += 1
                withAnimation(Theme.Motion.priceFlash) {
                    flash = Flash(direction: direction, token: token)
                }
            }
            .task(id: flash) {
                guard flash != nil else { return }
                try? await Task.sleep(for: .seconds(Theme.Motion.priceFlashHold))
                guard !Task.isCancelled else { return }
                withAnimation(Theme.Motion.priceFlashOut) { flash = nil }
            }
    }
}

#Preview("Flashing price") {
    struct Demo: View {
        @State private var price: Decimal = 67_240.50
        @State private var direction: PriceDirection = .flat

        var body: some View {
            VStack(spacing: Theme.Spacing.xl) {
                FlashingPriceText(
                    text: MoneyFormatter.price(price, code: "USD"),
                    direction: direction,
                    font: Theme.Typography.priceHero
                )
                HStack(spacing: Theme.Spacing.md) {
                    Button("Tick up") {
                        price += 120
                        direction = .up
                    }
                    .buttonStyle(.ct(.secondary, size: .compact))

                    Button("Tick down") {
                        price -= 90
                        direction = .down
                    }
                    .buttonStyle(.ct(.secondary, size: .compact))
                }
            }
            .padding(Theme.Spacing.xl)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .screenBackground()
        }
    }
    return Demo()
}
