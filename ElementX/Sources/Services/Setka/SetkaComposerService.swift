//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation

/// Loads sticker/emoji packs and Plus subscription state for the room composer.
@MainActor
final class SetkaComposerService: ObservableObject {
    private let apiService: SetkaAPIServiceProtocol

    @Published private(set) var stickerPacks: [SetkaStickerPack] = []
    @Published private(set) var emojiPacks: [SetkaStickerPack] = []
    @Published private(set) var isPlusActive = false
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var recentStickerIDs: [String]

    private static let recentStickersKey = "setka.recentStickerIDs"

    init(apiService: SetkaAPIServiceProtocol) {
        self.apiService = apiService
        recentStickerIDs = UserDefaults.standard.stringArray(forKey: Self.recentStickersKey) ?? []
    }

    func refresh() async {
        isLoading = true
        errorMessage = nil

        async let packsResult = apiService.getStickerPacks()

        switch await packsResult {
        case .success(let packs):
            stickerPacks = packs.filter { $0.kind == .sticker }
            emojiPacks = packs.filter { $0.kind == .emoji }
        case .failure(let error):
            errorMessage = error.localizedDescription
        }

        if let subscription = await SetkaAppServices.shared.refreshPlusSubscription() {
            isPlusActive = subscription.isActive
        } else {
            isPlusActive = SetkaAppServices.shared.isPlusActive
        }

        isLoading = false
    }

    func recordRecentSticker(_ sticker: SetkaSticker) {
        var ids = recentStickerIDs.filter { $0 != sticker.id }
        ids.insert(sticker.id, at: 0)
        recentStickerIDs = Array(ids.prefix(24))
        UserDefaults.standard.set(recentStickerIDs, forKey: Self.recentStickersKey)
    }

    func recentStickers() -> [SetkaSticker] {
        let lookup = Dictionary((stickerPacks + emojiPacks).flatMap(\.stickers).map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        return recentStickerIDs.compactMap { lookup[$0] }
    }

    var allEmojiPacksForPicker: [SetkaStickerPack] {
        emojiPacks
    }
}
