//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

/// Telegram-style album: one bubble, up to 10 tiles, "+N" on the last when there are more.
struct SetkaGalleryTimelineView: View {
    @Environment(\.timelineContext) private var context
    let timelineItem: GalleryRoomTimelineItem

    private static let spacing: CGFloat = 2
    private static let maxTiles = 10

    private var attachments: [SetkaGalleryAttachment] {
        timelineItem.content.attachments
    }

    private var visibleCount: Int {
        min(attachments.count, Self.maxTiles)
    }

    private var columnWidth: CGFloat {
        min(320, max(220, UIScreen.main.bounds.width - 108))
    }

    var body: some View {
        TimelineStyler(timelineItem: timelineItem) {
            VStack(alignment: .leading, spacing: 8) {
                grid
                if let caption = timelineItem.content.caption, !caption.isEmpty {
                    if let formatted = timelineItem.content.formattedCaption {
                        FormattedBodyText(attributedString: formatted,
                                          trailingReservedSize: timelineItem.trailingReservedSize,
                                          boostFontSize: timelineItem.shouldBoost)
                    } else {
                        FormattedBodyText(text: caption,
                                          trailingReservedSize: timelineItem.trailingReservedSize,
                                          boostFontSize: timelineItem.shouldBoost)
                    }
                }
            }
            .frame(width: columnWidth, alignment: .leading)
        }
    }

    private var grid: some View {
        let rows = Self.rows(for: visibleCount)
        return VStack(spacing: Self.spacing) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, indices in
                row(indices)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func row(_ indices: [Int]) -> some View {
        let height = rowHeight(tileCount: indices.count)
        return HStack(spacing: Self.spacing) {
            ForEach(indices, id: \.self) { index in
                tile(at: index)
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
            }
        }
        .frame(height: height)
    }

    private func rowHeight(tileCount: Int) -> CGFloat {
        if visibleCount == 1 {
            return singleTileHeight
        }
        if visibleCount == 2 {
            return 168
        }
        if tileCount == 1 {
            return 220
        }
        return tileCount >= 4 ? 72 : 96
    }

    private var singleTileHeight: CGFloat {
        let aspect = attachmentAspect(at: 0) ?? 1
        let raw = columnWidth / max(aspect, 0.35)
        return min(360, max(120, raw))
    }

    @ViewBuilder
    private func tile(at index: Int) -> some View {
        let overflow = index == visibleCount - 1 && attachments.count > Self.maxTiles
            ? attachments.count - (Self.maxTiles - 1)
            : 0
        Button {
            context?.send(viewAction: .galleryMediaTapped(itemID: timelineItem.id, index: index))
        } label: {
            ZStack {
                tileContent(attachments[index])
                if case .video(let video) = attachments[index] {
                    videoBadge(duration: video.videoInfo.duration)
                }
                if overflow > 1 {
                    Color.black.opacity(0.45)
                    Text("+\(overflow)")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func tileContent(_ attachment: SetkaGalleryAttachment) -> some View {
        switch attachment {
        case .image(let image):
            let source = image.thumbnailInfo?.source ?? image.imageInfo.source
            LoadableImage(mediaSource: source,
                          mediaType: .timelineItem(uniqueID: timelineItem.id.uniqueID),
                          blurhash: image.blurhash,
                          size: image.imageInfo.size,
                          mediaProvider: context?.mediaProvider) {
                Color.compound.bgSubtlePrimary
            }
            .scaledToFill()
        case .video(let video):
            if let source = video.thumbnailInfo?.source {
                LoadableImage(mediaSource: source,
                              mediaType: .timelineItem(uniqueID: timelineItem.id.uniqueID),
                              blurhash: video.blurhash,
                              size: video.thumbnailInfo?.size,
                              mediaProvider: context?.mediaProvider) {
                    Color.compound.bgSubtlePrimary
                }
                .scaledToFill()
            } else {
                Color.compound.bgSubtlePrimary
            }
        case .file(let filename):
            VStack(spacing: 6) {
                Image(systemName: "doc.fill")
                    .font(.title3)
                Text(filename)
                    .font(.compound.bodyXS)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(Color.compound.textSecondary)
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.compound.bgSubtlePrimary)
        }
    }

    private func videoBadge(duration: TimeInterval) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                Image(systemName: "play.fill")
                    .font(.system(size: 9, weight: .bold))
                if duration > 0 {
                    Text(durationText(duration))
                        .font(.system(size: 11, weight: .semibold))
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(Color.black.opacity(0.35))
        }
    }

    private func attachmentAspect(at index: Int) -> CGFloat? {
        switch attachments[index] {
        case .image(let image):
            image.imageInfo.aspectRatio
        case .video(let video):
            video.videoInfo.aspectRatio ?? video.thumbnailInfo?.aspectRatio
        case .file:
            nil
        }
    }

    private func durationText(_ duration: TimeInterval) -> String {
        let total = Int(duration.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// One bubble: a large first tile, then the rest in strips, with a 2 pt gap between them.
    private static func rows(for count: Int) -> [[Int]] {
        switch count {
        case 1: return [[0]]
        case 2: return [[0, 1]]
        case 3: return [[0], [1, 2]]
        case 4: return [[0], [1, 2, 3]]
        case 5: return [[0], [1, 2, 3, 4]]
        case 6: return [[0], [1, 2, 3], [4, 5]]
        case 7: return [[0], [1, 2, 3], [4, 5, 6]]
        case 8: return [[0], [1, 2, 3], [4, 5, 6, 7]]
        case 9: return [[0], [1, 2, 3], [4, 5, 6], [7, 8]]
        default: return [[0], [1, 2, 3], [4, 5, 6], [7, 8, 9]]
        }
    }
}
