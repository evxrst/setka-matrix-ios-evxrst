//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum EmojiPickerScreenViewModelAction {
    case dismiss
}

struct EmojiPickerScreenViewState: BindableState {
    var categories: [EmojiPickerEmojiCategoryViewData]
    var selectedEmojis: Set<String>
    /// Visible Setka custom emoji (already filtered by the current search query).
    var setkaCustomEmojis: [EmojiPickerEmojiViewData] = []
}

enum EmojiPickerScreenViewAction {
    case search(searchString: String)
    case emojiTapped(emoji: EmojiPickerEmojiViewData)
    case dismiss
}

struct EmojiPickerEmojiCategoryViewData: Identifiable {
    let id: String
    let emojis: [EmojiPickerEmojiViewData]
    
    var name: String {
        switch id {
        case "people":
            return L10n.emojiPickerCategoryPeople
        case "nature":
            return L10n.emojiPickerCategoryNature
        case "foods":
            return L10n.emojiPickerCategoryFoods
        case "activity":
            return L10n.emojiPickerCategoryActivity
        case "places":
            return L10n.emojiPickerCategoryPlaces
        case "objects":
            return L10n.emojiPickerCategoryObjects
        case "symbols":
            return L10n.emojiPickerCategorySymbols
        case "flags":
            return L10n.emojiPickerCategoryFlags
        case EmojiCategory.frequentlyUsedCategoryIdentifier:
            return L10n.commonFrequentlyUsed
        case "setka":
            return "Сетка"
        default:
            MXLog.failure("Missing translation for emoji category with id \(id)")
            return ""
        }
    }
}

struct EmojiPickerEmojiViewData: Identifiable, Equatable {
    var id: String
    /// Reaction key sent to the server (unicode or `mxc://…`).
    let value: String
    /// Optional search / accessibility label (sticker name or `:token:`).
    var searchText: String = ""
    
    var isCustomEmoji: Bool { id.hasPrefix("setka-mxc:") }
}
