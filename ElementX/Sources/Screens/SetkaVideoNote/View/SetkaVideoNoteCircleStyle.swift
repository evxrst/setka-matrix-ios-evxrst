//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

/// Shared sizing + motion for video-note circles across timeline, player, etc.
enum SetkaVideoNoteCircleStyle {
    static let collapsedDiameter: CGFloat = 148
    static let expandedDiameter: CGFloat = 232
    /// Larger circles for the TikTok-style home feed.
    static let feedCollapsedDiameter: CGFloat = 220
    static let feedExpandedDiameter: CGFloat = 300

    static var expandAnimation: Animation {
        .spring(response: 0.46, dampingFraction: 0.84)
    }

    static var collapseAnimation: Animation {
        .spring(response: 0.4, dampingFraction: 0.86)
    }

    static func diameter(isExpanded: Bool) -> CGFloat {
        isExpanded ? expandedDiameter : collapsedDiameter
    }

    static func feedDiameter(isExpanded: Bool) -> CGFloat {
        isExpanded ? feedExpandedDiameter : feedCollapsedDiameter
    }
}

private struct VideoNoteCircleSizeModifier: AnimatableModifier {
    var diameter: CGFloat

    var animatableData: CGFloat {
        get { diameter }
        set { diameter = newValue }
    }

    func body(content: Content) -> some View {
        content
            .frame(width: max(1, diameter), height: max(1, diameter))
    }
}

extension View {
    /// Applies the standard video-note circle chrome with smooth diameter interpolation.
    func setkaVideoNoteCircle(isExpanded: Bool) -> some View {
        modifier(VideoNoteCircleSizeModifier(diameter: SetkaVideoNoteCircleStyle.diameter(isExpanded: isExpanded)))
            .clipShape(Circle())
            .overlay {
                Circle()
                    .stroke(Color.compound.borderInteractiveSecondary.opacity(0.35), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.2), radius: 8, x: 0, y: 4)
            .contentShape(Circle())
    }

    /// Feed-sized video note circle (larger than timeline defaults).
    func setkaFeedVideoNoteCircle(isExpanded: Bool) -> some View {
        modifier(VideoNoteCircleSizeModifier(diameter: SetkaVideoNoteCircleStyle.feedDiameter(isExpanded: isExpanded)))
            .clipShape(Circle())
            .overlay {
                Circle()
                    .stroke(Color.compound.borderInteractiveSecondary.opacity(0.35), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.2), radius: 8, x: 0, y: 4)
            .contentShape(Circle())
    }

    /// Fixed feed circle — no animatable diameter so TikTok chrome doesn't spread during layout.
    func setkaFeedVideoNoteCircleFixedSize() -> some View {
        let diameter = SetkaVideoNoteCircleStyle.feedExpandedDiameter
        return frame(width: diameter, height: diameter)
            .clipShape(Circle())
            .overlay {
                Circle()
                    .stroke(Color.compound.borderInteractiveSecondary.opacity(0.35), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.2), radius: 8, x: 0, y: 4)
            .contentShape(Circle())
    }
}
