//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

/// One album message: up to the attachments the sender put in a single gallery event.
struct GalleryRoomTimelineItem: EventBasedMessageTimelineItemProtocol, Equatable {
    let id: TimelineItemIdentifier
    let timestamp: Date
    let isOutgoing: Bool
    let isEditable: Bool
    let canBeRepliedTo: Bool
    var shouldBoost = false

    let sender: TimelineItemSender
    let content: GalleryRoomTimelineItemContent
    var properties = RoomTimelineItemProperties()

    var body: String {
        content.caption ?? content.body
    }

    var contentType: EventBasedMessageTimelineItemContentType {
        .text(.init(body: body))
    }

    /// A standalone image or video the media viewer already knows how to open.
    func previewItem(at index: Int) -> EventBasedMessageTimelineItemProtocol? {
        guard content.attachments.indices.contains(index) else { return nil }
        switch content.attachments[index] {
        case .image(let image):
            return ImageRoomTimelineItem(id: id,
                                         timestamp: timestamp,
                                         isOutgoing: isOutgoing,
                                         isEditable: false,
                                         canBeRepliedTo: false,
                                         sender: sender,
                                         content: image)
        case .video(let video):
            return VideoRoomTimelineItem(id: id,
                                         timestamp: timestamp,
                                         isOutgoing: isOutgoing,
                                         isEditable: false,
                                         canBeRepliedTo: false,
                                         sender: sender,
                                         content: video)
        case .file:
            return nil
        }
    }
}

struct GalleryRoomTimelineItemContent: Equatable {
    let body: String
    var caption: String?
    var formattedCaption: AttributedString?
    let attachments: [SetkaGalleryAttachment]
}

enum SetkaGalleryAttachment: Equatable {
    case image(ImageRoomTimelineItemContent)
    case video(VideoRoomTimelineItemContent)
    case file(filename: String)

    var isVisual: Bool {
        switch self {
        case .image, .video:
            true
        case .file:
            false
        }
    }
}
