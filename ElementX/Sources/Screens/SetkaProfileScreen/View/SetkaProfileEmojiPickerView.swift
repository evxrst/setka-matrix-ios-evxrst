//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

/// Profile emoji picker with pack tabs, grid, and optional clear action.
struct SetkaProfileEmojiPickerView: View {
    let title: String
    let emojiPacks: [SetkaStickerPack]
    var mediaProvider: MediaProviderProtocol?
    var currentMxc: String?
    let onSelect: (String?) -> Void
    
    @Environment(\.dismiss) private var dismiss
    @State private var selectedPackID: String?
    
    private var selectedPack: SetkaStickerPack? {
        if let selectedPackID {
            return emojiPacks.first { $0.id == selectedPackID }
        }
        return emojiPacks.first
    }
    
    var body: some View {
        ElementNavigationStack {
            Group {
                if emojiPacks.isEmpty {
                    ContentUnavailableView("Нет эмодзи",
                                           systemImage: "face.smiling",
                                           description: Text("Создайте пак эмодзи в настройках Сетки"))
                } else {
                    VStack(spacing: 0) {
                        packSelector
                        Divider()
                        stickerGrid
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.actionCancel) {
                        dismiss()
                    }
                }
                if currentMxc?.isEmpty == false {
                    ToolbarItem(placement: .destructiveAction) {
                        Button("Убрать") {
                            onSelect(nil)
                            dismiss()
                        }
                    }
                }
            }
            .onAppear {
                if selectedPackID == nil {
                    selectedPackID = emojiPacks.first?.id
                }
            }
        }
    }
    
    private var packSelector: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(emojiPacks) { pack in
                    Button {
                        selectedPackID = pack.id
                    } label: {
                        VStack(spacing: 4) {
                            if let preview = pack.stickers.first {
                                stickerThumb(preview, size: 40)
                            } else {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color.compound.bgSubtleSecondary)
                                    .frame(width: 40, height: 40)
                            }
                            Text(pack.name)
                                .font(.compound.bodyXS)
                                .lineLimit(1)
                                .foregroundColor(selectedPack?.id == pack.id ? .compound.textActionAccent : .compound.textSecondary)
                        }
                        .frame(width: 64)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(selectedPack?.id == pack.id
                                      ? Color.compound.bgSubtlePrimary
                                      : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
        }
        .background(Color.compound.bgCanvasDefault)
    }
    
    @ViewBuilder
    private var stickerGrid: some View {
        ScrollView {
            if let pack = selectedPack, !pack.stickers.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 10) {
                    ForEach(pack.stickers, id: \.mxcUrl) { sticker in
                        Button {
                            onSelect(sticker.mxcUrl)
                            dismiss()
                        } label: {
                            stickerThumb(sticker, size: 52)
                                .overlay {
                                    if sticker.mxcUrl == currentMxc {
                                        RoundedRectangle(cornerRadius: 10)
                                            .strokeBorder(Color.compound.borderInteractivePrimary, lineWidth: 2)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            } else {
                ContentUnavailableView("Пак пуст",
                                       systemImage: "tray",
                                       description: Text("В этом паке пока нет эмодзи"))
                    .padding()
            }
        }
        .background(Color.compound.bgCanvasDefault)
    }
    
    @ViewBuilder
    private func stickerThumb(_ sticker: SetkaSticker, size: CGFloat) -> some View {
        if let url = URL(string: sticker.mxcUrl) {
            LoadableImage(url: url, mediaProvider: mediaProvider) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.compound.bgSubtleSecondary)
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.compound.bgSubtleSecondary)
                .frame(width: size, height: size)
        }
    }
}
