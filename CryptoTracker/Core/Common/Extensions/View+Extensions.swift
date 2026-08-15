//
//  View+Extensions.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

extension View {

    /// Applies the app's full-bleed background wash and hides the system list/scroll
    /// background so screens sit on one continuous surface.
    func screenBackground() -> some View {
        background(Theme.Colors.screenGradient.ignoresSafeArea())
    }

    /// The soft elevation used by cards and floating controls.
    func cardShadow() -> some View {
        shadow(
            color: Theme.Elevation.cardColor,
            radius: Theme.Elevation.cardRadius,
            x: 0,
            y: Theme.Elevation.cardY
        )
    }

    /// A coloured glow, used to make primary actions feel lit rather than stamped on.
    func brandGlow(_ isActive: Bool = true) -> some View {
        shadow(
            color: isActive ? Theme.Elevation.glowColor : .clear,
            radius: Theme.Elevation.glowRadius,
            x: 0,
            y: Theme.Elevation.glowY
        )
    }

    /// One-pixel border that follows a shape's corner radius.
    func hairlineBorder(cornerRadius: CGFloat, color: Color = Theme.Colors.hairline) -> some View {
        overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(color, lineWidth: Theme.Size.hairline)
        )
    }
}
