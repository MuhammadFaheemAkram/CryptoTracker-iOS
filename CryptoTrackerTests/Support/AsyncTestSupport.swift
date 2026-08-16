//
//  AsyncTestSupport.swift
//  CryptoTrackerTests
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation
@testable import CryptoTracker

/// Waits for a condition, with a hard ceiling.
///
/// Every wait in an async test must be bounded. An unbounded `await` on a stream that
/// never fires turns a bug into a hung suite with no output — far more expensive to
/// diagnose than a failed assertion. This returns `false` on timeout so the caller fails
/// loudly instead.
///
/// The loop yields *and* sleeps for a millisecond: yielding alone lets other main-actor
/// work run, but Combine's `debounce` and `Timer` deliver through the main dispatch queue
/// on a real clock, which needs wall time to pass.
@MainActor
@discardableResult
func waitUntil(
    timeout: Duration = .seconds(2),
    _ condition: @MainActor () -> Bool
) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if condition() { return true }
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(1))
    }
    return condition()
}

/// Lets any pending main-queue work — a debounce delivery, a `receive(on:)` hop — run
/// before the next assertion.
@MainActor
func settle(_ duration: Duration = .milliseconds(50)) async {
    try? await Task.sleep(for: duration)
}

/// Records everything a publisher emits.
///
/// A reference type rather than an inline `sink`, so a test can subscribe once, drive the
/// stream, and then assert on the whole sequence — including how *many* values arrived,
/// which is the only way to prove that `debounce` coalesced anything.
@MainActor
final class PublisherProbe<Output> {
    private(set) var values: [Output] = []
    private var cancellable: AnyCancellable?

    init<P: Publisher>(_ publisher: P) where P.Output == Output, P.Failure == Never {
        cancellable = publisher.sink { [weak self] value in
            self?.values.append(value)
        }
    }

    var count: Int { values.count }
    var last: Output? { values.last }

    /// Waits until at least `count` values have arrived. Returns `false` on timeout.
    @discardableResult
    func waitForValues(_ count: Int, timeout: Duration = .seconds(2)) async -> Bool {
        await waitUntil(timeout: timeout) { [weak self] in
            (self?.values.count ?? 0) >= count
        }
    }

    func cancel() {
        cancellable?.cancel()
        cancellable = nil
    }
}
