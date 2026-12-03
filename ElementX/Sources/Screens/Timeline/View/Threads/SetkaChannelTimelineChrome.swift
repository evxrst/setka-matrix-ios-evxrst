//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

/// Channel identity shown inside a post bubble (Telegram-style sender).
struct SetkaChannelPostInBubbleHeader: View {
    let displayName: String
    var avatarURL: URL?
    var mediaProvider: MediaProviderProtocol?

    var body: some View {
        HStack(spacing: 8) {
            LoadableAvatarImage(url: avatarURL,
                                name: displayName,
                                contentID: displayName,
                                avatarSize: .custom(28),
                                mediaProvider: mediaProvider)

            Text(displayName)
                .font(.compound.bodySMSemibold)
                .foregroundColor(Color.compound.textPrimary)
                .lineLimit(2)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 0)
        }
    }
}

struct SetkaChannelBubbleDivider: View {
    /// Default is subtle (under the channel name). Comments row uses a higher value.
    var opacity: Double = 0.22
    var height: CGFloat = 1 / UIScreen.main.scale

    var body: some View {
        Rectangle()
            .fill(Color.compound.borderInteractiveSecondary.opacity(opacity))
            .frame(height: height)
    }
}

/// "Forwarded from …" badge above channel posts (Telegram-style).
struct SetkaForwardedMessageHeaderView: View {
    let source: SetkaForwardedMessageSource
    let mediaProvider: MediaProviderProtocol?

    var body: some View {
        HStack(spacing: 6) {
            Spacer(minLength: 0)

            if let avatarURL = source.avatarURL {
                LoadableAvatarImage(url: avatarURL,
                                    name: source.displayName,
                                    contentID: source.displayName,
                                    avatarSize: .custom(16),
                                    mediaProvider: mediaProvider)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(UntranslatedL10n.screenSetkaChannelForwardedFrom)
                    .font(.compound.bodyXS)
                    .foregroundStyle(Color.compound.textSecondary)
                Text(source.displayName)
                    .font(.compound.bodySMSemibold)
                    .foregroundStyle(Color.compound.textActionAccent)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityElement(children: .combine)
    }
}

/// Compact comment affordance below video circles on the channel feed.
struct SetkaChannelCircleCommentsButton: View {
    @Environment(\.setkaCustomization) private var setkaCustomization

    let replyCount: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "bubble.left")
                    .font(.system(size: 14, weight: .semibold))
                if replyCount > 0 {
                    Text(L10n.commonReplies(replyCount))
                        .font(.compound.bodySMSemibold)
                }
            }
            .foregroundStyle(accentColor)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(accentColor.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var accentColor: Color {
        setkaCustomization.accentColor ?? Color.compound.textActionAccent
    }
}

/// Telegram-style empty discussion hint shown under the root post.
struct SetkaChannelDiscussionEmptyHint: View {
    var body: some View {
        VStack(spacing: 10) {
            SetkaChannelBubbleDivider()
                .padding(.horizontal, 4)

            Text(UntranslatedL10n.screenSetkaChannelDiscussionEmpty)
                .font(.compound.bodyMD)
                .foregroundStyle(Color.compound.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 24)
                .padding(.top, 6)
                .padding(.bottom, 20)
        }
        .accessibilityElement(children: .combine)
    }
}

struct SetkaChannelPostInBubbleHeader_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        VStack(alignment: .leading, spacing: 12) {
            SetkaChannelPostInBubbleHeader(displayName: "indstry эвхрста",
                                           avatarURL: nil,
                                           mediaProvider: nil)
            SetkaForwardedMessageHeaderView(source: .init(displayName: "Stereotype", avatarURL: nil),
                                            mediaProvider: nil)
            SetkaChannelCircleCommentsButton(replyCount: 3, action: { })
        }
        .padding()
        .background(Color.compound.bgCanvasDefault)
    }
}
