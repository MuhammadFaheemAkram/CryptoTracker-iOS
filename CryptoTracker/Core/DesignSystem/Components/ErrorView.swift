//
//  ErrorView.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// The failure state for any async surface.
///
/// Takes an `AppError` rather than a `String` so the symbol, headline and recovery copy
/// all come from one place — a screen cannot accidentally show a network icon for a
/// storage failure.
struct ErrorView: View {
    let error: AppError
    var retryTitle: String = "Try again"
    var onRetry: (() -> Void)?

    var body: some View {
        VStack(spacing: Theme.Spacing.lg) {
            ZStack {
                Circle()
                    .fill(Theme.Colors.negativeSoft)
                    .frame(width: 88, height: 88)
                Image(systemName: error.symbolName)
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(Theme.Colors.negative)
            }
            .accessibilityHidden(true)

            VStack(spacing: Theme.Spacing.sm) {
                Text(error.errorDescription ?? "Something went wrong")
                    .font(Theme.Typography.title3)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .multilineTextAlignment(.center)

                if let suggestion = error.recoverySuggestion {
                    Text(suggestion)
                        .font(Theme.Typography.callout)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 320)
                }
            }

            if let onRetry {
                Button(retryTitle, action: onRetry)
                    .buttonStyle(.ct(.primary))
                    .padding(.top, Theme.Spacing.xs)
            }
        }
        .padding(Theme.Spacing.xl)
        .frame(maxWidth: .infinity)
    }
}

#Preview("Errors") {
    ScrollView {
        VStack(spacing: Theme.Spacing.huge) {
            ErrorView(error: .network, onRetry: {})
            ErrorView(error: .persistence("write failed"))
        }
        .padding(.vertical, Theme.Spacing.xxl)
    }
    .screenBackground()
}
