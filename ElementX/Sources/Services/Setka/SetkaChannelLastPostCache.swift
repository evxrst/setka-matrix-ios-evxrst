//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import MatrixRustSDK

/// Remembers the last main-feed post per Setka channel so the chat list
/// doesn't show threaded discussion comments as the room preview.
enum SetkaChannelLastPostCache {
    struct Entry: Equatable, Sendable {
        var message: AttributedString
        var date: Date
    }

    private static let lock = NSLock()
    private static var entries: [String: Entry] = [:]

    static func entry(for roomID: String) -> Entry? {
        lock.lock()
        defer { lock.unlock() }
        return entries[roomID]
    }

    static func store(roomID: String, message: AttributedString, date: Date) {
        lock.lock()
        entries[roomID] = Entry(message: message, date: date)
        lock.unlock()
    }

    static func isThreadedComment(_ content: TimelineItemContent) -> Bool {
        switch content {
        case .msgLike(let msgLike):
            return msgLike.threadRoot != nil
        default:
            return false
        }
    }
}
