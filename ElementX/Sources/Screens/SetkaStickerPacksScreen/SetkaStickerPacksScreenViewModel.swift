//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation

final class SetkaStickerPacksScreenViewModel: StateStoreViewModel<SetkaStickerPacksScreenViewState, SetkaStickerPacksScreenViewAction>, SetkaStickerPacksScreenViewModelProtocol {
    private let setkaAPIService: SetkaAPIServiceProtocol
    private let readonlyPackError = "Чужой стикерпак нельзя изменять"

    private let actionsSubject = PassthroughSubject<SetkaStickerPacksScreenViewModelAction, Never>()
    var actions: AnyPublisher<SetkaStickerPacksScreenViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }

    init(setkaAPIService: SetkaAPIServiceProtocol) {
        self.setkaAPIService = setkaAPIService
        super.init(initialViewState: SetkaStickerPacksScreenViewState(bindings: .init()))
        Task { await loadPacks() }
    }

    override func process(viewAction: SetkaStickerPacksScreenViewAction) {
        switch viewAction {
        case .refresh:
            Task { await loadPacks() }
        case .createPack(let name, let kind):
            Task { await createPack(name: name, kind: kind) }
        case .deletePack(let pack):
            Task { await deletePack(pack) }
        case .sharePack(let pack):
            Task { await sharePack(pack) }
        case .importPack(let token):
            Task { await importPack(token: token) }
        case .sendSticker(let sticker, let roomID):
            Task { await sendSticker(sticker: sticker, roomID: roomID) }
        case .openEditor(let pack):
            state.editorPack = pack
            state.bindings.showEditorSheet = true
        case .renamePack(let packID, let name):
            Task { await renamePack(packID: packID, name: name) }
        case .addSticker(let packID, let data, let mimeType):
            Task { await addSticker(packID: packID, data: data, mimeType: mimeType) }
        case .setPackCover(let packID, let data, let mimeType):
            Task { await setPackCover(packID: packID, data: data, mimeType: mimeType) }
        case .deleteSticker(let packID, let stickerID):
            Task { await deleteSticker(packID: packID, stickerID: stickerID) }
        case .dismiss:
            actionsSubject.send(.dismiss)
        }
    }

    private func addSticker(packID: String, data: Data, mimeType: String) async {
        guard await ensureSetkaPlusForPackManagement() else { return }
        guard let pack = editablePack(for: packID) else { return }
        let baseName = pack.kind == .emoji ? "emoji" : "sticker"
        let stickerResult = SetkaPackMediaRequirements.makeSticker(data: data,
                                                                   mimeType: mimeType,
                                                                   kind: pack.kind,
                                                                   baseName: baseName)
        guard case .success(let preparedSticker) = stickerResult else {
            if case .failure(let error) = stickerResult {
                state.error = error.localizedDescription
            }
            return
        }

        state.isUploading = true
        state.error = nil

        let filename = SetkaPackMediaRequirements.uploadFilename(from: preparedSticker.name,
                                                                 mimeType: preparedSticker.mimeType ?? mimeType)
        let uploadResult = await setkaAPIService.uploadMedia(data: data,
                                                             mimeType: preparedSticker.mimeType ?? mimeType,
                                                             filename: filename)
        switch uploadResult {
        case .success(let mxcURL):
            let sticker = SetkaSticker(id: preparedSticker.id,
                                       name: preparedSticker.name,
                                       mxcUrl: mxcURL,
                                       mimeType: preparedSticker.mimeType,
                                       width: preparedSticker.width,
                                       height: preparedSticker.height,
                                       size: preparedSticker.size,
                                       emoji: preparedSticker.emoji)
            var updatedPack = pack
            updatedPack.stickers.append(sticker)
            await save(updatedPack)
        case .failure(let error):
            state.error = error.localizedDescription
        }

        state.isUploading = false
    }

    private func deleteSticker(packID: String, stickerID: String) async {
        guard await ensureSetkaPlusForPackManagement() else { return }
        guard let pack = editablePack(for: packID) else { return }
        beginProcessing("Удаление…")
        defer { endProcessing() }
        var updatedPack = pack
        updatedPack.stickers.removeAll { $0.id == stickerID }
        await save(updatedPack)
    }
    
    private func setPackCover(packID: String, data: Data, mimeType: String) async {
        guard await ensureSetkaPlusForPackManagement() else { return }
        guard let pack = editablePack(for: packID) else { return }
        guard mimeType.lowercased().hasPrefix("image/") else {
            state.error = SetkaPackMediaValidationError.invalidMediaType.localizedDescription
            return
        }
        
        state.isUploading = true
        state.error = nil
        
        let filename = "pack_cover_\(pack.id).\(mimeType.components(separatedBy: "/").last ?? "png")"
        let uploadResult = await setkaAPIService.uploadMedia(data: data, mimeType: mimeType, filename: filename)
        switch uploadResult {
        case .success(let mxcURL):
            var updatedPack = pack
            updatedPack.iconMxcUrl = mxcURL
            await save(updatedPack)
        case .failure(let error):
            state.error = error.localizedDescription
        }
        
        state.isUploading = false
    }

    private func save(_ pack: SetkaStickerPack) async {
        let result = await setkaAPIService.saveStickerPack(pack)
        switch result {
        case .success(let savedPack):
            var resolvedPack = savedPack
            if resolvedPack.iconMxcUrl?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true,
               let icon = pack.iconMxcUrl,
               !icon.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                resolvedPack.iconMxcUrl = icon
            }
            state.editorPack = resolvedPack
            await loadPacks(isUserRefresh: false)
        case .failure(let error):
            state.error = error.localizedDescription
        }
    }

    private func loadPacks(isUserRefresh: Bool = true) async {
        let isInitial = state.packs.isEmpty
        if isInitial {
            state.isLoading = true
        } else if isUserRefresh, state.processingMessage == nil, !state.isUploading, !state.isCreating {
            beginProcessing("Обновление…")
        }
        state.error = nil
        let result = await setkaAPIService.getStickerPacks()
        switch result {
        case .success(let packs):
            state.packs = packs
            if let editorID = state.editorPack?.id {
                state.editorPack = packs.first(where: { $0.id == editorID })
            }
        case .failure(let error):
            state.error = error.localizedDescription
        }
        state.isLoading = false
        if state.processingMessage == "Обновление…" {
            endProcessing()
        }
    }

    private func createPack(name: String, kind: SetkaPackKind) async {
        guard await ensureSetkaPlusForPackManagement() else { return }
        state.isCreating = true
        let result = await setkaAPIService.createStickerPack(name: name, kind: kind)
        switch result {
        case .success:
            state.bindings.showCreateSheet = false
            state.bindings.newPackName = ""
            await loadPacks(isUserRefresh: false)
        case .failure(let error):
            state.error = error.localizedDescription
        }
        state.isCreating = false
    }

    private func deletePack(_ pack: SetkaStickerPack) async {
        guard await ensureSetkaPlusForPackManagement() else { return }
        guard pack.isEditableByCurrentUser else {
            state.error = readonlyPackError
            return
        }
        beginProcessing("Удаление пака…")
        defer { endProcessing() }
        let result = await setkaAPIService.deleteStickerPack(packID: pack.id)
        switch result {
        case .success:
            if state.editorPack?.id == pack.id {
                state.editorPack = nil
                state.bindings.showEditorSheet = false
            }
            await loadPacks(isUserRefresh: false)
        case .failure(let error):
            state.error = error.localizedDescription
        }
    }

    private func renamePack(packID: String, name: String) async {
        guard await ensureSetkaPlusForPackManagement() else { return }
        guard var pack = editablePack(for: packID) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != pack.name else { return }
        beginProcessing("Сохранение…")
        defer { endProcessing() }
        pack.name = trimmed
        await save(pack)
    }

    private func sharePack(_ pack: SetkaStickerPack) async {
        beginProcessing("Подготовка ссылки…")
        defer { endProcessing() }
        let result = await setkaAPIService.shareStickerPack(packID: pack.id)
        switch result {
        case .success(let url):
            state.bindings.sharePayload = .init(title: pack.name, url: url)
        case .failure(let error):
            state.error = error.localizedDescription
        }
    }

    private func importPack(token: String) async {
        guard await ensureSetkaPlusForPackManagement() else { return }
        beginProcessing("Импорт пака…")
        defer { endProcessing() }
        let result = await setkaAPIService.importSharedPack(token: token)
        switch result {
        case .success:
            state.bindings.showImportSheet = false
            state.bindings.importToken = ""
            await loadPacks(isUserRefresh: false)
        case .failure(let error):
            state.error = error.localizedDescription
        }
    }

    private func sendSticker(sticker: SetkaSticker, roomID: String) async {
        beginProcessing("Отправка…")
        defer { endProcessing() }
        let width = sticker.width ?? 200
        let height = sticker.height ?? 200
        let content: [String: Any] = [
            "body": sticker.name,
            "url": sticker.mxcUrl,
            "info": [
                "mimetype": sticker.mimeType ?? "image/png",
                "w": width,
                "h": height,
                "size": sticker.size ?? 0
            ] as [String: Any]
        ]
        let result = await setkaAPIService.sendSticker(eventType: "m.sticker", content: content, roomID: roomID)
        switch result {
        case .success:
            actionsSubject.send(.stickerSent)
        case .failure(let error):
            state.error = error.localizedDescription
        }
    }
    
    private func ensureSetkaPlusForPackManagement() async -> Bool {
        if SetkaAppServices.shared.plusSubscription == nil {
            _ = await SetkaAppServices.shared.refreshPlusSubscription()
        }
        guard SetkaAppServices.shared.isPlusActive else {
            state.error = "Управление стикерпаками доступно с подпиской Setka Plus"
            return false
        }
        return true
    }

    private func beginProcessing(_ message: String) {
        state.processingMessage = message
    }

    private func endProcessing() {
        state.processingMessage = nil
    }

    private func editablePack(for packID: String) -> SetkaStickerPack? {
        guard let pack = state.packs.first(where: { $0.id == packID }) else { return nil }
        guard pack.isEditableByCurrentUser else {
            state.error = readonlyPackError
            return nil
        }
        return pack
    }
}
