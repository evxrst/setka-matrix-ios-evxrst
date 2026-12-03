//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

/// Keeps decrypted media file handles warm so playlist switches don't re-hit the network.
/// Voice/ogg conversions live in `VoiceMessageCache`; this cache covers other audio/video-note files.
@MainActor
final class AudioMediaPreloadCache {
    private struct Entry {
        let handle: MediaFileHandleProxy
        let url: URL
    }

    private var entries: [String: Entry] = [:]
    private var order: [String] = []
    private var inFlight: [String: Task<Void, Never>] = [:]
    private let capacity: Int

    init(capacity: Int = 12) {
        self.capacity = max(1, capacity)
    }

    func hasEntry(for key: String) -> Bool {
        entries[key] != nil
    }

    /// Returns a cached handle without removing it (keeps the temp file alive for later tracks).
    func peekHandle(for key: String) -> MediaFileHandleProxy? {
        guard let entry = entries[key] else { return nil }
        touch(key)
        return entry.handle
    }

    /// Transfers ownership to the caller (typically `AudioPlayerState`).
    func takeHandle(for key: String) -> MediaFileHandleProxy? {
        guard let entry = entries.removeValue(forKey: key) else { return nil }
        order.removeAll { $0 == key }
        return entry.handle
    }

    func store(handle: MediaFileHandleProxy, url: URL, for key: String) {
        if entries[key] != nil {
            order.removeAll { $0 == key }
        }
        entries[key] = Entry(handle: handle, url: url)
        order.append(key)
        evictIfNeeded()
    }

    /// Ensures the key is loaded (or already cached). Concurrent callers share one in-flight task.
    func ensureLoaded(key: String, load: @escaping @MainActor () async -> (handle: MediaFileHandleProxy, url: URL)?) async {
        if entries[key] != nil { return }
        if let existing = inFlight[key] {
            await existing.value
            return
        }

        let task = Task { @MainActor in
            guard let result = await load() else { return }
            guard !Task.isCancelled else { return }
            store(handle: result.handle, url: result.url, for: key)
        }
        inFlight[key] = task
        await task.value
        inFlight[key] = nil
    }

    func clear() {
        for task in inFlight.values {
            task.cancel()
        }
        inFlight.removeAll()
        entries.removeAll()
        order.removeAll()
    }

    // MARK: - Private

    private func touch(_ key: String) {
        order.removeAll { $0 == key }
        order.append(key)
    }

    private func evictIfNeeded() {
        while order.count > capacity {
            let oldest = order.removeFirst()
            entries.removeValue(forKey: oldest)
        }
    }
}
