//
//  SectionHeader.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// A small-caps section label with optional trailing content (a sort menu, a "see all").
struct SectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title.uppercased())
                .font(Theme.Typography.sectionLabel)
                .kerning(0.8)
                .foregroundStyle(Theme.Colors.textTertiary)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: Theme.Spacing.sm)

            trailing
        }
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(_ title: String) {
        self.init(title: title) { EmptyView() }
    }
}

#Preview("Section headers") {
    VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
        SectionHeader("All coins")
        SectionHeader(title: "Watchlist") {
            Button("Sort") {}
                .buttonStyle(.ct(.ghost, size: .compact))
        }
    }
    .padding(Theme.Spacing.xl)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .screenBackground()
}
