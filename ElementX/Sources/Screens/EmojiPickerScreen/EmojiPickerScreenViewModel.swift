//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI

typealias EmojiPickerScreenViewModelType = StateStoreViewModelV2<EmojiPickerScreenViewState, EmojiPickerScreenViewAction>

class EmojiPickerScreenViewModel: EmojiPickerScreenViewModelType, EmojiPickerScreenViewModelProtocol {
    private let itemID: TimelineItemIdentifier
    private let emojiProvider: EmojiProviderProtocol
    private let timelineController: TimelineControllerProtocol
    private let setkaAPIService: SetkaAPIServiceProtocol?

    private var allSetkaCustomEmojis: [EmojiPickerEmojiViewData] = []
    private var currentSearchString = ""

    private var actionsSubject: PassthroughSubject<EmojiPickerScreenViewModelAction, Never> = .init()
    var actions: AnyPublisher<EmojiPickerScreenViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }

    init(itemID: TimelineItemIdentifier,
         selectedEmojis: Set<String>,
         emojiProvider: EmojiProviderProtocol,
         timelineController: TimelineControllerProtocol,
         setkaAPIService: SetkaAPIServiceProtocol? = nil,
         mediaProvider: MediaProviderProtocol? = nil) {
        let initialViewState = EmojiPickerScreenViewState(categories: [], selectedEmojis: selectedEmojis)
        self.itemID = itemID
        self.emojiProvider = emojiProvider
        self.timelineController = timelineController
        self.setkaAPIService = setkaAPIService
        // Must reach Context — custom emoji cells use `context.mediaProvider` via LoadableImage.
        super.init(initialViewState: initialViewState, mediaProvider: mediaProvider)
        loadEmojis()
    }

    override func process(viewAction: EmojiPickerScreenViewAction) {
        switch viewAction {
        case let .search(searchString: searchString):
            currentSearchString = searchString
            Task {
                let categories = await emojiProvider.categories(searchString: searchString)
                state.categories = convert(emojiCategories: categories)
                applyCustomEmojiSearchFilter()
            }
        case let .emojiTapped(emoji: emoji):
            Task { await selectEmoji(emoji) }
        case .dismiss:
            actionsSubject.send(.dismiss)
        }
    }

    private func loadEmojis() {
        Task(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            let categories = await self.emojiProvider.categories(searchString: nil)
            self.state.categories = convert(emojiCategories: categories)
            await loadSetkaCustomEmojis()
        }
    }

    private func loadSetkaCustomEmojis() async {
        guard let setkaAPIService else { return }
        guard case .success(let packs) = await setkaAPIService.getStickerPacks() else { return }

        var seenMXC = Set<String>()
        var emojis: [EmojiPickerEmojiViewData] = []
        for pack in packs where pack.kind == .emoji {
            for sticker in pack.stickers {
                guard seenMXC.insert(sticker.mxcUrl).inserted else { continue }
                let token = SetkaEmojiHelper.inlineEmojiToken(for: sticker)
                emojis.append(EmojiPickerEmojiViewData(id: "setka-mxc:\(sticker.mxcUrl)",
                                                       value: sticker.mxcUrl,
                                                       searchText: "\(sticker.name) \(token) \(pack.name)"))
            }
        }

        allSetkaCustomEmojis = emojis
        applyCustomEmojiSearchFilter()
    }

    private func applyCustomEmojiSearchFilter() {
        let query = currentSearchString.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else {
            state.setkaCustomEmojis = allSetkaCustomEmojis
            return
        }
        state.setkaCustomEmojis = allSetkaCustomEmojis.filter {
            $0.searchText.lowercased().contains(query)
        }
    }

    private func convert(emojiCategories: [EmojiCategory]) -> [EmojiPickerEmojiCategoryViewData] {
        emojiCategories.compactMap { emojiCategory in
            let emojisViewData: [EmojiPickerEmojiViewData] = emojiCategory.emojis.compactMap { emojiItem in
                EmojiPickerEmojiViewData(id: "\(emojiCategory.id)-\(emojiItem.id)", value: emojiItem.unicode)
            }

            return EmojiPickerEmojiCategoryViewData(id: emojiCategory.id, emojis: emojisViewData)
        }
    }

    private func selectEmoji(_ emoji: EmojiPickerEmojiViewData) async {
        MXLog.debug("Selected \(emoji) for \(itemID)")
        if !emoji.isCustomEmoji {
            emojiProvider.markEmojiAsFrequentlyUsed(emoji.value)
        }

        guard case let .event(_, eventOrTransactionID) = itemID else { fatalError("Attempted to react to a virtual item.") }

        actionsSubject.send(.dismiss)

        await timelineController.toggleReaction(emoji.value, to: eventOrTransactionID)
    }
}
