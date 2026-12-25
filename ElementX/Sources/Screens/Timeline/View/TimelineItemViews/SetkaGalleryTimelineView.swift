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

    private static let spacing: CGFloat = 1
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
                    Group {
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
                    .padding(.horizontal, 10)
                    .padding(.top, 6)
                }
            }
            .frame(width: columnWidth, alignment: .leading)
        }
    }

    private var grid: some View {
        // The bubble clips the shared outer mask. Tiles stay flush inside it.
        mosaic
    }

    @ViewBuilder
    private var mosaic: some View {
        let gap = Self.spacing
        switch visibleCount {
        case 0:
            EmptyView()
        case 1:
            tile(at: 0)
                .frame(height: singleTileHeight)
        case 2:
            equalRow([0, 1], height: columnWidth * 0.62, gap: gap)
        case 3:
            HStack(spacing: gap) {
                tile(at: 0)
                VStack(spacing: gap) {
                    tile(at: 1)
                    tile(at: 2)
                }
                .frame(width: columnWidth * 0.38)
            }
            .frame(height: columnWidth * 0.72)
        case 4:
            VStack(spacing: gap) {
                equalRow([0, 1], height: columnWidth * 0.42, gap: gap)
                equalRow([2, 3], height: columnWidth * 0.42, gap: gap)
            }
        case 5:
            VStack(spacing: gap) {
                equalRow([0, 1], height: columnWidth * 0.4, gap: gap)
                equalRow([2, 3, 4], height: columnWidth * 0.3, gap: gap)
            }
        case 6:
            VStack(spacing: gap) {
                equalRow([0, 1, 2], height: columnWidth * 0.32, gap: gap)
                equalRow([3, 4, 5], height: columnWidth * 0.32, gap: gap)
            }
        case 7:
            VStack(spacing: gap) {
                equalRow([0, 1], height: columnWidth * 0.36, gap: gap)
                equalRow([2, 3, 4], height: columnWidth * 0.28, gap: gap)
                equalRow([5, 6], height: columnWidth * 0.28, gap: gap)
            }
        case 8:
            VStack(spacing: gap) {
                equalRow([0, 1, 2], height: columnWidth * 0.3, gap: gap)
                equalRow([3, 4, 5], height: columnWidth * 0.3, gap: gap)
                equalRow([6, 7], height: columnWidth * 0.3, gap: gap)
            }
        case 9:
            VStack(spacing: gap) {
                equalRow([0, 1, 2], height: columnWidth * 0.3, gap: gap)
                equalRow([3, 4, 5], height: columnWidth * 0.3, gap: gap)
                equalRow([6, 7, 8], height: columnWidth * 0.3, gap: gap)
            }
        default:
            VStack(spacing: gap) {
                equalRow([0, 1, 2], height: columnWidth * 0.28, gap: gap)
                equalRow([3, 4, 5], height: columnWidth * 0.28, gap: gap)
                equalRow([6, 7, 8, 9], height: columnWidth * 0.24, gap: gap)
            }
        }
    }

    private func equalRow(_ indices: [Int], height: CGFloat, gap: CGFloat) -> some View {
        HStack(spacing: gap) {
            ForEach(indices, id: \.self) { index in
                tile(at: index)
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
            }
        }
        .frame(height: height)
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
}
