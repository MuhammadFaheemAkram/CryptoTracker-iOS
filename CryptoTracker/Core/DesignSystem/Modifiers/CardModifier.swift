//
//  CardModifier.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// The app's card surface: elevated fill, hairline border, soft shadow.
///
/// A modifier rather than a wrapper view, so a card never adds a layout container that
/// interferes with the content's own sizing.
struct CardModifier: ViewModifier {
    var padding: CGFloat
    var cornerRadius: CGFloat
    var fill: Color
    var showsShadow: Bool

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(fill, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .hairlineBorder(cornerRadius: cornerRadius)
            .shadow(
                color: showsShadow ? Theme.Elevation.cardColor : .clear,
                radius: Theme.Elevation.cardRadius,
                x: 0,
                y: Theme.Elevation.cardY
            )
    }
}

extension View {
    /// Wraps the view in the standard card surface.
    func ctCard(
        padding: CGFloat = Theme.Spacing.lg,
        cornerRadius: CGFloat = Theme.Radius.lg,
        fill: Color = Theme.Colors.surface,
        showsShadow: Bool = true
    ) -> some View {
        modifier(
            CardModifier(
                padding: padding,
                cornerRadius: cornerRadius,
                fill: fill,
                showsShadow: showsShadow
            )
        )
    }
}
