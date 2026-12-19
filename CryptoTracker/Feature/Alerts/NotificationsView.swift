//
//  NotificationsView.swift
//  CryptoTracker
//
//  Phase 7B: the bell on the Market, and Settings → Notifications.
//

import SwiftUI

struct NotificationsView: View {
    @Environment(Router.self) private var router
    @State private var model: NotificationsViewModel

    init(model: NotificationsViewModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        content
            .screenBackground()
            .navigationTitle("Notifications")
            .toolbar {
                if model.unreadCount > 0, model.content == .loaded {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Mark all read") { model.markAllRead() }
                    }
                }
            }
            .task { await model.load() }
            .refreshable { await model.load() }
            .alert(
                "Couldn't update the list",
                isPresented: Binding(get: { model.actionError != nil }, set: { if !$0 { model.actionError = nil } }),
                presenting: model.actionError
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { error in
                Text(error.errorDescription ?? "Try again in a moment.")
            }
    }

    @ViewBuilder
    private var content: some View {
        switch model.content {
        case .signedOut:
            EmptyStateView(
                symbolName: "bell.badge",
                title: "Sign in for notifications",
                message: "When one of your price alerts fires, it's listed here.",
                actionTitle: "Sign in",
                action: { router.present(.signIn) }
            )
        case .loading:
            LoadingView()
        case .failed(let error):
            ErrorView(error: error) { Task { await model.load() } }
        case .loaded where model.items.isEmpty:
            EmptyStateView(
                symbolName: "bell",
                title: "Nothing yet",
                message: "When one of your price alerts fires, it shows up here.",
                actionTitle: "Price alerts",
                action: { router.push(.priceAlerts) }
            )
        case .loaded:
            list
        }
    }

    private var list: some View {
        List {
            ForEach(model.items) { item in
                Button {
                    model.open(item)
                    if let coinID = item.coinID { router.push(.coinDetail(id: coinID)) }
                } label: {
                    NotificationRow(item: item)
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
                .onAppear {
                    if item.id == model.items.last?.id { Task { await model.loadMore() } }
                }
            }
            if model.isLoadingMore {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }
}

private struct NotificationRow: View {
    let item: AppNotification

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.md) {
            Circle()
                .fill(item.isRead ? Color.clear : Theme.Colors.accent)
                .frame(width: 8, height: 8)
                .padding(.top, 6)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(Theme.Typography.headline)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text(item.body)
                    .font(Theme.Typography.subheadline)
                    .foregroundStyle(Theme.Colors.textSecondary)
                // A row that updates its own "2 min ago": a time computed inside an unchanged row never would.
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    Text(Self.age(of: item.createdAt, now: context.date))
                        .font(Theme.Typography.caption2)
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, Theme.Spacing.xs)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(item.isRead ? "" : "Unread")
    }

    /// "Just now" rather than "in 0 seconds" for a stamp a hair ahead of this phone's clock.
    static func age(of date: Date, now: Date) -> String {
        if now.timeIntervalSince(date) < 60 { return "Just now" }
        return date.formatted(.relative(presentation: .named))
    }
}
