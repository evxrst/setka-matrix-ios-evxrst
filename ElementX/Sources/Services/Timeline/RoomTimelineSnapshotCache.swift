//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import OrderedCollections

/// In-memory snapshot of rendered timeline cells per room — shown instantly on re-entry while the SDK refreshes.
@MainActor
enum RoomTimelineSnapshotCache {
    private static var snapshots: [String: OrderedDictionary<TimelineItemIdentifier.UniqueID, RoomTimelineItemViewState>] = [:]

    static func snapshot(for roomID: String) -> OrderedDictionary<TimelineItemIdentifier.UniqueID, RoomTimelineItemViewState>? {
        snapshots[roomID]
    }

    static func store(_ items: OrderedDictionary<TimelineItemIdentifier.UniqueID, RoomTimelineItemViewState>, for roomID: String) {
        guard !items.isEmpty else { return }
        snapshots[roomID] = items
    }

    static func clear(roomID: String) {
        snapshots.removeValue(forKey: roomID)
    }
}
