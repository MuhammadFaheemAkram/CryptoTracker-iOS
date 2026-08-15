//
//  HeroCard.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// A brand-gradient panel used for screen headers — the portfolio total in Phase 5, and
/// the "what this screen will be" cards on the Phase 1 placeholders.
///
/// The decorative discs are drawn inside a clipped container rather than as shadows so
/// the card keeps crisp edges at any corner radius.
struct HeroCard<Content: View>: View {
    var eyebrow: String?
    let title: String
    var subtitle: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            if let eyebrow {
                Text(eyebrow.uppercased())
                    .font(Theme.Typography.caption2)
                    .kerning(1.0)
                    .foregroundStyle(.white.opacity(0.75))
            }

            Text(title)
                .font(Theme.Typography.title)
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)

            if let subtitle {
                Text(subtitle)
                    .font(Theme.Typography.callout)
                    .foregroundStyle(.white.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }

            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.xl)
        .background {
            ZStack {
                Theme.Colors.brandGradient
                Circle()
                    .fill(.white.opacity(0.10))
                    .frame(width: 190, height: 190)
                    .offset(x: 130, y: -96)
                Circle()
                    .fill(.white.opacity(0.07))
                    .frame(width: 130, height: 130)
                    .offset(x: 96, y: 78)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.xl, style: .continuous))
        .brandGlow()
    }
}

extension HeroCard where Content == EmptyView {
    init(eyebrow: String? = nil, title: String, subtitle: String? = nil) {
        self.init(eyebrow: eyebrow, title: title, subtitle: subtitle) { EmptyView() }
    }
}

#Preview("Hero card") {
    ScrollView {
        VStack(spacing: Theme.Spacing.lg) {
            HeroCard(
                eyebrow: "Total value",
                title: "$18,402.51",
                subtitle: "+$1,204.30 (7.02%) today"
            )
            HeroCard(eyebrow: "Phase 3", title: "Live prices, powered by Combine") {
                Button("See the pipeline") {}
                    .buttonStyle(.ct(.secondary, size: .compact))
                    .padding(.top, Theme.Spacing.xs)
            }
        }
        .padding(Theme.Spacing.lg)
    }
    .screenBackground()
}
