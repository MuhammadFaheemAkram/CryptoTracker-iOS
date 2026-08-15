//
//  EmptyStateView.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// The "nothing here yet" state — an empty watchlist, a search with no matches, a
/// portfolio before the first holding.
///
/// Always says what the user can do next; an empty screen that only states a fact is a
/// dead end.
struct EmptyStateView: View {
    let symbolName: String
    let title: String
    var message: String?
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: Theme.Spacing.lg) {
            ZStack {
                Circle()
                    .fill(Theme.Colors.accentSoft)
                    .frame(width: 88, height: 88)
                Image(systemName: symbolName)
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(Theme.Colors.accent)
            }
            .accessibilityHidden(true)

            VStack(spacing: Theme.Spacing.sm) {
                Text(title)
                    .font(Theme.Typography.title3)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .multilineTextAlignment(.center)

                if let message {
                    Text(message)
                        .font(Theme.Typography.callout)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 320)
                }
            }

            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.ct(.secondary))
                    .padding(.top, Theme.Spacing.xs)
            }
        }
        .padding(Theme.Spacing.xl)
        .frame(maxWidth: .infinity)
    }
}

#Preview("Empty states") {
    ScrollView {
        VStack(spacing: Theme.Spacing.huge) {
            EmptyStateView(
                symbolName: "star",
                title: "No coins watched yet",
                message: "Star a coin in the market and it will show up here, updating live.",
                actionTitle: "Browse the market",
                action: {}
            )
            EmptyStateView(
                symbolName: "magnifyingglass",
                title: "No matches",
                message: "Nothing in the market matches “xyz”."
            )
        }
        .padding(.vertical, Theme.Spacing.xxl)
    }
    .screenBackground()
}
