//
// Copyright 2025 Element Creations Ltd.
// Copyright 2024-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct PinnedItemsBannerView: View {
    enum Style {
        case standalone
        /// Inside `RoomChatTopChrome` — no own background, denser Telegram layout.
        case embedded
    }

    let state: PinnedEventsBannerState
    var style: Style = .standalone
    
    let onMainButtonTap: () -> Void
    let onViewAllButtonTap: () -> Void
    
    var body: some View {
        HStack(spacing: 0) {
            mainButton
            viewAllButton
        }
        .padding(.vertical, style == .embedded ? 10 : 16)
        .padding(.leading, style == .embedded ? 12 : 16)
        .padding(.trailing, style == .embedded ? 8 : 0)
    }
    
    private var mainButton: some View {
        Button { onMainButtonTap() } label: {
            HStack(spacing: 0) {
                HStack(spacing: style == .embedded ? 8 : 10) {
                    if style == .embedded {
                        Capsule()
                            .fill(Color.compound.textPrimary.opacity(0.85))
                            .frame(width: 2.5, height: 28)
                            .accessibilityHidden(true)
                    } else {
                        PinnedItemsIndicatorView(pinIndex: state.selectedPinnedIndex, pinsCount: state.count)
                            .accessibilityHidden(true)
                        CompoundIcon(\.pinSolid, size: .small, relativeTo: .compound.bodyMD)
                            .foregroundColor(Color.compound.iconSecondaryAlpha)
                            .accessibilityHidden(true)
                    }
                    content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .disabled(state.isLoading)
        .accessibilityElement(children: .contain)
    }
    
    private var viewAllButton: some View {
        Button { onViewAllButtonTap() } label: {
            Group {
                if style == .embedded {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.compound.iconSecondary)
                        .frame(width: 36, height: 36)
                        .overlay(alignment: .topTrailing) {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 7, weight: .bold))
                                .foregroundStyle(Color.compound.iconSecondary)
                                .offset(x: -4, y: 6)
                        }
                        .opacity(state.isLoading ? 0 : 1)
                        .overlay {
                            ProgressView()
                                .opacity(state.isLoading ? 1 : 0)
                        }
                } else {
                    Text(state.isLoading ? "" : L10n.screenRoomPinnedBannerViewAllButtonTitle)
                        .font(.compound.bodyMDSemibold)
                        .foregroundStyle(Color.compound.textPrimary)
                        .opacity(state.isLoading ? 0 : 1)
                        .overlay(alignment: .trailing) {
                            ProgressView()
                                .opacity(state.isLoading ? 1 : 0)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 5)
                }
            }
        }
        .disabled(state.isLoading)
        .accessibilityLabel(L10n.screenRoomPinnedBannerViewAllButtonTitle)
    }
    
    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            if style == .embedded {
                Text(UntranslatedL10n.screenRoomPinnedBannerTitle)
                    .font(.compound.bodySMSemibold)
                    .foregroundStyle(Color.compound.textPrimary)
                    .lineLimit(1)
            } else if state.count > 1 {
                Text(state.bannerIndicatorDescription)
                    .font(.compound.bodySM)
                    .foregroundColor(.compound.textActionAccent)
                    .lineLimit(1)
            }
            Text(state.displayedMessage)
                .font(.compound.bodyMD)
                .foregroundColor(.compound.textPrimary)
                .lineLimit(1)
        }
    }
}

struct PinnedItemsBannerView_Previews: PreviewProvider, TestablePreview {
    static var attributedContent: AttributedString {
        var boldPart = AttributedString("Image:")
        boldPart.bold()
        var finalString = boldPart + " content.png"
        // This should be ignored when presented
        finalString.font = .headline
        return finalString
    }
    
    static var previews: some View {
        VStack(spacing: 20) {
            PinnedItemsBannerView(state: .loaded(state: .init(pinnedEventContents: ["1": "Content",
                                                                                    "2": "2",
                                                                                    "3": "3"],
                selectedPinnedEventID: "1")),
                                  onMainButtonTap: { },
                                  onViewAllButtonTap: { })
            PinnedItemsBannerView(state: .loaded(state: .init(pinnedEventContents: ["1": "Very very very very long content here",
                                                                                    "2": "2"],
                selectedPinnedEventID: "1")),
                                  onMainButtonTap: { },
                                  onViewAllButtonTap: { })
            PinnedItemsBannerView(state: .loaded(state: .init(pinnedEventContents: ["1": attributedContent],
                                                              selectedPinnedEventID: "1")),
                                  onMainButtonTap: { },
                                  onViewAllButtonTap: { })
            PinnedItemsBannerView(state: .loading(numbersOfEvents: 5),
                                  onMainButtonTap: { },
                                  onViewAllButtonTap: { })
        }
        .padding()
        .background(.gray)
        .previewLayout(.sizeThatFits)
    }
}
