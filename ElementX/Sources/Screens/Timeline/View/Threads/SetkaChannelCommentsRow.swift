//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

/// Telegram-style comments bar attached to the bottom of a channel post bubble.
struct SetkaChannelCommentsRow: View {
    @Environment(\.setkaCustomization) private var setkaCustomization

    let replyCount: Int
    var fillsWidth = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "bubble.left.fill")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(accentColor)

                Text(label)
                    .font(.compound.bodyMDSemibold)
                    .foregroundStyle(accentColor)
                    .lineLimit(1)

                if fillsWidth {
                    Spacer(minLength: 4)
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accentColor.opacity(0.75))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .frame(minHeight: 44)
            .frame(maxWidth: fillsWidth ? .infinity : nil, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(SetkaChannelCommentsRowButtonStyle())
    }

    private var accentColor: Color {
        setkaCustomization.accentColor ?? Color.compound.textActionAccent
    }

    private var label: String {
        if replyCount > 0 {
            return L10n.commonReplies(replyCount)
        }
        return UntranslatedL10n.screenSetkaChannelLeaveComment
    }
}

private struct SetkaChannelCommentsRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.compound.bgSubtlePrimary.opacity(0.35) : Color.clear)
    }
}

struct SetkaChannelCommentsRow_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        VStack(alignment: .leading, spacing: 12) {
            SetkaChannelCommentsRow(replyCount: 0) { }
            SetkaChannelCommentsRow(replyCount: 12) { }
        }
        .padding()
        .background(Color.compound._bgBubbleIncoming)
        .cornerRadius(16)
        .padding()
        .background(Color.compound.bgCanvasDefault)
    }
}
