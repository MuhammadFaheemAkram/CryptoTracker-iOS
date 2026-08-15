//
//  CTButton.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// Visual weight of a button — one per level of intent, so screens never invent a style.
enum CTButtonKind: Sendable {
    /// The single most important action on a screen. Brand gradient, glow.
    case primary
    /// Supporting action. Muted fill, brand text.
    case secondary
    /// Low-emphasis action, typically inline with content.
    case ghost
    /// Removing a holding, clearing a watchlist.
    case destructive
}

enum CTButtonSize: Sendable {
    case regular
    case compact
}

/// The app's button style.
///
/// Implemented as a `ButtonStyle` so it composes with any `Button`, and so the pressed
/// state animates from the style rather than from per-screen gesture code.
struct CTButtonStyle: ButtonStyle {
    var kind: CTButtonKind = .primary
    var size: CTButtonSize = .regular
    var fillsWidth: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        StyleBody(configuration: configuration, kind: kind, size: size, fillsWidth: fillsWidth)
    }

    /// A nested `View` because `@Environment` only tracks changes inside a real view —
    /// reading `isEnabled` directly in `makeBody` would silently never update.
    private struct StyleBody: View {
        let configuration: Configuration
        let kind: CTButtonKind
        let size: CTButtonSize
        let fillsWidth: Bool

        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(size == .regular ? Theme.Typography.headline : Theme.Typography.caption)
                .foregroundStyle(foreground)
                .padding(.horizontal, size == .regular ? Theme.Spacing.xl : Theme.Spacing.md)
                .padding(.vertical, size == .regular ? Theme.Spacing.md : Theme.Spacing.sm)
                .frame(maxWidth: fillsWidth ? .infinity : nil)
                .background(background)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay {
                    if kind == .secondary {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(Theme.Colors.hairline, lineWidth: Theme.Size.hairline)
                    }
                }
                .shadow(
                    color: kind == .primary && isEnabled ? Theme.Elevation.glowColor : .clear,
                    radius: Theme.Elevation.glowRadius,
                    x: 0,
                    y: Theme.Elevation.glowY
                )
                .opacity(isEnabled ? 1 : 0.45)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(Theme.Motion.snappy, value: configuration.isPressed)
                .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }

        private var cornerRadius: CGFloat {
            size == .regular ? Theme.Radius.md : Theme.Radius.sm
        }

        private var foreground: Color {
            switch kind {
            case .primary: .white
            case .secondary, .ghost: Theme.Colors.accent
            case .destructive: Theme.Colors.negative
            }
        }

        @ViewBuilder
        private var background: some View {
            switch kind {
            case .primary:
                Theme.Colors.brandGradient
            case .secondary:
                Theme.Colors.surfaceMuted
            case .ghost:
                Color.clear
            case .destructive:
                Theme.Colors.negativeSoft
            }
        }
    }
}

extension ButtonStyle where Self == CTButtonStyle {
    /// `Button("Add") { }.buttonStyle(.ct(.primary))`
    static func ct(
        _ kind: CTButtonKind = .primary,
        size: CTButtonSize = .regular,
        fillsWidth: Bool = false
    ) -> CTButtonStyle {
        CTButtonStyle(kind: kind, size: size, fillsWidth: fillsWidth)
    }
}

#Preview("Buttons") {
    VStack(spacing: Theme.Spacing.lg) {
        Button("Add to portfolio") {}
            .buttonStyle(.ct(.primary, fillsWidth: true))
        Button("Add to watchlist") {}
            .buttonStyle(.ct(.secondary, fillsWidth: true))
        Button("Learn more") {}
            .buttonStyle(.ct(.ghost))
        Button("Remove holding") {}
            .buttonStyle(.ct(.destructive))
        Button("Sort") {}
            .buttonStyle(.ct(.secondary, size: .compact))
        Button("Disabled") {}
            .buttonStyle(.ct(.primary, fillsWidth: true))
            .disabled(true)
    }
    .padding(Theme.Spacing.xl)
    .frame(maxHeight: .infinity)
    .screenBackground()
}
