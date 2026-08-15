//
//  Theme.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// The single source of truth for every visual constant in the app.
///
/// Colours resolve from the asset catalog (`Assets.xcassets/Colors`), so light and dark
/// are defined in one place and views never hardcode a hex value. Sizes, type, motion and
/// elevation live here too — a screen that reaches for a raw number instead of a token is
/// a code-review finding, not a shortcut.
enum Theme {

    // MARK: - Colour

    /// Semantic colour roles. Names describe *purpose* (`textSecondary`), never
    /// appearance (`grey`), so a palette change never forces a rename.
    enum Colors {
        // Surfaces
        static var background: Color { Color(.ctBackground) }
        static var backgroundTop: Color { Color(.ctBackgroundTop) }
        static var surface: Color { Color(.ctSurface) }
        static var surfaceElevated: Color { Color(.ctSurfaceElevated) }
        static var surfaceMuted: Color { Color(.ctSurfaceMuted) }
        static var separator: Color { Color(.ctSeparator) }

        // Content
        static var textPrimary: Color { Color(.ctTextPrimary) }
        static var textSecondary: Color { Color(.ctTextSecondary) }
        static var textTertiary: Color { Color(.ctTextTertiary) }

        // Brand
        static var accent: Color { Color(.ctAccent) }
        static var accentSoft: Color { Color(.ctAccentSoft) }
        static var gradientStart: Color { Color(.ctGradientStart) }
        static var gradientEnd: Color { Color(.ctGradientEnd) }

        // Market signal
        static var positive: Color { Color(.ctPositive) }
        static var positiveSoft: Color { Color(.ctPositiveSoft) }
        static var negative: Color { Color(.ctNegative) }
        static var negativeSoft: Color { Color(.ctNegativeSoft) }

        /// The brand gradient: violet into cyan, used for primary actions and hero cards.
        static var brandGradient: LinearGradient {
            LinearGradient(
                colors: [gradientStart, gradientEnd],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }

        /// Full-screen backdrop — a barely-there vertical wash that keeps cards legible
        /// without competing with them.
        static var screenGradient: LinearGradient {
            LinearGradient(
                colors: [backgroundTop, background],
                startPoint: .top,
                endPoint: .bottom
            )
        }

        /// Hairline used for card and control borders.
        static var hairline: Color { separator.opacity(0.7) }
    }

    // MARK: - Layout

    /// A 4-point spacing scale. Every gap in the app is one of these values.
    enum Spacing {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 20
        static let xxl: CGFloat = 24
        static let xxxl: CGFloat = 32
        static let huge: CGFloat = 44
    }

    /// Corner radii, paired with the component sizes that use them.
    enum Radius {
        static let xs: CGFloat = 6
        static let sm: CGFloat = 10
        static let md: CGFloat = 14
        static let lg: CGFloat = 20
        static let xl: CGFloat = 28
        /// Large enough to read as a capsule at any height.
        static let pill: CGFloat = 999
    }

    /// Fixed component metrics that must stay consistent across screens.
    enum Size {
        static let glyph: CGFloat = 40
        static let glyphLarge: CGFloat = 56
        static let rowMinHeight: CGFloat = 64
        static let sparklineWidth: CGFloat = 46
        static let sparklineHeight: CGFloat = 24
        static let hairline: CGFloat = 1
        static let iconButton: CGFloat = 32
    }

    // MARK: - Type

    /// Text styles are built from Dynamic Type styles (`.body`, `.headline`, …) rather
    /// than fixed point sizes, so the whole app scales with the user's setting.
    ///
    /// Rounded is used for names and numerals; the default face is used for prose.
    enum Typography {
        static var largeTitle: Font { .system(.largeTitle, design: .rounded, weight: .bold) }
        static var title: Font { .system(.title2, design: .rounded, weight: .bold) }
        static var title3: Font { .system(.title3, design: .rounded, weight: .semibold) }
        static var headline: Font { .system(.headline, design: .rounded, weight: .semibold) }
        static var body: Font { .system(.body) }
        static var callout: Font { .system(.callout) }
        static var subheadline: Font { .system(.subheadline, weight: .medium) }
        static var footnote: Font { .system(.footnote) }
        static var caption: Font { .system(.caption, weight: .medium) }
        static var caption2: Font { .system(.caption2, weight: .semibold) }

        /// Section labels: small, wide-tracked, upper-case.
        static var sectionLabel: Font { .system(.caption, design: .rounded, weight: .bold) }

        // Numerals use monospaced digits so a ticking price never shifts its neighbours.
        static var priceHero: Font { .system(.largeTitle, design: .rounded, weight: .bold).monospacedDigit() }
        static var priceLarge: Font { .system(.title3, design: .rounded, weight: .semibold).monospacedDigit() }
        static var price: Font { .system(.subheadline, design: .rounded, weight: .semibold).monospacedDigit() }
        static var priceSmall: Font { .system(.caption, design: .rounded, weight: .semibold).monospacedDigit() }
    }

    // MARK: - Elevation

    /// Card elevation. Kept deliberately soft — crypto UIs read as flat surfaces with
    /// depth coming from colour, not heavy drop shadows.
    enum Elevation {
        static var cardColor: Color { .black.opacity(0.08) }
        static let cardRadius: CGFloat = 14
        static let cardY: CGFloat = 6

        static var glowColor: Color { Theme.Colors.accent.opacity(0.35) }
        static let glowRadius: CGFloat = 18
        static let glowY: CGFloat = 8
    }

    // MARK: - Motion

    /// Named animations so timing stays consistent — and so Phase 3's live price flashes
    /// can be tuned in exactly one place.
    enum Motion {
        static var standard: Animation { .smooth(duration: 0.28) }
        static var snappy: Animation { .snappy(duration: 0.22) }
        static var bouncy: Animation { .bouncy(duration: 0.4, extraBounce: 0.08) }
        static var priceFlash: Animation { .easeOut(duration: 0.22) }
        static var priceFlashOut: Animation { .easeIn(duration: 0.45) }

        /// How long a price cell stays tinted after a tick before fading back.
        static let priceFlashHold: TimeInterval = 0.5
    }
}
