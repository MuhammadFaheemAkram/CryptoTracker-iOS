//
//  CryptoTrackerApp.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

@main
struct CryptoTrackerApp: App {

    /// A unit-test bundle is hosted *inside* the app process, so `@main` and every
    /// eagerly-built dependency run before the first test does.
    ///
    /// Once Phase 4 adds SwiftData that becomes a real problem: the app would open the
    /// on-disk store and add a second `ModelContainer` to a process whose tests build
    /// their own in-memory one. Guarding here keeps the graph unbuilt under test.
    /// (See `docs/TESTING.md`.)
    static let isHostingTests: Bool = {
        let environment = ProcessInfo.processInfo.environment
        return environment["XCTestConfigurationFilePath"] != nil
            || environment["XCTestBundlePath"] != nil
    }()

    @State private var environment: AppEnvironment? = CryptoTrackerApp.isHostingTests ? nil : .live()

    /// Phase 7B: UIKit's app delegate, for the one thing SwiftUI has no hook for: being the notification
    /// center's delegate from the very start (a tap that launches the app is delivered during launch).
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            if let environment {
                RootView()
                    .environment(environment)
                    .environment(environment.router)
                    .onAppear { connectPush(to: environment) }
            }
        }
    }

    /// Taps go to the alert center; the first saved alert asks for permission.
    private func connectPush(to environment: AppEnvironment) {
        let push = appDelegate.pushCenter
        push.handler = environment.alertCenter
        environment.onAlertSaved = { [weak push] in push?.requestPermissionIfNeeded() }
    }
}

/// Only what SwiftUI can't do itself.
final class AppDelegate: NSObject, UIApplicationDelegate {
    let pushCenter = PushCenter()

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        if !CryptoTrackerApp.isHostingTests { pushCenter.install() }
        return true
    }
}
