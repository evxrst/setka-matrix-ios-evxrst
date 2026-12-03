//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

/// Shared short-lived presence cache so the home list and open DMs stay in sync.
@MainActor
final class SetkaPresenceService {
    static let shared = SetkaPresenceService()

    /// Fresh enough to show without an immediate re-fetch.
    /// Keep above the home presence poll interval so idle ticks mostly hit cache.
    private let softTTL: TimeInterval = 90

    private struct CacheEntry {
        var isOnline: Bool
        var fetchedAt: Date
    }

    private var cache: [String: CacheEntry] = [:]

    private init() { }

    /// Cached online flag if still within soft TTL.
    func cachedIsOnline(for userID: String) -> Bool? {
        guard let entry = cache[userID],
              Date().timeIntervalSince(entry.fetchedAt) < softTTL else {
            return nil
        }
        return entry.isOnline
    }

    /// Last known value even if stale (useful while a refresh is in flight).
    func lastKnownIsOnline(for userID: String) -> Bool? {
        cache[userID]?.isOnline
    }

    func needsRefresh(for userID: String, force: Bool) -> Bool {
        if force { return true }
        guard let entry = cache[userID] else { return true }
        return Date().timeIntervalSince(entry.fetchedAt) >= softTTL
    }

    /// Seed / update cache from a screen that already fetched presence (e.g. open DM).
    func update(userID: String, isOnline: Bool) {
        cache[userID] = CacheEntry(isOnline: isOnline, fetchedAt: Date())
    }

    func invalidateAll() {
        cache.removeAll()
    }

    /// Fetches presence for many users in parallel. Failed requests keep the previous value.
    func refresh(userIDs: [String],
                 api: SetkaAPIServiceProtocol,
                 force: Bool = false) async -> [String: Bool] {
        let uniqueIDs = Array(Set(userIDs))
        guard !uniqueIDs.isEmpty else { return [:] }

        var results: [String: Bool] = [:]
        for userID in uniqueIDs {
            if !force, let cached = cachedIsOnline(for: userID) {
                results[userID] = cached
            }
        }

        let toFetch = uniqueIDs.filter { needsRefresh(for: $0, force: force) }
        guard !toFetch.isEmpty else { return results }

        await withTaskGroup(of: (String, Bool?).self) { group in
            for userID in toFetch {
                group.addTask {
                    switch await api.getPresenceStatus(for: userID) {
                    case .success(let raw):
                        return (userID, SetkaPresence.isOnline(fromRaw: raw))
                    case .failure:
                        return (userID, nil)
                    }
                }
            }

            for await (userID, isOnline) in group {
                if let isOnline {
                    cache[userID] = CacheEntry(isOnline: isOnline, fetchedAt: Date())
                    results[userID] = isOnline
                } else if let previous = cache[userID]?.isOnline {
                    // Keep stale-but-known value on network errors; refresh clock lightly.
                    results[userID] = previous
                }
            }
        }

        return results
    }
}
