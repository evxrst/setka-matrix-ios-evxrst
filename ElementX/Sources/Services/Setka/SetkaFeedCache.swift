//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

/// Last fetched first page per feed mode, so the feed opens instantly with posts whose media is already on disk.
@MainActor
final class SetkaFeedCache {
    private let directoryURL: URL
    private var memoryCache: [SetkaFeedMode: [SetkaFeedPost]] = [:]

    init(userID: String) {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        // Matrix IDs contain `:` and `@`, which are awkward in file names.
        let folder = Data(userID.utf8).base64EncodedString()
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "+", with: "-")
        directoryURL = caches.appending(path: "SetkaFeed", directoryHint: .isDirectory)
            .appending(path: folder, directoryHint: .isDirectory)
    }

    func posts(for mode: SetkaFeedMode) -> [SetkaFeedPost] {
        if let cached = memoryCache[mode] {
            return cached
        }
        guard let data = try? Data(contentsOf: fileURL(for: mode)),
              let posts = try? JSONDecoder().decode([SetkaFeedPost].self, from: data) else {
            return []
        }
        memoryCache[mode] = posts
        return posts
    }

    func store(_ posts: [SetkaFeedPost], for mode: SetkaFeedMode) {
        let page = Array(posts.prefix(Self.storedPostsLimit))
        memoryCache[mode] = page
        let fileURL = fileURL(for: mode)
        let directoryURL = directoryURL
        Task.detached(priority: .utility) {
            do {
                try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
                try JSONEncoder().encode(page).write(to: fileURL, options: .atomic)
            } catch {
                MXLog.error("Setka feed cache write failed: \(error)")
            }
        }
    }

    nonisolated static func removeAll() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        try? FileManager.default.removeItem(at: caches.appending(path: "SetkaFeed", directoryHint: .isDirectory))
    }

    private static let storedPostsLimit = 20

    private func fileURL(for mode: SetkaFeedMode) -> URL {
        directoryURL.appending(path: "\(mode.rawValue).json")
    }
}
