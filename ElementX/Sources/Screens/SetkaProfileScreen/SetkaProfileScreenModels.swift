//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum SetkaProfileEmojiTarget: Hashable {
    case badge
    case status
}

enum SetkaProfileScreenViewModelAction {
    case dismiss
}

enum SetkaProfileScreenViewAction {
    case refresh
    case edit
    case saveProfile
    case setBadgeEmoji(String?)
    case setStatusEmoji(String?)
    case clearBadgeEmoji
    case clearStatusEmoji
    case setBackgroundImage(data: Data, mimeType: String)
    case setAvatarImage(data: Data, mimeType: String)
    case clearAvatar
    case clearBackground
    case openEmojiPicker(SetkaProfileEmojiTarget)
    case closeEmojiPicker
    case dismiss
}

struct SetkaProfileScreenViewState: BindableState {
    let userID: String
    let isOwnUser: Bool

    var isLoading = true
    var isSaving = false
    var isPlusActive = false
    var canEditAvatar = false
    var canEditDisplayName = false
    var profile: SetkaProfile?
    var displayName: String?
    var avatarURL: URL?
    var emojiPacks: [SetkaStickerPack] = []
    var presenceText: String?
    var error: String?

    var bindings: SetkaProfileScreenViewStateBindings
}

struct SetkaProfileScreenViewStateBindings {
    var alertInfo: AlertInfo<SetkaProfileScreenAlertType>?
    /// Pushed on the same navigation stack as «Мой профиль» (not a sheet).
    var isEditingProfile = false
    var showPlusPromo = false
    var showEmojiPickerFor: SetkaProfileEmojiTarget?
    var editBio = ""
    var editDisplayName = ""
    var editColorHex = ""
    var editBadgeEmojiMxc: String?
    var editStatusEmojiMxc: String?
    var editBackgroundMxc: String?
    var pendingBackgroundData: Data?
    var pendingBackgroundMimeType: String?
    var pendingAvatarData: Data?
    var pendingAvatarMimeType: String?
    var removeAvatar = false
}

enum SetkaProfileScreenAlertType: Hashable {
    case error
    case plusRequired
}
