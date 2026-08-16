//
//  SortMenu.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// Toolbar control for the market's sort order.
///
/// A `Picker` inside a `Menu` rather than a row of segmented buttons: it renders as the
/// standard iOS sort menu with a checkmark on the active option, and it keeps four choices
/// out of a toolbar that has to survive large Dynamic Type.
struct SortMenu: View {
    @Binding var selection: SortOption

    var body: some View {
        Menu {
            Picker("Sort by", selection: $selection) {
                ForEach(SortOption.allCases) { option in
                    Label(option.title, systemImage: option.symbolName)
                        .tag(option)
                }
            }
        } label: {
            HStack(spacing: Theme.Spacing.xs) {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 11, weight: .bold))
                Text(selection.shortTitle)
                    .font(Theme.Typography.caption)
            }
            .foregroundStyle(Theme.Colors.accent)
            .padding(.horizontal, Theme.Spacing.sm)
            .padding(.vertical, 5)
            .background(Theme.Colors.accentSoft, in: Capsule(style: .continuous))
        }
        .accessibilityLabel("Sort by")
        .accessibilityValue(selection.title)
    }
}

#Preview("Sort menu") {
    struct Demo: View {
        @State private var selection: SortOption = .rank
        var body: some View {
            NavigationStack {
                List(SortOption.allCases) { option in
                    Text(option.title)
                        .foregroundStyle(
                            option == selection ? Theme.Colors.accent : Theme.Colors.textSecondary
                        )
                }
                .navigationTitle("Market")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        SortMenu(selection: $selection)
                    }
                }
            }
        }
    }
    return Demo()
}
