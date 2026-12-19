//
//  UserDefaultsSettingsStore.swift
//  CryptoTracker
//
//  Created by BitFuse on 17/08/2026.
//

import Combine
import Foundation

/// Preferences, persisted in `UserDefaults` and published as a stream.
///
/// ### Why a store rather than `@AppStorage`
///
/// `@AppStorage` is a property wrapper for **views**: it reads `UserDefaults` and
/// invalidates the view that declares it. That is useful and not sufficient here — the
/// currency has to reach four view models and the tick interval has to reach the price
/// ticker, none of which are views. A store keeps the same defaults keys `@AppStorage`
/// would use, and exposes them as a publisher anything can subscribe to.
///
/// It also means no view reads `UserDefaults` directly, so the key names exist in exactly
/// one file and a typo cannot silently create a second setting.
@MainActor
final class UserDefaultsSettingsStore: SettingsRepository {

    /// The defaults keys. Namespaced so they cannot collide with anything the system or a
    /// future extension writes.
    enum Key {
        static let currency = "settings.currency"
        static let tickInterval = "settings.tickInterval"
        static let appearance = "settings.appearance"
    }

    private let defaults: UserDefaults
    private let subject: CurrentValueSubject<AppSettings, Never>

    /// - Parameter defaults: injected so tests use their own suite rather than the
    ///   simulator's shared one — otherwise a test would leak settings into the app and
    ///   into every other test.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.subject = CurrentValueSubject(Self.load(from: defaults))
    }

    // MARK: - Reading

    var settings: AnyPublisher<AppSettings, Never> { subject.eraseToAnyPublisher() }

    var current: AppSettings { subject.value }

    // MARK: - Writing

    func setCurrency(_ currency: Currency) {
        update { $0.currency = currency }
    }

    func setTickInterval(_ interval: TickInterval) {
        update { $0.tickInterval = interval }
    }

    func setAppearance(_ appearance: AppearanceMode) {
        update { $0.appearance = appearance }
    }

    func applyAccountSettings(currency: Currency?, appearance: AppearanceMode?) {
        update {
            if let currency { $0.currency = currency }
            if let appearance { $0.appearance = appearance }
        }
    }

    /// Writes to disk and republishes, but only when something actually changed.
    ///
    /// Re-selecting the option you are already on would otherwise restart the ticker and
    /// re-derive four screens for nothing.
    private func update(_ mutate: (inout AppSettings) -> Void) {
        var next = subject.value
        mutate(&next)
        guard next != subject.value else { return }

        defaults.set(next.currency.rawValue, forKey: Key.currency)
        defaults.set(next.tickInterval.rawValue, forKey: Key.tickInterval)
        defaults.set(next.appearance.rawValue, forKey: Key.appearance)

        subject.send(next)
    }

    // MARK: - Loading

    /// Reads stored values, falling back to defaults.
    ///
    /// An unrecognised raw value — a setting written by a newer build, then downgraded —
    /// falls back rather than crashing. `UserDefaults` is user-writable storage; treating
    /// it as trusted input is how apps fail to launch after a beta.
    private static func load(from defaults: UserDefaults) -> AppSettings {
        AppSettings(
            currency: defaults.string(forKey: Key.currency)
                .flatMap(Currency.init(rawValue:)) ?? AppSettings.default.currency,
            tickInterval: defaults.string(forKey: Key.tickInterval)
                .flatMap(TickInterval.init(rawValue:)) ?? AppSettings.default.tickInterval,
            appearance: defaults.string(forKey: Key.appearance)
                .flatMap(AppearanceMode.init(rawValue:)) ?? AppSettings.default.appearance
        )
    }
}
