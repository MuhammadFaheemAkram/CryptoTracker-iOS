//
//  RouterTests.swift
//  CryptoTrackerTests
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI
import Testing
@testable import CryptoTracker

/// Navigation is state, so it is testable without a view.
///
/// `.serialized` because the suite drives a `@MainActor` type and Swift Testing runs
/// tests in parallel by default.
@Suite("Router", .serialized)
@MainActor
struct RouterTests {

    @Test("Starts on Market with every stack empty")
    func startsAtRoot() {
        let router = Router()

        #expect(router.selectedTab == .market)
        for tab in AppTab.allCases {
            #expect(router[tab].isEmpty)
        }
    }

    @Test("Push targets the selected tab by default")
    func pushUsesSelectedTab() {
        let router = Router(selectedTab: .watchlist)

        router.push(.coinDetail(id: "bitcoin"))

        #expect(router.watchlistPath == [.coinDetail(id: "bitcoin")])
        #expect(router.marketPath.isEmpty)
    }

    @Test("Each tab keeps its own stack")
    func stacksAreIndependent() {
        let router = Router()

        router.push(.coinDetail(id: "bitcoin"), in: .market)
        router.push(.coinDetail(id: "solana"), in: .portfolio)
        router.push(.designSystem, in: .settings)

        #expect(router.marketPath == [.coinDetail(id: "bitcoin")])
        #expect(router.portfolioPath == [.coinDetail(id: "solana")])
        #expect(router.settingsPath == [.designSystem])
        #expect(router.watchlistPath.isEmpty)
    }

    @Test("Navigate switches tab and pushes in one step")
    func navigateSwitchesTab() {
        let router = Router()

        router.navigate(to: .coinDetail(id: "ethereum"), in: .portfolio)

        #expect(router.selectedTab == .portfolio)
        #expect(router.portfolioPath == [.coinDetail(id: "ethereum")])
    }

    @Test("Pop returns the removed route and is safe when empty")
    func popReturnsRoute() {
        let router = Router()
        router.push(.coinDetail(id: "bitcoin"), in: .market)

        #expect(router.pop(in: .market) == .coinDetail(id: "bitcoin"))
        #expect(router.marketPath.isEmpty)
        #expect(router.pop(in: .market) == nil)
    }

    @Test("Pop to root clears only the target tab")
    func popToRootClearsOneTab() {
        let router = Router()
        router.push(.coinDetail(id: "bitcoin"), in: .market)
        router.push(.coinDetail(id: "solana"), in: .market)
        router.push(.designSystem, in: .settings)

        router.popToRoot(in: .market)

        #expect(router.marketPath.isEmpty)
        #expect(router.settingsPath == [.designSystem])
    }

    @Test("Selecting a different tab switches without touching its stack")
    func selectSwitchesTab() {
        let router = Router()
        router.push(.coinDetail(id: "bitcoin"), in: .watchlist)

        router.select(.watchlist)

        #expect(router.selectedTab == .watchlist)
        #expect(router.watchlistPath == [.coinDetail(id: "bitcoin")])
    }

    @Test("Re-selecting the current tab pops it to root")
    func reselectPopsToRoot() {
        let router = Router(selectedTab: .market)
        router.push(.coinDetail(id: "bitcoin"))
        router.push(.designSystem)

        router.select(.market)

        #expect(router.selectedTab == .market)
        #expect(router.marketPath.isEmpty)
    }

    @Test("The NavigationStack binding reads and writes the right stack")
    func bindingRoundTrips() {
        let router = Router()
        let binding = router.path(for: .portfolio)

        binding.wrappedValue = [.coinDetail(id: "cardano")]
        #expect(router.portfolioPath == [.coinDetail(id: "cardano")])

        router.popToRoot(in: .portfolio)
        #expect(binding.wrappedValue.isEmpty)
    }

    @Test("showCoin is a shorthand for pushing a coin detail route")
    func showCoinPushesDetail() {
        let router = Router()

        router.showCoin(id: "bitcoin", in: .market)

        #expect(router.marketPath == [.coinDetail(id: "bitcoin")])
    }
}
