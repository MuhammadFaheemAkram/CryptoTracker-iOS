//
//  SettingsRepository.swift
//  CryptoTracker
//
//  Created by BitFuse on 17/08/2026.
//

import Combine
import Foundation

/// The user's preferences.
///
/// A stream, for the same reason the watchlist is one: changing the currency has to
/// reformat four screens at once, and changing the tick interval has to reach the ticker —
/// none of which know each other. Handing each of them a getter would mean each polling, or
/// the Settings screen telling them all individually.
@MainActor
protocol SettingsRepository: Sendable {

    /// Emits the current settings immediately on subscribe, then on every change.
    var settings: AnyPublisher<AppSettings, Never> { get }

    var current: AppSettings { get }

    func setCurrency(_ currency: Currency)
    func setTickInterval(_ interval: TickInterval)
    func setAppearance(_ appearance: AppearanceMode)

    /// Phase 7A: the account's settings, from the sync. Nil leaves a field as it is.
    func applyAccountSettings(currency: Currency?, appearance: AppearanceMode?)
}
