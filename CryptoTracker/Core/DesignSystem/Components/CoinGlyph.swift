//
//  CoinGlyph.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// A coin's avatar: a gradient disc carrying the first letters of its symbol.
///
/// The app ships no network images and no per-coin artwork, so the colour is derived from
/// the coin's identifier. That derivation uses an FNV-1a hash rather than `hashValue`,
/// which Swift seeds randomly per process — using it would give BTC a different colour on
/// every launch.
struct CoinGlyph: View {
    let symbol: String
    var seed: String?
    var size: CGFloat = Theme.Size.glyph

    init(symbol: String, seed: String? = nil, size: CGFloat = Theme.Size.glyph) {
        self.symbol = symbol
        self.seed = seed
        self.size = size
    }

    private var palette: CoinGlyphPalette.Entry {
        CoinGlyphPalette.entry(for: seed ?? symbol)
    }

    /// Tickers are short enough to show whole ("BTC" reads, "BT" does not); anything
    /// longer is cut to three characters and allowed to shrink to fit.
    private var initials: String {
        let letters = symbol.uppercased().filter(\.isLetter)
        let source = letters.isEmpty ? symbol.uppercased() : letters
        return String(source.count <= 4 ? source.prefix(4) : source.prefix(3))
    }

    var body: some View {
        Circle()
            .fill(
                LinearGradient(
                    colors: [palette.start, palette.end],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay {
                Text(initials)
                    .font(.system(size: size * 0.32, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .padding(.horizontal, size * 0.08)
            }
            .overlay {
                Circle().strokeBorder(.white.opacity(0.16), lineWidth: 1)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Deterministic colour assignment for coin glyphs.
enum CoinGlyphPalette {
    struct Entry: Sendable {
        let start: Color
        let end: Color
    }

    private static let entries: [(UInt32, UInt32)] = [
        (0xF7931A, 0xFFC46B),   // bitcoin orange
        (0x627EEA, 0x8FA7F5),   // ethereum indigo
        (0x00D395, 0x5BF0C4),   // mint
        (0xE84142, 0xFF7E7F),   // red
        (0x9945FF, 0xC58BFF),   // violet
        (0x2775CA, 0x62A6EE),   // blue
        (0xF3BA2F, 0xFFD873),   // amber
        (0xFF4D8D, 0xFF8FB6),   // pink
        (0x00B4D8, 0x62DFF5),   // cyan
        (0x8247E5, 0xB18BF2),   // purple
        (0x16A34A, 0x59D68A),   // green
        (0xEC4899, 0xF9A8D4)    // magenta
    ]

    static func entry(for seed: String) -> Entry {
        let index = Int(fnv1a(seed) % UInt32(entries.count))
        let pair = entries[index]
        return Entry(start: Color(hex: pair.0), end: Color(hex: pair.1))
    }

    /// FNV-1a: tiny, stable across launches and platforms. Not cryptographic — it only
    /// has to spread a few dozen coin ids across twelve buckets.
    private static func fnv1a(_ string: String) -> UInt32 {
        var hash: UInt32 = 2_166_136_261
        for byte in string.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16_777_619
        }
        return hash
    }
}

extension Color {
    /// Builds a colour from a `0xRRGGBB` literal. Used only by the glyph palette — every
    /// other colour in the app comes from the asset catalog so it can vary by appearance.
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

#Preview("Coin glyphs") {
    let symbols = ["BTC", "ETH", "SOL", "ADA", "XRP", "DOGE", "AVAX", "LINK"]
    return LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: Theme.Spacing.lg) {
        ForEach(symbols, id: \.self) { symbol in
            VStack(spacing: Theme.Spacing.sm) {
                CoinGlyph(symbol: symbol, size: Theme.Size.glyphLarge)
                Text(symbol)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        }
    }
    .padding(Theme.Spacing.xl)
    .frame(maxHeight: .infinity)
    .screenBackground()
}
