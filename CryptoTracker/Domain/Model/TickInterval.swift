//
//  TickInterval.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// How often the simulated market moves.
///
/// `paused` is a first-class case rather than a separate boolean, so "how fast" and
/// "whether at all" are one value. A view that renders the interval cannot forget to
/// handle the stopped state, and `seconds` returning `nil` is what tells the ticker there
/// is nothing to schedule.
enum TickInterval: String, CaseIterable, Identifiable, Sendable {
    case fast
    case standard
    case relaxed
    case paused

    var id: String { rawValue }

    /// Seconds between ticks, or `nil` when the market is paused.
    var seconds: TimeInterval? {
        switch self {
        case .fast: 1
        case .standard: 2
        case .relaxed: 5
        case .paused: nil
        }
    }

    var title: String {
        switch self {
        case .fast: "Fast"
        case .standard: "Standard"
        case .relaxed: "Relaxed"
        case .paused: "Paused"
        }
    }

    var subtitle: String {
        switch self {
        case .fast: "Every second"
        case .standard: "Every 2 seconds"
        case .relaxed: "Every 5 seconds"
        case .paused: "No live updates"
        }
    }

    var isRunning: Bool { seconds != nil }
}
