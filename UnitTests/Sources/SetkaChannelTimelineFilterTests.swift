//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import Foundation
import Testing

struct SetkaChannelTimelineFilterTests {
    @Test
    func hidingRedactedRemovesDeletedMessagesInDirectChats() {
        let text = TextRoomTimelineItem(text: "Hello", sender: "alice")
        let redacted = RedactedRoomTimelineItem(sender: "alice")
        
        let filtered = SetkaChannelTimelineFilter.filterMainTimeline([text, redacted],
                                                                     isSetkaChannel: false,
                                                                     timelineKind: .live,
                                                                     memberPowerLevels: [:])
        
        #expect(filtered.count == 1)
        #expect(filtered.first is TextRoomTimelineItem)
        #expect(filtered.contains { $0 is RedactedRoomTimelineItem } == false)
    }
    
    @Test
    func hidingRedactedStripsDeletedItemsFromCollapsibleGroups() throws {
        let text = TextRoomTimelineItem(text: "Kept", sender: "alice")
        let redacted = RedactedRoomTimelineItem(sender: "alice")
        let group = CollapsibleTimelineItem(items: [redacted, text])
        
        let filtered = SetkaChannelTimelineFilter.hidingRedacted([group])
        
        #expect(filtered.count == 1)
        let remaining = try #require(filtered.first as? CollapsibleTimelineItem)
        #expect(remaining.items.count == 1)
        #expect(remaining.items.first is TextRoomTimelineItem)
    }
    
    @Test
    func hidingRedactedDropsEmptyCollapsibleGroups() {
        let redacted = RedactedRoomTimelineItem(sender: "alice")
        let group = CollapsibleTimelineItem(items: [redacted])
        
        let filtered = SetkaChannelTimelineFilter.hidingRedacted([group])
        
        #expect(filtered.isEmpty)
    }
}

private extension TextRoomTimelineItem {
    init(text: String, sender: String) {
        self.init(id: .randomEvent,
                  timestamp: .mock,
                  isOutgoing: false,
                  isEditable: false,
                  canBeRepliedTo: true,
                  sender: .init(id: "@\(sender):server.com", displayName: sender),
                  content: .init(body: text))
    }
}

private extension RedactedRoomTimelineItem {
    init(sender: String) {
        self.init(id: .randomEvent,
                  body: L10n.commonMessageRemoved,
                  timestamp: .mock,
                  isOutgoing: false,
                  isEditable: false,
                  canBeRepliedTo: false,
                  sender: .init(id: "@\(sender):server.com", displayName: sender))
    }
}
