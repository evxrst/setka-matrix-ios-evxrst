//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import MatrixRustSDK

final class SetkaMessageSendPriorityController {
    enum HeavySendKind: String {
        case image
        case video
        case file
        case audio
        case voice
        case gallery
    }

    static let shared = SetkaMessageSendPriorityController()

    private struct HeavySendEntry {
        let token: UUID
        let cancel: () -> Void
        let kind: HeavySendKind
        let startedAt: Date
    }

    private let lock = NSLock()
    private var heavySends: [UUID: HeavySendEntry] = [:]
    private var lastPriorityCancellationAt: Date?

    private init() { }

    @discardableResult
    func registerHeavySend(handle: SendAttachmentJoinHandleProtocol, kind: HeavySendKind) -> UUID {
        registerHeavySend(cancel: { handle.cancel() }, kind: kind)
    }

    @discardableResult
    func registerHeavySend(cancel: @escaping () -> Void, kind: HeavySendKind) -> UUID {
        let token = UUID()
        let entry = HeavySendEntry(token: token, cancel: cancel, kind: kind, startedAt: Date())
        lock.lock()
        heavySends[token] = entry
        lock.unlock()
        return token
    }

    func completeHeavySend(token: UUID) {
        lock.lock()
        heavySends[token] = nil
        lock.unlock()
    }

    @discardableResult
    func cancelStuckHeavySends(minAge: TimeInterval) -> Int {
        let now = Date()

        lock.lock()
        let staleEntries = heavySends.values.filter { now.timeIntervalSince($0.startedAt) >= minAge }
        for entry in staleEntries {
            heavySends[entry.token] = nil
        }
        if !staleEntries.isEmpty {
            lastPriorityCancellationAt = now
        }
        lock.unlock()

        for entry in staleEntries {
            MXLog.warning("Cancelling stale heavy send \(entry.kind.rawValue) to prioritize lightweight messages")
            entry.cancel()
        }

        return staleEntries.count
    }

    func cancellationDidOccur(since date: Date) -> Bool {
        lock.lock()
        let wasCancelled = (lastPriorityCancellationAt.map { $0 >= date }) ?? false
        lock.unlock()
        return wasCancelled
    }
}
