//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

enum SetkaTabToolbar {
    @ToolbarContentBuilder
    static func content(userAvatarURL: URL?,
                        userDisplayName: String?,
                        userID: String,
                        requiresExtraAccountSetup: Bool,
                        mediaProvider: MediaProviderProtocol?,
                        onShowSettings: @escaping () -> Void,
                        onShowSetkaPlus: @escaping () -> Void,
                        onStartChat: @escaping () -> Void) -> some ToolbarContent {
        ToolbarItem(placement: .navigationBarLeading) {
            SetkaSettingsAvatarButton(isBadged: requiresExtraAccountSetup, action: onShowSettings) {
                LoadableAvatarImage(url: userAvatarURL,
                                    name: userDisplayName,
                                    contentID: userID,
                                    avatarSize: .user(on: .chats),
                                    mediaProvider: mediaProvider)
            }
        }

        ToolbarItem(placement: .primaryAction) {
            Menu {
                MatrixUserShareLink(userID: userID) {
                    Label(L10n.actionInvitePeopleToApp(InfoPlistReader.main.bundleDisplayName),
                          systemImage: "person.badge.plus")
                }

                Button(action: onShowSetkaPlus) {
                    Label("Сетка Плюс", systemImage: "star.circle")
                }

                if #available(iOS 26, *) {
                    StartChatToolbarButton(action: onStartChat)
                } else {
                    Button(action: onStartChat) {
                        Label(L10n.actionStartChat, systemImage: "plus")
                    }
                    .accessibilityIdentifier(A11yIdentifiers.homeScreen.startChat)
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
            }
        }
    }
}

/// Mirrors the iOS 26 start-chat control from `HomeScreen`.
@available(iOS 26, *)
private struct StartChatToolbarButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(L10n.actionStartChat, systemImage: "plus")
        }
        .accessibilityIdentifier(A11yIdentifiers.homeScreen.startChat)
    }
}
