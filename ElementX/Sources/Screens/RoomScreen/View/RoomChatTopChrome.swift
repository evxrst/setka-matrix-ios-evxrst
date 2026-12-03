//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

/// Telegram-style unified chrome under the room nav bar: mini-player stacked above pinned message.
struct RoomChatTopChrome: View {
    var mediaPlayer: CompactMediaPlayerModel?
    var isPlayerVisible: Bool
    let pinnedState: PinnedEventsBannerState?
    let onPinnedMainTap: () -> Void
    let onPinnedViewAllTap: () -> Void

    private let cornerRadius: CGFloat = 14
    private let horizontalInset: CGFloat = 8

    var body: some View {
        let showPlayer = isPlayerVisible && mediaPlayer?.currentItem != nil
        let showPinned = pinnedState.map { !$0.isEmpty } ?? false

        if showPlayer || showPinned {
            VStack(spacing: 0) {
                if let mediaPlayer, showPlayer {
                    CompactMediaPlayerView(model: mediaPlayer, placement: .roomBanner)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                if showPlayer, showPinned {
                    Rectangle()
                        .fill(Color.compound.borderInteractiveSecondary.opacity(0.4))
                        .frame(height: 1 / UIScreen.main.scale)
                        .padding(.horizontal, 12)
                }

                if let pinnedState, showPinned {
                    PinnedItemsBannerView(state: pinnedState,
                                          style: .embedded,
                                          onMainButtonTap: onPinnedMainTap,
                                          onViewAllButtonTap: onPinnedViewAllTap)
                }
            }
            .setkaChatChromeDepthBubble(cornerRadius: cornerRadius)
            .padding(.horizontal, horizontalInset)
            .padding(.top, 4)
            .padding(.bottom, 6)
        }
    }
}

// MARK: - Depth bubble chrome (glass over wallpaper, no solid plate)

private extension View {
    func setkaChatChromeDepthBubble(cornerRadius: CGFloat) -> some View {
        modifier(SetkaChatChromeDepthBubbleModifier(cornerRadius: cornerRadius))
    }
}

private struct SetkaChatChromeDepthBubbleModifier: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background {
                depthBubbleBackground(in: shape)
            }
            .clipShape(shape)
            .overlay {
                shape.stroke(Color.compound.borderInteractiveSecondary.opacity(0.32), lineWidth: 0.5)
            }
            .shadow(color: .black.opacity(0.14), radius: 14, x: 0, y: 5)
    }

    @ViewBuilder
    private func depthBubbleBackground(in shape: RoundedRectangle) -> some View {
        if #available(iOS 26, *), !ProcessInfo.isRunningUnitTests {
            shape
                .fill(.clear)
                .glassEffect(.regular, in: shape)
        } else {
            shape
                .fill(.ultraThinMaterial)
        }
    }
}
