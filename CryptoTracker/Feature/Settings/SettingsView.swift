//
//  SettingsView.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// Preferences, and the in-app design-system gallery.
///
/// Each picker writes one value to the settings store. Nothing on this screen tells another
/// screen to update — the market reformats because currency is an input to its pipeline, the
/// ticker changes speed because the composition root subscribes to the interval, and the
/// whole app switches appearance because `RootView` reads it. That indirection is the point:
/// Settings knows nothing about the screens it affects.
struct SettingsView: View {
    @Environment(Router.self) private var router
    @State private var model: SettingsViewModel

    init(model: SettingsViewModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        List {
            marketSection
            appearanceSection
            designSection
            aboutSection
        }
        .listRowBackground(Theme.Colors.surface)
        .navigationTitle(AppTab.settings.title)
        .scrollContentBackground(.hidden)
        .screenBackground()
    }

    // MARK: - Market

    private var marketSection: some View {
        Section {
            Picker(selection: $model.currency) {
                ForEach(Currency.allCases) { currency in
                    Text("\(currency.flag)  \(currency.code) · \(currency.displayName)")
                        .tag(currency)
                }
            } label: {
                SettingsLabel(
                    symbolName: "dollarsign.circle.fill",
                    tint: Theme.Colors.accent,
                    title: "Currency"
                )
            }
            .pickerStyle(.navigationLink)

            Picker(selection: $model.tickInterval) {
                ForEach(TickInterval.allCases) { interval in
                    Text("\(interval.title) · \(interval.subtitle)").tag(interval)
                }
            } label: {
                SettingsLabel(
                    symbolName: model.tickInterval.isRunning ? "bolt.fill" : "pause.fill",
                    tint: model.tickInterval.isRunning ? Theme.Colors.positive : Theme.Colors.textSecondary,
                    title: "Live updates"
                )
            }
            .pickerStyle(.navigationLink)
        } header: {
            Text("Market")
        } footer: {
            Text(model.tickInterval.isRunning
                 ? "Prices move \(model.tickInterval.subtitle.lowercased()). Every price in the app reformats immediately when you change currency."
                 : "Prices are frozen at their last values. Every price in the app reformats immediately when you change currency.")
        }
    }

    // MARK: - Appearance

    private var appearanceSection: some View {
        Section {
            Picker(selection: $model.appearance) {
                ForEach(AppearanceMode.allCases) { mode in
                    Label(mode.title, systemImage: mode.symbolName).tag(mode)
                }
            } label: {
                SettingsLabel(
                    symbolName: model.appearance.symbolName,
                    tint: Theme.Colors.gradientStart,
                    title: "Appearance"
                )
            }
            .pickerStyle(.navigationLink)
        } header: {
            Text("Appearance")
        } footer: {
            Text("Every colour comes from the asset catalog, so light and dark are defined "
                 + "together rather than patched afterwards.")
        }
    }

    // MARK: - Design

    private var designSection: some View {
        Section("Design") {
            Button {
                router.push(.designSystem, in: .settings)
            } label: {
                HStack {
                    SettingsLabel(
                        symbolName: "paintpalette.fill",
                        tint: Theme.Colors.negative,
                        title: "Design system"
                    )
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - About

    private var aboutSection: some View {
        Section {
            LabeledContent {
                Text(model.versionText)
                    .font(Theme.Typography.footnote)
                    .foregroundStyle(Theme.Colors.textSecondary)
            } label: {
                SettingsLabel(
                    symbolName: "info.circle.fill",
                    tint: Theme.Colors.textSecondary,
                    title: "Version"
                )
            }

            LabeledContent {
                Text("SwiftUI · Combine")
                    .font(Theme.Typography.footnote)
                    .foregroundStyle(Theme.Colors.textSecondary)
            } label: {
                SettingsLabel(
                    symbolName: "bolt.horizontal.fill",
                    tint: Theme.Colors.gradientEnd,
                    title: "Built with"
                )
            }
        } header: {
            Text("About")
        } footer: {
            Text("Prices are simulated locally by a Combine ticker seeded from bundled "
                 + "market data. No network, no account, no real money.")
        }
    }
}

/// An iOS-Settings-style label: tinted glyph tile plus a title.
private struct SettingsLabel: View {
    let symbolName: String
    let tint: Color
    let title: String

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                .fill(tint.opacity(0.16))
                .frame(width: 30, height: 30)
                .overlay {
                    Image(systemName: symbolName)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(tint)
                        .contentTransition(.symbolEffect(.replace))
                }

            Text(title)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.Colors.textPrimary)
        }
        .padding(.vertical, 2)
    }
}

#Preview {
    let environment = AppEnvironment.preview()
    return NavigationStack {
        SettingsView(model: environment.makeSettingsViewModel())
    }
    .environment(environment)
    .environment(environment.router)
}
