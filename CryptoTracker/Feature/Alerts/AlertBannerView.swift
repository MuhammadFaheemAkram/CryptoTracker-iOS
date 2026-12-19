//
//  AlertBannerView.swift
//  CryptoTracker
//
//  Phase 7B: an alert that fired while the app is open.
//

import SwiftUI

/// The banner on top of every screen. The stream brings the alert at once; the push that follows a moment
/// later is not shown again (`AlertsRepository.claimForDisplay`), so the person sees it exactly once.
struct AlertBannerView: View {
    let center: AlertCenter

    var body: some View {
        ZStack(alignment: .top) {
            if let notification = center.banner {
                banner(notification)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .id(notification.id) // a newer alert animates in, not just swaps text
            }
        }
        .animation(.spring(duration: 0.35), value: center.banner?.id)
    }

    private func banner(_ notification: AppNotification) -> some View {
        HStack(spacing: Theme.Spacing.md) {
            Image(systemName: "bell.badge.fill")
                .font(.title3)
                .foregroundStyle(Theme.Colors.accent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(notification.title)
                    .font(Theme.Typography.headline)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text(notification.body)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            if notification.coinID != nil {
                Button("View") { center.openBanner() }
                    .buttonStyle(CTButtonStyle(kind: .primary, size: .compact))
            }
        }
        .padding(Theme.Spacing.md)
        .background(Theme.Colors.surfaceElevated, in: RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))
        .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.top, Theme.Spacing.xs)
        // Swipe it away upwards, like a system banner.
        .gesture(DragGesture(minimumDistance: 10).onEnded { value in
            if value.translation.height < -20 { center.dismissBanner() }
        })
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Price alert. Swipe up to dismiss.")
    }
}
