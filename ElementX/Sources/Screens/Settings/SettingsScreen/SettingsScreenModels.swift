//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

enum SettingsScreenViewModelAction: Equatable {
    case close
    case linkNewDevice
    case manageAccount(url: URL)
    case analytics
    case appLock
    case reportBug
    case about
    case blockedUsers
    case secureBackup
    case notifications
    case advancedSettings
    case labs
    case developerOptions
    case logout
    case deactivateAccount
    case openSetkaRoom(roomID: String)
}

enum SettingsScreenSecuritySectionMode {
    case none
    case secureBackup
}

struct SettingsScreenViewState: BindableState {
    var deviceID: String?
    var userID: String
    var showLinkNewDeviceButton: Bool
    var accountProfileURL: URL?
    var showAccountDeactivation: Bool
    var userAvatarURL: URL?
    var userDisplayName: String?
    /// Own Setka badge/status emoji shown next to the display name (same as home «Чаты»).
    var statusEmojiMxc: String?
    /// Profile accent colour for the settings card wallpaper (chat-list style).
    var profileColorHex: String?
    /// Profile banner MXC for the settings card wallpaper.
    var profileBackgroundMxc: String?
    var showDeveloperOptions: Bool
    /// Setka Plus unlocks Labs (experimental features).
    var showLabs: Bool
    /// Unicode emoji or `mxc://` custom emoji used by a double tap.
    var quickReaction = "❤️"
    var quickReactionEmojiPacks: [SetkaStickerPack] = []
    
    var securitySectionMode = SettingsScreenSecuritySectionMode.none
    var showSecuritySectionBadge = false
    
    var showBlockedUsers = false
    let showAnalyticsSettings: Bool
    
    let isBugReportServiceEnabled: Bool
    
    let navigationBarVisibility: Visibility
    
    var bindings = SettingsScreenViewStateBindings()
}

struct SettingsScreenViewStateBindings {
    var isPresentingAccountDeactivationConfirmation = false
    var isPresentingMicroPacketRestartAlert = false
    var setkaMicroPacketModeEnabled = false
}

enum SettingsScreenViewAction {
    case close
    case analytics
    case appLock
    case reportBug
    case about
    case blockedUsers
    case secureBackup
    case linkNewDevice
    case manageAccount(url: URL)
    case notifications
    case enableDeveloperOptions
    case developerOptions
    case advancedSettings
    case labs
    case logout
    case deactivateAccount
    case setkaMicroPacketModeChanged(Bool)
    case setQuickReaction(String)
    case loadQuickReactionPacks
}
