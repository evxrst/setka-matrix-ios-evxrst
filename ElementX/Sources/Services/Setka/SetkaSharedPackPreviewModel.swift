//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

@MainActor
final class SetkaSharedPackPreviewModel: ObservableObject {
    @Published var pack: SetkaStickerPack?
    @Published var isLoading = false
    @Published var isApplying = false
    @Published var isPlusActive = false
    @Published var error: String?
    @Published var isPresented = false

    private(set) var token: String?
    private let setkaAPIService: SetkaAPIServiceProtocol
    private var ownedPacks: [SetkaStickerPack] = []

    init(setkaAPIService: SetkaAPIServiceProtocol) {
        self.setkaAPIService = setkaAPIService
    }

    var installedPackID: String? {
        guard let pack else { return nil }
        return Self.findInstalledSharedPackID(pack: pack, in: ownedPacks)
    }

    var isInstalled: Bool {
        installedPackID != nil
    }
    
    /// True when the resolved pack is already in the user's collection as an owned original
    /// (same pack id), not merely an imported copy matched by content.
    var isOwnSharedPack: Bool {
        guard let pack else { return false }
        return ownedPacks.contains { $0.id == pack.id }
    }

    func present(token: String) {
        self.token = token
        pack = nil
        error = nil
        isPresented = true
        Task { await load() }
    }

    func dismiss() {
        isPresented = false
        token = nil
        pack = nil
        error = nil
    }

    func load() async {
        guard let token else { return }
        isLoading = true
        error = nil

        async let ownedPacksResult = setkaAPIService.getStickerPacks()
        async let resolved = setkaAPIService.resolveSharedPack(token: token)
        async let subscription = setkaAPIService.getSubscription()

        if case .success(let packs) = await ownedPacksResult {
            ownedPacks = packs
        }
        if case .success(let sub) = await subscription {
            isPlusActive = sub?.isActive == true
        }

        switch await resolved {
        case .success(let pack):
            self.pack = pack
        case .failure(let apiError):
            error = apiError.localizedDescription
        }

        isLoading = false
    }

    func apply(isPlusActive: Bool) async -> Bool {
        guard isPlusActive else { return false }
        guard token != nil else { return false }

        if let installedPackID {
            return await removeInstalledPack(id: installedPackID)
        }
        return await importSharedPack()
    }

    static func findInstalledSharedPackID(pack: SetkaStickerPack, in ownedPacks: [SetkaStickerPack]) -> String? {
        // Prefer exact id match. Name+content matching caused own packs opened via share
        // links to look "installed" and offer deletion instead of a normal preview.
        if let exact = ownedPacks.first(where: { $0.id == pack.id }) {
            return exact.id
        }
        return ownedPacks.first { installedPack in
            installedPack.kind == pack.kind &&
                installedPack.name == pack.name &&
                !installedPack.stickers.isEmpty &&
                Set(mxcURLs(from: installedPack.stickers)) == Set(mxcURLs(from: pack.stickers))
        }?.id
    }

    private func importSharedPack() async -> Bool {
        guard let token else { return false }

        isApplying = true
        error = nil

        let result = await setkaAPIService.importSharedPack(token: token)
        switch result {
        case .success(let imported):
            pack = imported
            ownedPacks.removeAll { $0.id == imported.id }
            ownedPacks.append(imported)
            isApplying = false
            return true
        case .failure(let apiError):
            error = apiError.localizedDescription
            isApplying = false
            return false
        }
    }

    private func removeInstalledPack(id: String) async -> Bool {
        isApplying = true
        error = nil

        let result = await setkaAPIService.deleteStickerPack(packID: id)
        switch result {
        case .success:
            ownedPacks.removeAll { $0.id == id }
            isApplying = false
            return true
        case .failure(let apiError):
            error = apiError.localizedDescription
            isApplying = false
            return false
        }
    }

    private static func mxcURLs(from stickers: [SetkaSticker]) -> [String] {
        stickers.map(\.mxcUrl)
    }
}
