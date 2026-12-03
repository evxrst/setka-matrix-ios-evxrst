//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

/// Hides membership/state notices from the main Setka channel feed (Android `SetkaChannelTimelineFilter`).
enum SetkaChannelTimelineFilter {
    static func filterMainTimeline(_ items: [RoomTimelineItemProtocol],
                                   isSetkaChannel: Bool,
                                   timelineKind: TimelineKind,
                                   memberPowerLevels: [String: Int]) -> [RoomTimelineItemProtocol] {
        // Deleted messages vanish in every chat — never leave a "Message deleted" tombstone.
        let items = hidingRedacted(items)
        guard isSetkaChannel, !timelineKind.isThread else { return items }

        return items.compactMap { item in
            if item is StateRoomTimelineItem {
                return nil
            }
            if let eventItem = item as? EventBasedTimelineItemProtocol {
                if eventItem.properties.isThreaded {
                    return nil
                }
                let senderPL = memberPowerLevels[eventItem.sender.id] ?? 0
                if senderPL < SetkaChannelConfig.moderatorPowerLevel {
                    return nil
                }
            }
            if let group = item as? CollapsibleTimelineItem {
                let filtered = group.items.filter { inner in
                    if inner is StateRoomTimelineItem { return false }
                    guard let eventItem = inner as? EventBasedTimelineItemProtocol else { return true }
                    if eventItem.properties.isThreaded { return false }
                    let senderPL = memberPowerLevels[eventItem.sender.id] ?? 0
                    return senderPL >= SetkaChannelConfig.moderatorPowerLevel
                }
                if filtered.isEmpty {
                    return nil
                }
                if filtered.count == group.items.count {
                    return group
                }
                return CollapsibleTimelineItem(items: filtered)
            }
            return item
        }
    }
    
    /// Drops redacted events so the bubble is removed instead of showing a deletion placeholder.
    static func hidingRedacted(_ items: [RoomTimelineItemProtocol]) -> [RoomTimelineItemProtocol] {
        items.compactMap { item in
            if item is RedactedRoomTimelineItem {
                return nil
            }
            if let group = item as? CollapsibleTimelineItem {
                let filtered = group.items.filter { !($0 is RedactedRoomTimelineItem) }
                if filtered.isEmpty {
                    return nil
                }
                if filtered.count == group.items.count {
                    return group
                }
                return CollapsibleTimelineItem(items: filtered)
            }
            return item
        }
    }
}
