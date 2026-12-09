//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

/// Views + timestamp row at the bottom of a channel post (Telegram-style).
struct SetkaChannelPostMetaRow: View {
    let viewCount: Int?
    let timestamp: Date
    var isEdited = false

    var body: some View {
        HStack(spacing: 5) {
            if let viewCount, viewCount > 0 {
                CompoundIcon(\.visibilityOn, size: .xSmall, relativeTo: .compound.bodyXS)
                Text("\(viewCount)")
            }

            Text(localizedTime)
        }
        .font(.compound.bodyXS)
        .foregroundStyle(Color.compound.textSecondary)
        .lineLimit(1)
    }

    private var localizedTime: String {
        var start = ""
        if isEdited {
            start = "\(L10n.commonEditedSuffix) "
        }
        return start + timestamp.formattedTime()
    }
}

/// Display size for channel media — matches timeline caps but widens narrow viewports for side fill.
struct SetkaChannelMediaFrameMetrics {
    let width: CGFloat
    let height: CGFloat
    let needsSideFill: Bool

    /// Size the attachment from its aspect ratio, capped like a chat bubble.
    /// A full-width frame made every photo the same wide block.
    static func resolve(imageInfo: ImageInfoProxy?) -> SetkaChannelMediaFrameMetrics {
        let maxWidth = max(160, UIScreen.main.bounds.width - 72)
        let minHeight: CGFloat = 72
        let maxHeight: CGFloat = 440

        guard let aspectRatio = imageInfo?.aspectRatio, aspectRatio > 0 else {
            return SetkaChannelMediaFrameMetrics(width: min(maxWidth, 220), height: 160, needsSideFill: false)
        }

        var width = maxWidth
        var height = width / aspectRatio
        if height > maxHeight {
            height = maxHeight
            width = min(maxWidth, height * aspectRatio)
        } else if height < minHeight {
            height = minHeight
            width = min(maxWidth, height * aspectRatio)
        }
        return SetkaChannelMediaFrameMetrics(width: width, height: height, needsSideFill: false)
    }
}

/// Blurred, upscaled copy of the media behind the sharp foreground (Telegram channel posts).
struct SetkaChannelFilledMediaLayout: View {
    let metrics: SetkaChannelMediaFrameMetrics
    let cornerRadius: CGFloat
    let foreground: AnyView

    /// Blurring a downscaled copy and scaling it up looks the same but is far cheaper while scrolling.
    private static let blurDownscale: CGFloat = 6

    var body: some View {
        ZStack {
            foreground
                .aspectRatio(contentMode: .fill)
                .frame(width: metrics.width / Self.blurDownscale, height: metrics.height / Self.blurDownscale)
                .clipped()
                .blur(radius: 28 / Self.blurDownscale, opaque: true)
                .scaleEffect(Self.blurDownscale * 1.15)
                .frame(width: metrics.width, height: metrics.height)
                .clipped()
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            Color.black.opacity(0.32)

            foreground
                .aspectRatio(contentMode: .fit)
                .frame(width: metrics.width, height: metrics.height)
        }
        .frame(width: metrics.width, height: metrics.height)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

struct SetkaChannelPostViews_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        SetkaChannelPostMetaRow(viewCount: 30, timestamp: .mock)
            .padding()
            .background(Color.compound.bgCanvasDefault)
    }
}
