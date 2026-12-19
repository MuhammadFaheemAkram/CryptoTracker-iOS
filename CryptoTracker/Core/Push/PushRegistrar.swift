//
//  PushRegistrar.swift
//  CryptoTracker
//
//  Phase 7B: tells the server where this person is signed in, and where to push.
//

import Combine
import Foundation
import UIKit

/// Where a push token comes from. Today nothing: a real APNs/FCM token needs a paid Apple developer account,
/// which this project doesn't have. The device is still registered (with `pushToken: null`), so the server
/// knows the installation, its locale and its time zone, and the in-app path (the stream) delivers every alert
/// while the app is open. Adding Firebase later means one new conformance; nothing else changes.
protocol PushTokenSource: Sendable {
    func token() async -> String?
}

/// No push service on this build.
nonisolated struct NoPushTokenSource: PushTokenSource {
    func token() async -> String? { nil }
}

/// What the phone tells the server about itself, and when.
///
/// ### At most once a day
/// `PUT /me/devices/{id}` is cheap but not free, and it runs on every sign-in and every return to the app. So
/// the registrar remembers a FINGERPRINT of what it last sent (who, token, versions, locale, time zone) and
/// sends again only when something in it changed, or a day passed (the server forgets a device it hasn't
/// heard from in a long while; a daily touch keeps it known).
@MainActor
final class PushRegistrar {
    private let service: AlertsService
    private let session: AuthSession
    private let tokenSource: PushTokenSource
    private let installationID: String
    private let defaults: UserDefaults
    private let now: () -> Date
    private let deviceInfo: @MainActor () -> DeviceInfo
    private var cancellables = Set<AnyCancellable>()
    private var inFlight = false

    private static let fingerprintKey = "cryptotracker.push.fingerprint"
    private static let sentAtKey = "cryptotracker.push.sentAt"
    static let refreshAfter: TimeInterval = 24 * 60 * 60

    /// The parts of the request that come from the phone (separate, so a test can pin them).
    nonisolated struct DeviceInfo: Equatable, Sendable {
        var appVersion: String
        var osVersion: String
        var locale: String?
        var timeZone: String
    }

    init(
        service: AlertsService,
        session: AuthSession,
        tokenSource: PushTokenSource = NoPushTokenSource(),
        installationID: String = InstallationID.current(),
        defaults: UserDefaults = .standard,
        now: @escaping () -> Date = Date.init,
        deviceInfo: @escaping @MainActor () -> DeviceInfo = PushRegistrar.currentDevice
    ) {
        self.service = service
        self.session = session
        self.tokenSource = tokenSource
        self.installationID = installationID
        self.defaults = defaults
        self.now = now
        self.deviceInfo = deviceInfo

        // Every sign-in (a new person may be on this phone: the fingerprint includes who).
        session.state
            .map { $0.isSignedIn ? $0.account?.id : nil }
            .removeDuplicates()
            .compactMap { $0 }
            .sink { [weak self] _ in Task { await self?.registerIfNeeded() } }
            .store(in: &cancellables)
    }

    /// Called on sign-in and whenever the app comes to the front. Quiet: a failure just tries next time.
    @discardableResult
    func registerIfNeeded() async -> Bool {
        guard session.current.isSignedIn, let userID = session.current.account?.id, !inFlight else { return false }
        inFlight = true
        defer { inFlight = false }

        let info = deviceInfo()
        let token = await tokenSource.token()
        let body = DeviceRegisterDTO(
            platform: "IOS",
            pushToken: token,
            appVersion: info.appVersion,
            osVersion: info.osVersion,
            locale: info.locale,
            timeZone: info.timeZone
        )
        let fingerprint = [userID, token ?? "-", info.appVersion, info.osVersion, info.locale ?? "-", info.timeZone]
            .joined(separator: "|")
        if defaults.string(forKey: Self.fingerprintKey) == fingerprint,
           let sentAt = defaults.object(forKey: Self.sentAtKey) as? Date,
           now().timeIntervalSince(sentAt) < Self.refreshAfter {
            return false // the server already has exactly this, and recently
        }
        do {
            try await service.registerDevice(installationID: installationID, body)
            defaults.set(fingerprint, forKey: Self.fingerprintKey)
            defaults.set(now(), forKey: Self.sentAtKey)
            return true
        } catch {
            return false
        }
    }

    /// The server accepts a language with an optional region ("en", "en-GB") and nothing more: no script,
    /// no calendar ("en_GB@calendar=..."), so it's built from the parts rather than the identifier.
    static func localeTag(_ locale: Locale) -> String? {
        guard let language = locale.language.languageCode?.identifier else { return nil }
        guard let region = locale.region?.identifier, region.count == 2 else { return language }
        return "\(language)-\(region)"
    }

    static func currentDevice() -> DeviceInfo {
        DeviceInfo(
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0",
            osVersion: UIDevice.current.systemVersion,
            locale: localeTag(.autoupdatingCurrent),
            timeZone: TimeZone.autoupdatingCurrent.identifier
        )
    }
}
