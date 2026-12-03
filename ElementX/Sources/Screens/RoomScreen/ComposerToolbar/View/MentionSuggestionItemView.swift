//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct MentionSuggestionItemView: View {
    let mediaProvider: MediaProviderProtocol?
    let item: SuggestionItem
    
    var body: some View {
        if case let .command(command) = item.suggestionType {
            commandRow(command)
        } else {
            mentionRow
        }
    }
    
    private var mentionRow: some View {
        HStack(alignment: .center, spacing: 16) {
            avatar
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(item.displayName)
                    .font(.compound.bodyLG)
                    .foregroundColor(.compound.textPrimary)
                    .lineLimit(1)
                if let subtitle = item.subtitle {
                    Text(subtitle)
                        .font(.compound.bodySM)
                        .foregroundColor(.compound.textSecondary)
                        .lineLimit(1)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
    
    private func commandRow(_ command: SetkaBotCommand) -> some View {
        HStack(alignment: .center, spacing: 10) {
            LoadableAvatarImage(url: command.botAvatarURL,
                                name: command.botDisplayName ?? command.command,
                                contentID: command.botUserID,
                                avatarSize: .user(on: .completionSuggestions),
                                mediaProvider: mediaProvider)
                .accessibilityHidden(true)
            Text(command.slashCommand)
                .font(.compound.bodyLGSemibold)
                .foregroundColor(.compound.textPrimary)
                .lineLimit(1)
                .layoutPriority(1)
            if let description = command.description, !description.isEmpty {
                Text(description)
                    .font(.compound.bodyMD)
                    .foregroundColor(.compound.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(command.description.map { "\(command.slashCommand), \($0)" } ?? command.slashCommand)
    }
    
    @ViewBuilder
    private var avatar: some View {
        switch item.suggestionType {
        case .user(let user):
            LoadableAvatarImage(url: user.avatarURL, name: user.displayName, contentID: user.id, avatarSize: .user(on: .completionSuggestions), mediaProvider: mediaProvider)
        case .allUsers(let avatar):
            RoomAvatarImage(avatar: avatar, avatarSize: .room(on: .completionSuggestions), mediaProvider: mediaProvider)
        case .room(let room):
            RoomAvatarImage(avatar: room.avatar, avatarSize: .room(on: .completionSuggestions), mediaProvider: mediaProvider)
        case .command(let command):
            LoadableAvatarImage(url: command.botAvatarURL,
                                name: command.botDisplayName ?? command.command,
                                contentID: command.botUserID,
                                avatarSize: .user(on: .completionSuggestions),
                                mediaProvider: mediaProvider)
        }
    }
}

struct MentionSuggestionItemView_Previews: PreviewProvider, TestablePreview {
    static let mockMediaProvider = MediaProviderMock(.init())
    
    static var previews: some View {
        MentionSuggestionItemView(mediaProvider: mockMediaProvider, item: .init(suggestionType: .user(.init(id: "test", displayName: "Test", avatarURL: .mockMXCUserAvatar)), range: .init(), rawSuggestionText: ""))
            .previewDisplayName("User")
        MentionSuggestionItemView(mediaProvider: mockMediaProvider, item: .init(suggestionType: .user(.init(id: "test2", displayName: nil, avatarURL: nil)), range: .init(), rawSuggestionText: ""))
            .previewDisplayName("User no display name")
        MentionSuggestionItemView(mediaProvider: mockMediaProvider, item: .init(suggestionType: .allUsers(.room(id: "room", name: "Room", avatarURL: .mockMXCAvatar)), range: .init(), rawSuggestionText: ""))
            .previewDisplayName("All users")
        MentionSuggestionItemView(mediaProvider: mockMediaProvider,
                                  item: .init(suggestionType: .room(.init(id: "room",
                                                                          canonicalAlias: "#room:matrix.org",
                                                                          name: "Room",
                                                                          avatar: .room(id: "room",
                                                                                        name: "Room", avatarURL: .mockMXCAvatar))),
                                              range: .init(),
                                              rawSuggestionText: ""))
            .previewDisplayName("Room")
        MentionSuggestionItemView(mediaProvider: mockMediaProvider,
                                  item: .init(suggestionType: .command(.init(botUserID: "@fenik_bot:matrix.org",
                                                                             botDisplayName: "Fenik",
                                                                             command: "animation",
                                                                             description: "получить случайную анимацию")),
                                              range: .init(),
                                              rawSuggestionText: ""))
            .previewDisplayName("Command")
    }
}
