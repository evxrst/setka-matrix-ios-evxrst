//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import PhotosUI
import SwiftUI

/// Lightweight in-room sticker pack editor reusing Setka pack APIs.
struct SetkaInlinePackEditorView: View {
    let setkaAPIService: SetkaAPIServiceProtocol
    var isPlusActive: Bool
    var mediaProvider: MediaProviderProtocol?
    let onUpdated: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var packs: [SetkaStickerPack] = []
    @State private var selectedKind: SetkaPackKind = .sticker
    @State private var selectedPackID: String?
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var processingMessage: String?
    @State private var pickerItem: PhotosPickerItem?
    @State private var coverPickerItem: PhotosPickerItem?
    @State private var showImagePicker = false
    @State private var showCoverImagePicker = false
    @State private var error: String?
    @State private var sharePayload: SetkaPackSharePayload?
    @State private var packPendingDelete: SetkaStickerPack?
    @State private var isUploadingSticker = false
    @State private var showUploadSuccess = false
    @State private var showRenameAlert = false
    @State private var renameDraft = ""
    private let readonlyPackError = "Чужой стикерпак нельзя изменять"

    private var filteredPacks: [SetkaStickerPack] {
        packs.filter { $0.kind == selectedKind }
    }

    private var selectedPack: SetkaStickerPack? {
        filteredPacks.first { $0.id == selectedPackID }
    }

    private var selectedPackIsEditable: Bool {
        selectedPack?.isEditableByCurrentUser ?? false
    }

    private var overlayMessage: String? {
        if let processingMessage {
            return processingMessage
        }
        if isUploadingSticker {
            return "Загрузка медиа…"
        }
        if isSaving {
            return "Сохранение…"
        }
        return nil
    }

    var body: some View {
        ElementNavigationStack {
            Group {
                if !isPlusActive {
                    plusLockedState
                } else if isLoading {
                    SetkaLoadingView(message: "Загрузка паков…")
                } else if filteredPacks.isEmpty, !isSaving {
                    emptyPacksState
                } else {
                    editorScrollContent
                }
            }
            .setkaLoadingOverlay(overlayMessage != nil, message: overlayMessage)
            .background(Color.compound.bgCanvasDefault.ignoresSafeArea())
            .navigationTitle("Редактор паков")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .sheet(item: $sharePayload) { payload in
                AppActivityView(activityItems: [payload.url])
            }
            .onChange(of: pickerItem) { _, item in
                guard let item, let pack = selectedPack else { return }
                Task { await prepareStickerUpload(from: item, to: pack) }
            }
            .onChange(of: coverPickerItem) { _, item in
                guard let item, let pack = selectedPack else { return }
                Task { await prepareCoverUpload(from: item, to: pack) }
            }
            .task { await loadPacks() }
            .alert("Ошибка", isPresented: .constant(error != nil)) {
                Button(L10n.actionOk) { error = nil }
            } message: {
                Text(error ?? "")
            }
            .alert("Удалить пак?", isPresented: Binding(get: { packPendingDelete != nil }, set: { isPresented in
                if !isPresented { packPendingDelete = nil }
            })) {
                Button("Удалить", role: .destructive) {
                    if let packPendingDelete {
                        Task { await deletePack(packPendingDelete) }
                    }
                    packPendingDelete = nil
                }
                Button("Отмена", role: .cancel) {
                    packPendingDelete = nil
                }
            } message: {
                Text("Вы уверены, что хотите удалить выбранный пак?")
            }
            .alert("Название пака", isPresented: $showRenameAlert) {
                TextField("Название", text: $renameDraft)
                Button("Сохранить") {
                    Task { await renameSelectedPack() }
                }
                .disabled(renameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Отмена", role: .cancel) { }
            } message: {
                Text("Введите новое название для пака")
            }
            .photosPicker(isPresented: $showImagePicker, selection: $pickerItem, matching: .images)
            .photosPicker(isPresented: $showCoverImagePicker, selection: $coverPickerItem, matching: .images)
        }
    }

    // MARK: - Layout

    private var editorScrollContent: some View {
        ScrollView {
            VStack(spacing: 20) {
                kindPicker
                packSwitcher
                if let pack = selectedPack {
                    packHeroCard(pack)
                    requirementsBanner
                    stickersSection(pack)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
    }

    private var kindPicker: some View {
        Picker("Тип пака", selection: $selectedKind) {
            Text("Стикеры").tag(SetkaPackKind.sticker)
            Text("Эмодзи").tag(SetkaPackKind.emoji)
        }
        .pickerStyle(.segmented)
        .onChange(of: selectedKind) { _, _ in
            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                selectedPackID = filteredPacks.first?.id
            }
        }
    }

    private var packSwitcher: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(selectedKind == .emoji ? "Паки эмодзи" : "Стикер-паки")
                .font(.compound.bodySMSemibold)
                .foregroundStyle(.compound.textSecondary)
                .padding(.horizontal, 4)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(filteredPacks) { pack in
                        packChip(pack)
                    }

                    Button {
                        Task { await createPack() }
                    } label: {
                        VStack(spacing: 8) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(Color.compound.borderInteractiveSecondary, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                                    .frame(width: 64, height: 64)
                                Image(systemName: "plus")
                                    .font(.system(size: 20, weight: .semibold))
                                    .foregroundStyle(.compound.iconAccentPrimary)
                            }
                            Text("Создать")
                                .font(.compound.bodyXSSemibold)
                                .foregroundStyle(.compound.textSecondary)
                                .lineLimit(1)
                        }
                        .frame(width: 76)
                    }
                    .buttonStyle(.plain)
                    .disabled(!isPlusActive || isSaving)
                    .accessibilityLabel(selectedKind == .emoji ? "Создать пак эмодзи" : "Создать стикер-пак")
                }
                .padding(.horizontal, 2)
            }
        }
    }

    private func packChip(_ pack: SetkaStickerPack) -> some View {
        let isSelected = pack.id == selectedPackID
        return Button {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                selectedPackID = pack.id
            }
        } label: {
            VStack(spacing: 8) {
                packPreviewImage(for: pack, size: 64)
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(isSelected ? Color.compound.borderInteractivePrimary : Color.clear, lineWidth: 2)
                    }
                Text(pack.name)
                    .font(.compound.bodyXSSemibold)
                    .foregroundStyle(isSelected ? .compound.textPrimary : .compound.textSecondary)
                    .lineLimit(1)
            }
            .frame(width: 76)
            .opacity(isSelected ? 1 : 0.72)
        }
        .buttonStyle(.plain)
    }

    private func packHeroCard(_ pack: SetkaStickerPack) -> some View {
        VStack(spacing: 16) {
            HStack(alignment: .center, spacing: 14) {
                Button {
                    guard selectedPackIsEditable else { return }
                    guard !showCoverImagePicker else { return }
                    showCoverImagePicker = true
                } label: {
                    ZStack(alignment: .bottomTrailing) {
                        packPreviewImage(for: pack, size: 88)
                        Image(systemName: "camera.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(6)
                            .background(Circle().fill(Color.compound.bgActionPrimaryRest))
                            .offset(x: 4, y: 4)
                    }
                }
                .buttonStyle(.plain)
                .disabled(isSaving || !selectedPackIsEditable)
                .accessibilityLabel("Загрузить фотокарточку")

                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        guard selectedPackIsEditable else { return }
                        renameDraft = pack.name
                        showRenameAlert = true
                    } label: {
                        HStack(spacing: 6) {
                            Text(pack.name)
                                .font(.compound.headingMDBold)
                                .foregroundStyle(.compound.textPrimary)
                                .multilineTextAlignment(.leading)
                            Image(systemName: "pencil")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.compound.iconSecondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(isSaving || !selectedPackIsEditable)
                    .accessibilityLabel("Изменить название пака")

                    Text("\(pack.stickers.count) шт. · \(pack.kind == .emoji ? "Эмодзи" : "Стикеры")")
                        .font(.compound.bodySM)
                        .foregroundStyle(.compound.textSecondary)
                }

                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                actionChip(title: "Поделиться паком", systemImage: "square.and.arrow.up") {
                    Task { await sharePack(pack) }
                }
                actionChip(title: "Загрузить фотокарточку", systemImage: "photo") {
                    guard selectedPackIsEditable else { return }
                    guard !showCoverImagePicker else { return }
                    showCoverImagePicker = true
                }
                actionChip(title: "Удалить пак", systemImage: "trash", destructive: true) {
                    guard selectedPackIsEditable else { return }
                    packPendingDelete = pack
                }
            }
            .opacity(selectedPackIsEditable ? 1 : 0.75)

            if !selectedPackIsEditable {
                Text("Этот пак импортирован от другого пользователя и доступен только для просмотра")
                    .font(.compound.bodyXS)
                    .foregroundStyle(.compound.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.compound.bgSubtleSecondary.opacity(0.65))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.compound.borderInteractiveSecondary.opacity(0.35), lineWidth: 1)
        }
    }

    private func actionChip(title: String,
                            systemImage: String,
                            destructive: Bool = false,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 16, weight: .semibold))
                Text(title)
                    .font(.compound.bodyXS)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(destructive ? Color.compound.textCriticalPrimary : Color.compound.textPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .padding(.horizontal, 6)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(destructive ? Color.compound.bgCriticalSubtle : Color.compound.bgCanvasDefault.opacity(0.55))
            }
        }
        .buttonStyle(.plain)
        .disabled(!isPlusActive || isSaving)
        .accessibilityLabel(title)
    }

    private var requirementsBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.compound.iconAccentPrimary)
                .padding(.top, 1)

            Text(SetkaPackMediaRequirements.uploadHint)
                .font(.compound.bodySM)
                .foregroundStyle(.compound.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.compound.bgSubtlePrimary.opacity(0.45))
        }
    }

    private func stickersSection(_ pack: SetkaStickerPack) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(pack.kind == .emoji ? "Эмодзи" : "Стикеры")
                    .font(.compound.bodyLGSemibold)
                Spacer()
                Text("\(pack.stickers.count)")
                    .font(.compound.bodySMSemibold)
                    .foregroundStyle(.compound.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.compound.bgSubtleSecondary))
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                Button {
                    guard selectedPackIsEditable else { return }
                    guard !showImagePicker else { return }
                    showImagePicker = true
                } label: {
                    uploadTile(kind: pack.kind, isUploading: isUploadingSticker, showSuccess: showUploadSuccess)
                }
                .buttonStyle(.plain)
                .disabled(isUploadingSticker || isSaving || !selectedPackIsEditable)

                ForEach(pack.stickers) { sticker in
                    if let url = URL(string: sticker.mxcUrl) {
                        LoadableImage(url: url, mediaProvider: mediaProvider) {
                            Color.compound.bgSubtleSecondary
                        }
                        .aspectRatio(1, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .contextMenu {
                            if selectedPackIsEditable {
                                Button("Удалить", role: .destructive) {
                                    Task { await deleteSticker(sticker, from: pack) }
                                }
                            }
                        }
                    }
                }
            }
            .padding(14)
            .background {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.compound.bgSubtleSecondary.opacity(0.55))
            }
        }
    }

    private var emptyPacksState: some View {
        VStack(spacing: 18) {
            kindPicker
                .padding(.horizontal, 16)
                .padding(.top, 12)

            Spacer()
            Image(systemName: selectedKind == .emoji ? "face.smiling" : "square.stack.3d.up")
                .font(.system(size: 44, weight: .medium))
                .foregroundStyle(.compound.iconSecondary)
            Text(selectedKind == .emoji ? "Пока нет паков эмодзи" : "Пока нет стикер-паков")
                .font(.compound.headingSMSemibold)
            Text(selectedKind == .emoji
                ? "Создайте пак, чтобы добавлять свои кастомные эмодзи в чат."
                : "Создайте стикер-пак, чтобы добавлять свои стикеры в чат.")
                .font(.compound.bodyMD)
                .foregroundStyle(.compound.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button {
                Task { await createPack() }
            } label: {
                Text(selectedKind == .emoji ? "Создать пак эмодзи" : "Создать стикер-пак")
                    .font(.compound.bodyLGSemibold)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.compound(.primary))
            .padding(.horizontal, 40)
            .disabled(isSaving)
            Spacer()
        }
    }

    private var plusLockedState: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "lock.fill")
                .font(.system(size: 36, weight: .semibold))
                .foregroundStyle(.compound.iconSecondary)
            Text("Редактор паков доступен с подпиской Сетка Плюс")
                .font(.compound.bodyLG)
                .foregroundStyle(.compound.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            Spacer()
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(L10n.actionDone) { dismiss() }
        }
        ToolbarItem(placement: .primaryAction) {
            if isSaving || isUploadingSticker {
                ProgressView()
                    .tint(.compound.iconAccentPrimary)
            } else {
                Button {
                    guard selectedPackIsEditable else { return }
                    guard !showImagePicker else { return }
                    showImagePicker = true
                } label: {
                    Image(systemName: "plus")
                }
                .disabled(selectedPack == nil || !isPlusActive || !selectedPackIsEditable)
                .accessibilityLabel(selectedPack?.kind == .emoji ? "Добавить эмодзи" : "Добавить стикер")
            }
        }
    }

    // MARK: - Actions

    private func loadPacks() async {
        if packs.isEmpty {
            isLoading = true
        } else {
            processingMessage = "Обновление…"
        }
        if case .success(let loaded) = await setkaAPIService.getStickerPacks() {
            packs = loaded
            if selectedPackID == nil || !filteredPacks.contains(where: { $0.id == selectedPackID }) {
                selectedPackID = filteredPacks.first?.id
            }
        }
        isLoading = false
        if processingMessage == "Обновление…" {
            processingMessage = nil
        }
    }

    private func createPack() async {
        guard isPlusActive else { return }
        processingMessage = selectedKind == .emoji ? "Создание пака эмодзи…" : "Создание стикер-пака…"
        isSaving = true
        let defaultName = selectedKind == .emoji ? "Новый пак эмодзи" : "Новый пак"
        switch await setkaAPIService.createStickerPack(name: defaultName, kind: selectedKind) {
        case .success(let pack):
            packs.insert(pack, at: 0)
            selectedPackID = pack.id
            onUpdated()
        case .failure(let createError):
            error = createError.localizedDescription
        }
        isSaving = false
        processingMessage = nil
    }

    private func renameSelectedPack() async {
        guard var pack = selectedPack else { return }
        guard pack.isEditableByCurrentUser else {
            error = readonlyPackError
            return
        }
        let trimmed = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != pack.name else { return }
        pack.name = trimmed
        processingMessage = "Сохранение…"
        _ = await save(pack)
        processingMessage = nil
    }

    private func sharePack(_ pack: SetkaStickerPack) async {
        processingMessage = "Подготовка ссылки…"
        isSaving = true
        if case .success(let url) = await setkaAPIService.shareStickerPack(packID: pack.id) {
            sharePayload = .init(title: pack.name, url: url)
        }
        isSaving = false
        processingMessage = nil
    }

    private func deletePack(_ pack: SetkaStickerPack) async {
        guard pack.isEditableByCurrentUser else {
            error = readonlyPackError
            return
        }
        processingMessage = "Удаление пака…"
        isSaving = true
        if case .success = await setkaAPIService.deleteStickerPack(packID: pack.id) {
            packs.removeAll { $0.id == pack.id }
            selectedPackID = filteredPacks.first?.id
            sharePayload = nil
            onUpdated()
        }
        isSaving = false
        processingMessage = nil
    }

    private func prepareStickerUpload(from item: PhotosPickerItem, to pack: SetkaStickerPack) async {
        guard isPlusActive else { return }
        guard pack.isEditableByCurrentUser else {
            error = readonlyPackError
            return
        }
        guard let data = try? await item.loadTransferable(type: Data.self) else { return }
        let mimeType = item.supportedContentTypes.first?.preferredMIMEType?.lowercased() ?? "image/png"
        let baseName = pack.kind == .emoji ? "emoji" : "sticker"
        let stickerResult = SetkaPackMediaRequirements.makeSticker(data: data,
                                                                   mimeType: mimeType,
                                                                   kind: pack.kind,
                                                                   baseName: baseName)
        guard case .success(let preparedSticker) = stickerResult else {
            if case .failure(let validationError) = stickerResult {
                error = validationError.localizedDescription
            }
            pickerItem = nil
            return
        }
        await addSticker(.init(packID: pack.id,
                               data: data,
                               mimeType: mimeType,
                               preparedSticker: preparedSticker))
        await MainActor.run { pickerItem = nil }
    }

    private func prepareCoverUpload(from item: PhotosPickerItem, to pack: SetkaStickerPack) async {
        guard isPlusActive else { return }
        guard pack.isEditableByCurrentUser else {
            error = readonlyPackError
            return
        }
        guard let data = try? await item.loadTransferable(type: Data.self) else { return }

        let mimeType = item.supportedContentTypes.first?.preferredMIMEType?.lowercased() ?? "image/png"
        guard mimeType.hasPrefix("image/") else {
            error = SetkaPackMediaValidationError.invalidMediaType.localizedDescription
            await MainActor.run { coverPickerItem = nil }
            return
        }

        isSaving = true
        processingMessage = processingMessage ?? "Загрузка обложки…"
        let filename = "pack_cover_\(pack.id).\(mimeType.components(separatedBy: "/").last ?? "png")"
        switch await setkaAPIService.uploadMedia(data: data, mimeType: mimeType, filename: filename) {
        case .success(let mxcURL):
            var updatedPack = pack
            updatedPack.iconMxcUrl = mxcURL
            _ = await save(updatedPack)
        case .failure(let uploadError):
            error = uploadError.localizedDescription
        }
        isSaving = false
        processingMessage = nil
        await MainActor.run { coverPickerItem = nil }
    }

    private func addSticker(_ pending: InlinePendingUploadPreview) async {
        isUploadingSticker = true
        isSaving = true
        let preparedSticker = pending.preparedSticker
        let filename = SetkaPackMediaRequirements.uploadFilename(from: preparedSticker.name,
                                                                 mimeType: preparedSticker.mimeType ?? pending.mimeType)
        switch await setkaAPIService.uploadMedia(data: pending.data,
                                                 mimeType: preparedSticker.mimeType ?? pending.mimeType,
                                                 filename: filename) {
        case .success(let mxc):
            guard let pack = packs.first(where: { $0.id == pending.packID }) else {
                isSaving = false
                isUploadingSticker = false
                error = "Не удалось найти пак для сохранения"
                return
            }
            var updated = pack
            updated.stickers.append(SetkaSticker(id: preparedSticker.id,
                                                 name: preparedSticker.name,
                                                 mxcUrl: mxc,
                                                 mimeType: preparedSticker.mimeType,
                                                 width: preparedSticker.width,
                                                 height: preparedSticker.height,
                                                 size: preparedSticker.size,
                                                 emoji: preparedSticker.emoji))
            let didSave = await save(updated)
            if didSave {
                await MainActor.run {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
                        showUploadSuccess = true
                    }
                }
                Task {
                    try? await Task.sleep(for: .seconds(1.1))
                    await MainActor.run {
                        withAnimation(.easeOut(duration: 0.2)) {
                            showUploadSuccess = false
                        }
                    }
                }
            }
        case .failure(let uploadError):
            error = uploadError.localizedDescription
        }

        isSaving = false
        isUploadingSticker = false
    }

    private func deleteSticker(_ sticker: SetkaSticker, from pack: SetkaStickerPack) async {
        guard pack.isEditableByCurrentUser else {
            error = readonlyPackError
            return
        }
        processingMessage = "Удаление…"
        var updated = pack
        updated.stickers.removeAll { $0.id == sticker.id }
        await save(updated)
        processingMessage = nil
    }

    private func save(_ pack: SetkaStickerPack) async -> Bool {
        guard pack.isEditableByCurrentUser else {
            error = readonlyPackError
            return false
        }
        isSaving = true
        switch await setkaAPIService.saveStickerPack(pack) {
        case .success(let saved):
            var resolved = saved
            if resolved.iconMxcUrl?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true,
               let icon = pack.iconMxcUrl,
               !icon.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                resolved.iconMxcUrl = icon
            }
            if let index = packs.firstIndex(where: { $0.id == resolved.id }) {
                packs[index] = resolved
            }
            onUpdated()
            isSaving = false
            return true
        case .failure(let saveError):
            error = saveError.localizedDescription
        }
        isSaving = false
        return false
    }

    // MARK: - Pieces

    private func uploadTile(kind: SetkaPackKind, isUploading: Bool, showSuccess: Bool) -> some View {
        VStack(spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.compound.borderInteractiveSecondary, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.compound.bgCanvasDefault.opacity(0.45)))
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.compound.iconAccentPrimary)

                if isUploading {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.compound.bgCanvasDefault.opacity(0.7))
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(.compound.iconAccentPrimary)
                }

                if showSuccess, !isUploading {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.compound.bgCanvasDefault.opacity(0.64))
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundColor(.green)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .aspectRatio(1, contentMode: .fit)
            Text(kind == .emoji ? "Эмодзи" : "Стикер")
                .font(.compound.bodyXS)
                .foregroundColor(.compound.textSecondary)
                .lineLimit(1)
        }
    }

    private func packPreviewImage(for pack: SetkaStickerPack, size: CGFloat) -> some View {
        Group {
            if let iconMxcUrl = pack.iconMxcUrl, let url = URL(string: iconMxcUrl) {
                LoadableImage(url: url, mediaProvider: mediaProvider) {
                    Color.compound.bgSubtleSecondary
                }
            } else if let first = pack.stickers.first, let url = URL(string: first.mxcUrl) {
                LoadableImage(url: url, mediaProvider: mediaProvider) {
                    Color.compound.bgSubtleSecondary
                }
            } else {
                ZStack {
                    Color.compound.bgSubtleSecondary
                    Image(systemName: "face.smiling")
                        .font(.system(size: size * 0.28, weight: .medium))
                        .foregroundStyle(.compound.iconSecondary)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size > 70 ? 20 : 16, style: .continuous))
    }
}

private struct InlinePendingUploadPreview: Identifiable {
    let id = UUID()
    let packID: String
    let data: Data
    let mimeType: String
    let preparedSticker: SetkaSticker
}
