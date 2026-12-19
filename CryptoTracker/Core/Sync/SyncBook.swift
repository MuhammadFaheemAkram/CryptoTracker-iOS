//
//  SyncBook.swift
//  CryptoTracker
//
//  Phase 7A: the sync's own bookkeeping.
//

import Foundation

/// A settings field the account keeps (the tick interval stays on the device: it describes the device).
nonisolated enum AccountSettingField: String, CaseIterable, Sendable {
    case currency
    case appearance
}

/// What the sync remembers between runs, in UserDefaults (none of it is secret):
///
/// - `mergePending`: someone signed in on a phone that held nobody's data, so its stars, transactions and
///   settings go to their account once (the "import").
/// - `dirtySettings`: the fields changed on this phone and not yet sent. Per field, so a currency picked here
///   never overwrites an appearance picked on another phone.
/// - `lastSyncedAt` and `problem`: what Settings shows ("Synced 2 min ago", "Your session ended…").
@MainActor
final class SyncBook {
    private let defaults: UserDefaults
    private enum Key {
        static let mergePending = "sync.mergePending"
        static let dirtySettings = "sync.dirtySettings"
        static let lastSyncedAt = "sync.lastSyncedAt"
        static let problem = "sync.problem"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var mergePending: Bool {
        get { defaults.bool(forKey: Key.mergePending) }
        set { defaults.set(newValue, forKey: Key.mergePending) }
    }

    var dirtySettings: Set<AccountSettingField> {
        get { Set((defaults.stringArray(forKey: Key.dirtySettings) ?? []).compactMap(AccountSettingField.init)) }
        set { defaults.set(newValue.map(\.rawValue).sorted(), forKey: Key.dirtySettings) }
    }

    var lastSyncedAt: Date? {
        get { defaults.object(forKey: Key.lastSyncedAt) as? Date }
        set { defaults.set(newValue, forKey: Key.lastSyncedAt) }
    }

    var problem: String? {
        get { defaults.string(forKey: Key.problem) }
        set { defaults.set(newValue, forKey: Key.problem) }
    }

    func clear() {
        for key in [Key.mergePending, Key.dirtySettings, Key.lastSyncedAt, Key.problem] {
            defaults.removeObject(forKey: key)
        }
    }
}

/// What Settings shows about the sync.
nonisolated struct SyncStatus: Equatable, Sendable {
    var pendingChanges = 0
    var lastSyncedAt: Date?
    var isSyncing = false
    /// The last sync's problem, written for people; nil when it went through.
    var problem: String?
}
