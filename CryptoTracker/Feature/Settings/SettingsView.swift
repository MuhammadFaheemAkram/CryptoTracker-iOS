//
//  SettingsView.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// Phase 1 shell for the Settings tab.
///
/// Phase 6 fills in the real preferences — fiat currency, live-update interval and
/// appearance — each backed by a `SettingsStore` rather than raw `UserDefaults`. What
/// ships here already is the design-system gallery, which doubles as the visual
/// regression check for the whole component set.
struct SettingsView: View {
    @Environment(Router.self) private var router

    var body: some View {
        List {
            Section {
                Button {
                    router.push(.designSystem, in: .settings)
                } label: {
                    SettingsRow(
                        symbolName: "paintpalette.fill",
                        tint: Theme.Colors.accent,
                        title: "Design system",
                        showsDisclosure: true
                    )
                }
                .buttonStyle(.plain)
            } header: {
                Text("Design")
            } footer: {
                Text("Currency, live-update interval and appearance land in Phase 6.")
            }

            Section("About") {
                SettingsRow(
                    symbolName: "info.circle.fill",
                    tint: Theme.Colors.textSecondary,
                    title: "Version",
                    subtitle: Self.versionText
                )
                SettingsRow(
                    symbolName: "bolt.horizontal.fill",
                    tint: Theme.Colors.gradientEnd,
                    title: "Built with",
                    subtitle: "SwiftUI · Combine"
                )
            }
        }
        .listRowBackgroundStyle()
        .navigationTitle(AppTab.settings.title)
        .scrollContentBackground(.hidden)
        .screenBackground()
    }

    private static var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}

/// An iOS-Settings-style row: tinted glyph tile, title, trailing detail.
private struct SettingsRow: View {
    let symbolName: String
    let tint: Color
    let title: String
    var subtitle: String?
    /// Buttons do not get the chevron a `NavigationLink` draws for free, and a row that
    /// pushes a screen without one reads as inert.
    var showsDisclosure: Bool = false

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                .fill(tint.opacity(0.16))
                .frame(width: 30, height: 30)
                .overlay {
                    Image(systemName: symbolName)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(tint)
                }

            Text(title)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.Colors.textPrimary)

            Spacer(minLength: Theme.Spacing.sm)

            if let subtitle {
                Text(subtitle)
                    .font(Theme.Typography.footnote)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .multilineTextAlignment(.trailing)
            }

            if showsDisclosure {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.Colors.textTertiary)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

private extension View {
    /// Keeps list rows on the app's card surface instead of the system grouped grey.
    func listRowBackgroundStyle() -> some View {
        listRowBackground(Theme.Colors.surface)
    }
}

#Preview {
    NavigationStack {
        SettingsView()
    }
    .environment(AppEnvironment.preview().router)
}
