//
//  PushCenter.swift
//  CryptoTracker
//
//  Phase 7B: what happens when a push arrives, or is tapped.
//

import Foundation
import UserNotifications

/// The data a CryptoTracker push carries (the server's `push_data`, flat string keys beside `aps`).
nonisolated struct AlertPush: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// One alert fired: opens its coin.
        case alert(coinID: String?)
        /// Several fired at once ("3 price alerts"): opens the list.
        case several
    }

    let kind: Kind
    let notificationID: String?

    /// nil for a push that isn't ours (or a kind a newer server adds): the app leaves it alone.
    init?(userInfo: [AnyHashable: Any]) {
        let notificationID = userInfo["notificationId"] as? String
        switch userInfo["type"] as? String {
        case "alert":
            kind = .alert(coinID: userInfo["coinId"] as? String)
        case "alerts":
            kind = .several
        default:
            return nil
        }
        self.notificationID = notificationID
    }

    var coinID: String? {
        if case .alert(let coinID) = kind { return coinID }
        return nil
    }
}

/// The notification center's delegate, and the one place that asks for permission.
///
/// ### Completion handlers, on purpose
/// `UNUserNotificationCenterDelegate` has async variants too. With this project's default isolation they run
/// off the main actor and crashed on a tap (learned on an earlier app), so this class uses the completion-handler
/// variants, which UIKit calls on the main thread, and hops to the main actor explicitly.
final class PushCenter: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    private let center: UNUserNotificationCenter
    private let defaults: UserDefaults
    /// Filled in once the app environment exists. A tap that launched the app can arrive before that: it
    /// waits in `pendingTap` and is opened the moment the handler is set.
    @MainActor var handler: PushHandling? {
        didSet {
            guard let handler, let push = pendingTap else { return }
            pendingTap = nil
            handler.open(push)
        }
    }
    @MainActor private var pendingTap: AlertPush?

    private static let askedKey = "cryptotracker.push.askedPermission"

    init(center: UNUserNotificationCenter = .current(), defaults: UserDefaults = .standard) {
        self.center = center
        self.defaults = defaults
        super.init()
    }

    func install() {
        center.delegate = self
    }

    /// Asked once, right after the first alert is saved: the moment the person understands why. Asked at
    /// launch, before they know what for, permission is usually refused, and iOS never asks twice.
    @MainActor
    func requestPermissionIfNeeded() {
        guard !defaults.bool(forKey: Self.askedKey) else { return }
        defaults.set(true, forKey: Self.askedKey)
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    // MARK: - UNUserNotificationCenterDelegate

    /// A push arrived while the app is on screen. If the stream already showed it (the in-app banner), stay
    /// quiet; otherwise show the system banner.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // Read what we need here, as a Sendable value, before hopping to the main thread.
        let push = AlertPush(userInfo: notification.request.content.userInfo)
        // UIKit's handler isn't Sendable; it is called exactly once, on the main thread.
        nonisolated(unsafe) let completionHandler = completionHandler
        DispatchQueue.main.async {
            let show = MainActor.assumeIsolated { () -> Bool in
                guard let push, let handler = self.handler else { return true }
                return handler.shouldPresent(push)
            }
            completionHandler(show ? [.banner, .list, .sound] : [])
        }
    }

    /// The person tapped a notification (app open, in the background, or not running at all).
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let isTap = response.actionIdentifier == UNNotificationDefaultActionIdentifier
        let push = AlertPush(userInfo: response.notification.request.content.userInfo)
        nonisolated(unsafe) let completionHandler = completionHandler
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                if isTap, let push {
                    if let handler = self.handler {
                        handler.open(push)
                    } else {
                        self.pendingTap = push
                    }
                }
            }
            completionHandler()
        }
    }
}

/// What the push layer asks of the app. `AlertCenter` answers; a test can too.
@MainActor
protocol PushHandling: AnyObject {
    /// false = already on screen (the stream got there first): don't show it twice.
    func shouldPresent(_ push: AlertPush) -> Bool
    /// Tapped: open the coin (or the list) and mark it read.
    func open(_ push: AlertPush)
}

extension AlertCenter: PushHandling {
    func shouldPresent(_ push: AlertPush) -> Bool {
        repository.pushArrived()
        guard let id = push.notificationID else { return true }
        return repository.claimForDisplay(id)
    }

    func open(_ push: AlertPush) {
        dismissBanner()
        switch push.kind {
        case .alert(let coinID):
            open(notificationID: push.notificationID, coinID: coinID)
        case .several:
            // "3 price alerts": the list shows them all; each is marked read when opened from it.
            open(notificationID: nil, coinID: nil)
        }
    }
}
