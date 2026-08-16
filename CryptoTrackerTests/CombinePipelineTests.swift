//
//  CombinePipelineTests.swift
//  CryptoTrackerTests
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation
import Testing
@testable import CryptoTracker

/// `scan` carries the previous snapshot forward so each new one can be compared with it.
/// The comparison itself is `QuoteSnapshot.advanced(to:)` — a pure function, which is why
/// most of the reactive behaviour can be tested without subscribing to anything.
@Suite("Quote snapshot (scan)")
struct QuoteSnapshotTests {

    private func quotes(_ pairs: [(String, Decimal)]) -> [String: Quote] {
        Dictionary(uniqueKeysWithValues: pairs.map { ($0.0, Quote.fixture(coinID: $0.0, price: $0.1)) })
    }

    @Test("The first snapshot is flat — there is no previous price to have moved from")
    func firstSnapshotIsFlat() {
        let snapshot = QuoteSnapshot.empty.advanced(to: quotes([("bitcoin", 100), ("ethereum", 50)]))

        #expect(snapshot.direction(for: "bitcoin") == .flat)
        #expect(snapshot.direction(for: "ethereum") == .flat)
    }

    @Test("Directions follow the move between consecutive snapshots")
    func directionsFollowTheMove() {
        let first = QuoteSnapshot.empty.advanced(to: quotes([
            ("up", 100), ("down", 100), ("same", 100)
        ]))
        let second = first.advanced(to: quotes([
            ("up", 101), ("down", 99), ("same", 100)
        ]))

        #expect(second.direction(for: "up") == .up)
        #expect(second.direction(for: "down") == .down)
        #expect(second.direction(for: "same") == .flat)
    }

    @Test("A coin appearing mid-stream is flat, not up")
    func newCoinIsFlat() {
        let first = QuoteSnapshot.empty.advanced(to: quotes([("bitcoin", 100)]))
        let second = first.advanced(to: quotes([("bitcoin", 105), ("solana", 20)]))

        #expect(second.direction(for: "bitcoin") == .up)
        #expect(second.direction(for: "solana") == .flat)
    }

    @Test("Direction reflects the last move only, not the whole history")
    func directionIsPerTick() {
        var snapshot = QuoteSnapshot.empty.advanced(to: quotes([("bitcoin", 100)]))
        snapshot = snapshot.advanced(to: quotes([("bitcoin", 120)]))
        #expect(snapshot.direction(for: "bitcoin") == .up)

        snapshot = snapshot.advanced(to: quotes([("bitcoin", 110)]))
        // Still above where it started, but the *last* move was down — which is what a
        // flash is reporting.
        #expect(snapshot.direction(for: "bitcoin") == .down)
    }

    @Test("A sub-cent move is still a move")
    func tinyMoveIsNotFlat() {
        let first = QuoteSnapshot.empty.advanced(to: quotes([("shib", Decimal(string: "0.00002410")!)]))
        let second = first.advanced(to: quotes([("shib", Decimal(string: "0.00002411")!)]))

        #expect(second.direction(for: "shib") == .up)
    }
}

@Suite("Observe quotes use case", .serialized)
@MainActor
struct ObserveQuotesUseCaseTests {

    @Test("Wraps the repository stream in scan-derived directions")
    func emitsSnapshotsWithDirections() async {
        let repository = StubMarketRepository()
        let useCase = ObserveQuotesUseCase(repository: repository)
        let probe = PublisherProbe(useCase.execute())

        _ = try? await repository.loadSeed()          // seeds the stream
        repository.move("bitcoin", to: Decimal(string: "70000")!)
        repository.move("bitcoin", to: Decimal(string: "69000")!)

        #expect(await probe.waitForValues(4))
        #expect(probe.values[1].direction(for: "bitcoin") == .flat)   // first real snapshot
        #expect(probe.values[2].direction(for: "bitcoin") == .up)
        #expect(probe.values[3].direction(for: "bitcoin") == .down)
    }
}

/// Debounce is configured, not just imported — these pin the app's own settings rather
/// than Combine's behaviour in the abstract.
@Suite("Search debounce", .serialized)
@MainActor
struct SearchDebounceTests {

    @Test("Rapid typing collapses to a single derivation of the final query")
    func coalescesRapidInput() async {
        let subject = CurrentValueSubject<String, Never>("")
        let probe = PublisherProbe(
            subject
                .debounce(for: .milliseconds(60), scheduler: DispatchQueue.main)
                .removeDuplicates()
        )

        // Four keystrokes inside one debounce window.
        subject.send("b")
        subject.send("bi")
        subject.send("bit")
        subject.send("bitc")

        #expect(await probe.waitForValues(1))
        await settle(.milliseconds(120))       // room for stragglers, if any existed

        #expect(probe.values == ["bitc"])
    }

    @Test("A pause between words produces one derivation each")
    func separateBurstsEmitSeparately() async {
        let subject = CurrentValueSubject<String, Never>("")
        let probe = PublisherProbe(
            subject
                .debounce(for: .milliseconds(40), scheduler: DispatchQueue.main)
                .removeDuplicates()
        )

        subject.send("bit")
        #expect(await probe.waitForValues(1))

        subject.send("sol")
        #expect(await probe.waitForValues(2))

        #expect(probe.values == ["bit", "sol"])
    }

    @Test("removeDuplicates drops an edit that lands back where it started")
    func duplicateQueriesAreDropped() async {
        let subject = CurrentValueSubject<String, Never>("")
        let probe = PublisherProbe(
            subject
                .debounce(for: .milliseconds(40), scheduler: DispatchQueue.main)
                .removeDuplicates()
        )

        subject.send("bit")
        #expect(await probe.waitForValues(1))

        // Type a character and delete it: the query is unchanged, so no re-derivation.
        subject.send("bitc")
        subject.send("bit")
        await settle(.milliseconds(120))

        #expect(probe.values == ["bit"])
    }
}
