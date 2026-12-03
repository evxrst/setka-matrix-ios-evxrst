//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import SwiftUI

struct StickerRoomTimelineView: View {
    private struct StickerPackPreview: Identifiable {
        let id = UUID()
        let pack: SetkaStickerPack
    }
    
    @Environment(\.timelineContext) private var context
    let timelineItem: StickerRoomTimelineItem
    @State private var stickerPackPreview: StickerPackPreview?
    
    var body: some View {
        TimelineStyler(timelineItem: timelineItem) {
            LoadableImage(mediaSource: timelineItem.imageInfo.source,
                          mediaType: .timelineItem(uniqueID: timelineItem.id.uniqueID),
                          blurhash: timelineItem.blurhash,
                          size: CGSize(width: 168, height: 168),
                          mediaProvider: context?.mediaProvider) {
                placeholder
            }
            .scaledToFit()
            .frame(width: 168, height: 168)
            .clipped()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(L10n.commonSticker), \(timelineItem.body)")
            .onTapGesture {
                if let sourceURL = timelineItem.imageInfo.source.url?.absoluteString,
                   let pack = context?.viewState.setkaStickerPacksByStickerURL[sourceURL] {
                    stickerPackPreview = .init(pack: pack)
                } else {
                    context?.send(viewAction: .mediaTapped(itemID: timelineItem.id))
                }
            }
        }
        .sheet(item: $stickerPackPreview) { preview in
            ElementNavigationStack {
                VStack(alignment: .leading, spacing: 16) {
                    Text(preview.pack.name)
                        .font(.compound.headingSMSemibold)
                    Text("Стикер из этого пака")
                        .font(.compound.bodySM)
                        .foregroundColor(.compound.textSecondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(preview.pack.stickers.prefix(20)) { sticker in
                                if let url = URL(string: sticker.mxcUrl) {
                                    LoadableImage(url: url, mediaProvider: context?.mediaProvider) {
                                        Rectangle().fill(Color.compound.bgSubtleSecondary)
                                    }
                                    .frame(width: 48, height: 48)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }
                    }
                    
                    Button("Открыть стикер") {
                        stickerPackPreview = nil
                        context?.send(viewAction: .mediaTapped(itemID: timelineItem.id))
                    }
                    .buttonStyle(.compound(.primary))
                }
                .padding()
            }
            .presentationDetents([.medium])
        }
    }
    
    private var placeholder: some View {
        Rectangle()
            .foregroundColor(timelineItem.isOutgoing ? .compound._bgBubbleOutgoing : .compound._bgBubbleIncoming)
            .opacity(0.3)
            .frame(width: 168, height: 168)
    }
}

struct StickerRoomTimelineView_Previews: PreviewProvider, TestablePreview {
    static let viewModel = TimelineViewModel.mock
    
    static var previews: some View {
        VStack(spacing: 20.0) {
            StickerRoomTimelineView(timelineItem: StickerRoomTimelineItem(id: .randomEvent,
                                                                          body: "Some image",
                                                                          timestamp: .mock,
                                                                          isOutgoing: false,
                                                                          isEditable: false,
                                                                          canBeRepliedTo: true,
                                                                          sender: .init(id: "Bob"),
                                                                          imageInfo: .mockImage))
            
            StickerRoomTimelineView(timelineItem: StickerRoomTimelineItem(id: .randomEvent,
                                                                          body: "Blurhashed image",
                                                                          timestamp: .mock,
                                                                          isOutgoing: false,
                                                                          isEditable: false,
                                                                          canBeRepliedTo: true,
                                                                          sender: .init(id: "Bob"),
                                                                          imageInfo: .mockImage,
                                                                          blurhash: "L%KUc%kqS$RP?Ks,WEf8OlrqaekW"))
        }
        .environmentObject(viewModel.context)
        .environment(\.timelineContext, viewModel.context)
    }
}
