//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

/// Room-composer sticker picker: choose a pack, then tap a sticker to send it.
struct SetkaStickerPickerView: View {
    private struct StickerSelectionPreview: Identifiable {
        let id = UUID()
        let pack: SetkaStickerPack
        let sticker: SetkaSticker
    }
    
    @ObservedObject var context: SetkaStickerPacksScreenViewModel.Context
    let roomID: String
    var mediaProvider: MediaProviderProtocol?

    @State private var selectedPackID: String?
    @State private var selectedStickerPreview: StickerSelectionPreview?

    private var stickerPacks: [SetkaStickerPack] {
        context.viewState.packs.filter { $0.kind == .sticker }
    }

    private var selectedPack: SetkaStickerPack? {
        if let selectedPackID {
            return stickerPacks.first { $0.id == selectedPackID }
        }
        return stickerPacks.first
    }

    var body: some View {
        VStack(spacing: 0) {
            if context.viewState.isLoading {
                SetkaLoadingView(message: "Загрузка стикеров…", style: .compact)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if stickerPacks.isEmpty {
                ContentUnavailableView("Нет стикеров",
                                       systemImage: "face.smiling",
                                       description: Text("Создайте пак в настройках Сетки"))
            } else {
                packSelector
                stickerGrid
            }
        }
        .setkaLoadingOverlay(context.viewState.showsLoadingOverlay,
                             message: context.viewState.loadingOverlayMessage)
        .onAppear {
            if selectedPackID == nil {
                selectedPackID = stickerPacks.first?.id
            }
        }
        .onChange(of: stickerPacks.map(\.id)) { _, ids in
            if let selectedPackID, !ids.contains(selectedPackID) {
                self.selectedPackID = ids.first
            }
        }
    }

    private var packSelector: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(stickerPacks) { pack in
                    Button {
                        selectedPackID = pack.id
                    } label: {
                        VStack(spacing: 4) {
                            if let preview = pack.stickers.first {
                                stickerThumb(preview, size: 44)
                            } else {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color.compound.bgSubtleSecondary)
                                    .frame(width: 44, height: 44)
                            }
                            Text(pack.name)
                                .font(.compound.bodyXS)
                                .lineLimit(1)
                                .foregroundColor(selectedPack?.id == pack.id ? .compound.textActionAccent : .compound.textSecondary)
                        }
                        .padding(6)
                        .background(selectedPack?.id == pack.id ? Color.compound.bgSubtleSecondary : .clear, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private var stickerGrid: some View {
        ScrollView {
            if let pack = selectedPack {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                    ForEach(pack.stickers) { sticker in
                        Button {
                            selectedStickerPreview = .init(pack: pack, sticker: sticker)
                        } label: {
                            stickerThumb(sticker, size: 72)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)
            }
        }
        .sheet(item: $selectedStickerPreview) { preview in
            ElementNavigationStack {
                VStack(spacing: 16) {
                    stickerThumb(preview.sticker, size: 140)
                    Text(preview.pack.name)
                        .font(.compound.headingSMSemibold)
                    Text(preview.pack.kind == .emoji ? "Эмодзи-пак" : "Стикер-пак")
                        .font(.compound.bodySM)
                        .foregroundColor(.compound.textSecondary)
                    
                    HStack(spacing: 8) {
                        Button("Посмотреть пак") {
                            selectedPackID = preview.pack.id
                            selectedStickerPreview = nil
                        }
                        .buttonStyle(.compound(.secondary))
                        
                        Button("Отправить") {
                            context.send(viewAction: .sendSticker(preview.sticker, roomID: roomID))
                            selectedStickerPreview = nil
                        }
                        .buttonStyle(.compound(.primary))
                    }
                }
                .padding()
            }
            .presentationDetents([.medium])
        }
    }

    @ViewBuilder
    private func stickerThumb(_ sticker: SetkaSticker, size: CGFloat) -> some View {
        Group {
            if let url = URL(string: sticker.mxcUrl) {
                LoadableImage(url: url, mediaProvider: mediaProvider) {
                    Rectangle().fill(Color.compound.bgSubtleSecondary)
                }
            } else {
                Rectangle().fill(Color.compound.bgSubtleSecondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}
