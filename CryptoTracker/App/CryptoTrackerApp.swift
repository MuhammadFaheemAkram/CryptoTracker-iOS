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

    var body: some Scene {
        WindowGroup {
            if let environment {
                RootView()
                    .environment(environment)
                    .environment(environment.router)
            }
        }
    }
}
