//
//  BellButton.swift
//  CryptoTracker
//
//  Phase 7B: the Market's bell.
//

import SwiftUI

/// Notifications, with the unread count on it. A guest sees the plain bell; tapping it offers sign-in, which is
/// the honest answer to "where are my alerts?" when there is no account to hold them.
struct BellButton: View {
    let center: AlertCenter

    var body: some View {
        Button {
            center.openBell()
        } label: {
            Image(systemName: center.unreadCount > 0 ? "bell.badge" : "bell")
                .overlay(alignment: .topTrailing) {
                    if center.unreadCount > 0 {
                        Text(center.unreadCount > 99 ? "99+" : "\(center.unreadCount)")
                            .font(.system(size: 10, weight: .bold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .frame(minWidth: 16, minHeight: 16)
                            .background(Theme.Colors.negative, in: Capsule())
                            .offset(x: 10, y: -8)
                    }
                }
        }
        .accessibilityLabel(center.unreadCount > 0 ? "Notifications, \(center.unreadCount) unread" : "Notifications")
    }
}
