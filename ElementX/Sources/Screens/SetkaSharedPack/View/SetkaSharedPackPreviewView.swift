//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

struct SetkaSharedPackPreviewView: View {
    @ObservedObject var model: SetkaSharedPackPreviewModel
    var mediaProvider: MediaProviderProtocol?
    let onOpenPlus: () -> Void
    let onImported: () -> Void

    var body: some View {
        ElementNavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if model.isLoading, model.pack == nil {
                        SetkaLoadingView(message: "Загрузка пака…", style: .compact)
                            .frame(maxWidth: .infinity, minHeight: 180)
                    } else if let pack = model.pack {
                        header(for: pack)
                        stickerGrid(pack.stickers)
                    }

                    if let error = model.error {
                        Text(error)
                            .font(.compound.bodySM)
                            .foregroundColor(.compound.textCriticalPrimary)
                    }
                }
                .padding()
            }
            .navigationTitle("Просмотр пака")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.actionCancel) {
                        model.dismiss()
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    Task { await apply() }
                } label: {
                    if model.isApplying {
                        ProgressView()
                            .tint(.compound.iconAccentPrimary)
                            .frame(maxWidth: .infinity)
                    } else {
                        Text(primaryActionTitle)
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.compound(.primary))
                .disabled(model.pack == nil || model.isApplying || model.isOwnSharedPack)
                .padding()
                .background(.ultraThinMaterial)
            }
        }
        .setkaLoadingOverlay(model.isApplying, message: model.isInstalled ? "Удаление…" : "Добавление пака…")
        .presentationDetents([.medium, .large])
        .task {
            await SetkaAppServices.shared.refreshPlusSubscription()
        }
    }
    
    private var primaryActionTitle: String {
        if model.isOwnSharedPack {
            return "Это ваш пак"
        }
        return model.isInstalled ? "Удалить из коллекции" : "Добавить пак"
    }

    @ViewBuilder
    private func header(for pack: SetkaStickerPack) -> some View {
        HStack(spacing: 12) {
            if let iconMxcUrl = pack.iconMxcUrl, let url = URL(string: iconMxcUrl) {
                LoadableImage(url: url, mediaProvider: mediaProvider) {
                    Color.compound.bgSubtleSecondary
                }
                .frame(width: 54, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 18))
            } else if let preview = pack.stickers.first, let url = URL(string: preview.mxcUrl) {
                LoadableImage(url: url, mediaProvider: mediaProvider) {
                    Color.compound.bgSubtleSecondary
                }
                .frame(width: 54, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 18))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(pack.name)
                    .font(.compound.headingSMSemibold)
                Text(pack.kind == .emoji ? "Эмодзи" : "Стикеры")
                    .font(.compound.bodySM)
                    .foregroundColor(.compound.textSecondary)
            }
            Spacer()
        }
        .padding(16)
        .background(Color.compound.bgSubtleSecondary, in: RoundedRectangle(cornerRadius: 20))
    }

    @ViewBuilder
    private func stickerGrid(_ stickers: [SetkaSticker]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
            ForEach(stickers, id: \.id) { sticker in
                if let url = URL(string: sticker.mxcUrl) {
                    LoadableImage(url: url, mediaProvider: mediaProvider) {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.compound.bgSubtleSecondary)
                    }
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    private func apply() async {
        guard !model.isOwnSharedPack else { return }
        guard model.isPlusActive || SetkaAppServices.shared.isPlusActive else {
            model.dismiss()
            onOpenPlus()
            return
        }
        if await model.apply(isPlusActive: true) {
            onImported()
            model.dismiss()
        }
    }
}
