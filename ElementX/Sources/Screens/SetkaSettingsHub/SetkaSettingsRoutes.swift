//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

enum SetkaSettingsDestination: Hashable {
    case profile
    case plus
    case privacy
    case threePIDs
    case contacts
    case stickerPacks
    case customization
    case storage
}

struct SetkaSettingsDestinationView: View {
    let destination: SetkaSettingsDestination
    let setkaDependencies: SettingsScreenSetkaDependencies
    var mediaProvider: MediaProviderProtocol?

    var body: some View {
        Group {
            switch destination {
            case .profile:
                SetkaProfileScreenView(context: setkaDependencies.profileViewModel.context,
                                       mediaProvider: mediaProvider,
                                       clientProxy: setkaDependencies.clientProxy)
            case .plus:
                SetkaPlusScreenView(context: setkaDependencies.plusViewModel.context)
            case .privacy:
                SetkaPrivacyScreenView(context: setkaDependencies.privacyViewModel.context)
            case .threePIDs:
                SetkaThreePIDSettingsScreenView(context: setkaDependencies.threePIDViewModel.context)
            case .contacts:
                SetkaContactsScreenView(context: setkaDependencies.contactsViewModel.context, mediaProvider: mediaProvider)
            case .stickerPacks:
                SetkaStickerPacksScreenView(context: setkaDependencies.stickerPacksViewModel.context, roomID: nil, mediaProvider: mediaProvider)
            case .customization:
                SetkaCustomizationScreenView(context: setkaDependencies.customizationViewModel.context,
                                             mediaProvider: mediaProvider)
            case .storage:
                SetkaStorageScreenView(context: setkaDependencies.storageViewModel.context)
            }
        }
        .setkaStandardScreenChrome()
    }
}
