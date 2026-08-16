//
//  AppearanceMode+Theme.swift
//  CryptoTracker
//
//  Created by BitFuse on 17/08/2026.
//

import SwiftUI

/// Presentation mapping for the appearance setting.
///
/// Beside `PriceDirection+Theme` for the same reason: the domain enum stays free of
/// SwiftUI, and the one place that knows what "system" means to `preferredColorScheme` is
/// in the design system.
extension AppearanceMode {

    /// `nil` means "follow the system", which is exactly what `preferredColorScheme`
    /// expects — the absence of an override rather than a third choice.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}
