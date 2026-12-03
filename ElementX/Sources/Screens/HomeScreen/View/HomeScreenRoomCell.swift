//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Compound
import SwiftUI

struct HomeScreenRoomCell: View {
    @Environment(\.dynamicTypeSize) var dynamicTypeSize
    @Environment(\.redactionReasons) private var redactionReasons
    @Environment(\.setkaCustomization) private var setkaCustomization
    @Environment(\.homeScreenRoomSelectionGate) private var roomSelectionGate
    
    let room: HomeScreenRoom
    var setkaMetadata: SetkaRoomListMetadata?
    var typingMembers: [String] = []
    var knownSetkaEmojisByToken: [String: SetkaSticker] = [:]
    var roomListActivityVisibility: RoomListActivityVisibility = .current
    let isSelected: Bool
    let mediaProvider: MediaProviderProtocol!
    let action: (HomeScreenViewAction) -> Void
    
    private let verticalInsets = 12.0
    private let horizontalInsets = 16.0
    
    var body: some View {
        Button {
            guard roomSelectionGate.isEnabled, let roomID = room.roomID else { return }
            action(.selectRoom(roomIdentifier: roomID))
        } label: {
            HStack(spacing: 16.0) {
                avatar
                
                content
                    .padding(.vertical, verticalInsets)
                    .modifier(RoomListDividerModifier(showsDivider: !usesRoomListBubbles,
                                                      horizontalInsets: horizontalInsets))
            }
            .padding(.horizontal, horizontalInsets)
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(HomeScreenRoomCellButtonStyle(isSelected: isSelected,
                                                   isPinned: room.isPinned,
                                                   isTransparent: usesTransparentRoomList,
                                                   useBubbles: usesRoomListBubbles,
                                                   bubbleOpacity: setkaCustomization.roomListBubbleOpacity,
                                                   bubbleColor: setkaCustomization.roomListBubbleColor,
                                                   profileColorHex: setkaMetadata?.hasListWallpaper == true ? setkaMetadata?.colorHex : nil,
                                                   profileBackgroundMxc: setkaMetadata?.hasListWallpaper == true ? setkaMetadata?.backgroundMxc : nil,
                                                   mediaProvider: mediaProvider))
        .padding(.horizontal, usesRoomListBubbles ? 10 : 0)
        .padding(.vertical, usesRoomListBubbles ? 3 : 0)
        .accessibilityIdentifier(A11yIdentifiers.homeScreen.roomName(room.name))
        .accessibilityHidden(redactionReasons.contains(.placeholder) ? true : false)
    }
    
    private var usesTransparentRoomList: Bool {
        setkaCustomization.transparentRoomList
            && (setkaCustomization.homeBackgroundImageURL != nil || setkaCustomization.homeBackgroundColor != nil)
    }
    
    private var usesRoomListBubbles: Bool {
        usesTransparentRoomList && setkaCustomization.transparentRoomListBubbles
    }
    
    /// Secondary text must stay readable on light wallpapers / transparent list.
    private var secondaryTextColor: Color {
        usesTransparentRoomList ? Color.compound.textPrimary.opacity(0.72) : .compound.textSecondary
    }
    
    private var tertiaryIconColor: Color {
        usesTransparentRoomList ? Color.compound.textPrimary.opacity(0.55) : .compound.iconTertiary
    }
    
    @ViewBuilder @MainActor
    private var avatar: some View {
        if dynamicTypeSize < .accessibility3 {
            RoomAvatarImage(avatar: room.avatar,
                            avatarSize: .room(on: .chats),
                            mediaProvider: mediaProvider)
                .dynamicTypeSize(dynamicTypeSize < .accessibility1 ? dynamicTypeSize : .accessibility1)
                .overlay(alignment: .topTrailing) {
                    // Status emoji sits on the avatar (swapped with badge).
                    if let statusMxc = setkaMetadata?.statusEmojiMxc,
                       let url = URL(string: statusMxc) {
                        LoadableImage(url: url, mediaProvider: mediaProvider) {
                            Color.clear
                        }
                        .frame(width: 16, height: 16)
                        .background(Color.compound.bgCanvasDefault.opacity(0.92), in: Circle())
                        .offset(x: 2, y: -2)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if setkaMetadata?.isOnline == true,
                       room.directUserID.map(SetkaBotIdentity.isBotOrServiceUserID) != true {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 12, height: 12)
                            .overlay(Circle().stroke(Color.compound.bgCanvasDefault, lineWidth: 2))
                            .offset(x: 2, y: 2)
                    }
                }
                .accessibilityHidden(true)
        }
    }
    
    private var content: some View {
        VStack(alignment: .leading, spacing: 2) {
            header
            footer
        }
        // Hide the normal content for Skeletons and overlay centre aligned placeholders.
        .opacity(redactionReasons.contains(.placeholder) ? 0 : 1)
        .overlay {
            if redactionReasons.contains(.placeholder) {
                VStack(alignment: .leading, spacing: 2) {
                    header
                    lastMessage
                }
            }
        }
    }
    
    private var displayName: String {
        setkaMetadata?.contactDisplayName ?? room.name
    }

    @ViewBuilder
    private func roomKindIcon(systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(secondaryTextColor)
            .offset(y: 2)
            .accessibilityHidden(true)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 4) {
            Text(displayName)
                .font(headerFont)
                .foregroundColor(.compound.textPrimary)
                .lineLimit(1)
                .shadow(color: usesTransparentRoomList ? Color.black.opacity(0.18) : .clear, radius: 1, y: 0.5)

            if room.isSetkaChannel {
                roomKindIcon(systemName: "megaphone.fill")
            } else if room.isSpace {
                roomKindIcon(systemName: "square.grid.2x2.fill")
            } else if let userID = room.directUserID, SetkaBotIdentity.isServiceNotifications(userID) {
                roomKindIcon(systemName: "bell.fill")
            } else if let userID = room.directUserID, SetkaBotIdentity.isBotUserID(userID) {
                roomKindIcon(systemName: "cpu")
            } else if !room.isDirect {
                roomKindIcon(systemName: "person.3.fill")
            }

            // Badge emoji next to the nickname (swapped with status).
            if let badgeMxc = setkaMetadata?.badgeEmojiMxc,
               let url = URL(string: badgeMxc) {
                LoadableImage(url: url, mediaProvider: mediaProvider) {
                    Color.clear
                }
                .frame(width: 16, height: 16)
                .offset(y: 2)
            }

            Spacer(minLength: 8)

            if room.isPinned {
                CompoundIcon(\.pinSolid, size: .xSmall, relativeTo: .compound.bodySM)
                    .foregroundStyle(.compound.iconSecondary)
                    .accessibilityLabel(UntranslatedL10n.actionPinChat)
            }

            if let timestamp = room.timestamp {
                Text(timestamp)
                    .font(room.isHighlighted ? .compound.bodySMSemibold : .compound.bodySM)
                    .foregroundColor(room.isHighlighted ? .compound.textActionAccent : secondaryTextColor)
            }
        }
    }
    
    private var headerFont: Font {
        switch roomListActivityVisibility {
        case .current:
            .compound.bodyLGSemibold
        case .show:
            room.hasUnreads ? .compound.bodyLGSemibold : .compound.bodyLG
        case .hide:
            room.isHighlighted ? .compound.bodyLGSemibold : .compound.bodyLG
        }
    }
    
    private var footer: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            ZStack(alignment: .topLeading) {
                // Hidden text with 2 lines to maintain consistent height, scaling with dynamic text.
                Text(" \n ")
                    .lastMessageFormatting(hasFailed: false, secondaryColor: secondaryTextColor)
                    .hidden()
                    .environment(\.redactionReasons, []) // Always maintain consistent height
                
                HStack(alignment: .top, spacing: 4.0) {
                    switch room.lastMessageState {
                    case .sending:
                        CompoundIcon(\.time, size: .small, relativeTo: .compound.bodyMD)
                            .foregroundStyle(tertiaryIconColor)
                            .offset(y: -1)
                            .accessibilityLabel(L10n.commonSending)
                    case .failed:
                        CompoundIcon(\.errorSolid, size: .small, relativeTo: .compound.bodyMD)
                            .foregroundStyle(.compound.iconCriticalPrimary)
                            .offset(y: -1)
                            .accessibilityHidden(true) // The last message contains the error.
                    case .none:
                        EmptyView()
                    }
                    
                    lastMessage
                }
            }
            
            Spacer()
            
            HStack(spacing: 8) {
                if room.badges.callBadgeType == .voice {
                    CompoundIcon(\.voiceCallSolid, size: .xSmall, relativeTo: .compound.bodySM)
                        .accessibilityLabel(L10n.a11yNotificationsOngoingCall)
                }
                
                if room.badges.callBadgeType == .video {
                    CompoundIcon(\.videoCallSolid, size: .xSmall, relativeTo: .compound.bodySM)
                        .accessibilityLabel(L10n.a11yNotificationsOngoingCall)
                }
                
                if room.badges.isMuteShown {
                    CompoundIcon(\.notificationsOffSolid, size: .custom(15), relativeTo: .compound.bodyMD)
                        .accessibilityLabel(L10n.a11yNotificationsMuted)
                }
                
                if room.badges.isMentionShown {
                    mentionIcon
                }
                
                if room.badges.isDotShown {
                    Circle()
                        .frame(width: 12, height: 12)
                        .accessibilityLabel(L10n.a11yNotificationsNewMessages)
                }
            }
            .foregroundColor(room.isHighlighted ? .compound.iconAccentTertiary : .compound.iconQuaternary)
        }
    }
    
    private var mentionIcon: some View {
        CompoundIcon(\.mention, size: .custom(15), relativeTo: .compound.bodyMD)
            .accessibilityLabel(L10n.a11yNotificationsNewMentions)
    }
    
    @ViewBuilder
    private var lastMessage: some View {
        if let typingPreview = SetkaTypingStatus.roomListPreview(members: typingMembers, isDM: room.isDirect) {
            Text(typingPreview)
                .font(lastMessageFont)
                .foregroundColor(secondaryTextColor)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .italic()
        } else if let displayedLastMessage = room.displayedLastMessage {
            let normalizedMessage = normalizedSetkaLastMessage(from: displayedLastMessage)
            if shouldRenderSetkaCustomEmoji(in: normalizedMessage),
               room.lastMessageState != .failed {
                SetkaCustomEmojiBodyView(htmlBody: "",
                                         plainBody: normalizedMessage,
                                         mediaProvider: mediaProvider,
                                         knownEmojisByToken: knownSetkaEmojisByToken,
                                         textFont: lastMessageFont,
                                         textColor: secondaryTextColor,
                                         emojiSize: 16)
                    .frame(maxHeight: 36, alignment: .topLeading)
                    .clipped()
            } else {
                Text(displayedLastMessage)
                    .font(lastMessageFont)
                    .lastMessageFormatting(hasFailed: room.lastMessageState == .failed,
                                           secondaryColor: secondaryTextColor)
            }
        }
    }
    
    private var lastMessageFont: Font {
        switch roomListActivityVisibility {
        case .current:
            .compound.bodyMD
        case .show:
            room.hasUnreads ? .compound.bodyMDSemibold : .compound.bodyMD
        case .hide:
            room.isHighlighted ? .compound.bodyMDSemibold : .compound.bodyMD
        }
    }
    
    private static let imageTokenRegex = try? NSRegularExpression(pattern: #"\[img:\s*(:[A-Za-z0-9_\-]{1,64}:)\]"#)
    
    private func normalizedSetkaLastMessage(from message: AttributedString) -> String {
        let plain = String(message.characters)
        // Runs per row on every render while scrolling, so skip the regex for ordinary messages.
        guard plain.contains("[img:"), let regex = Self.imageTokenRegex else {
            return plain
        }
        
        let nsText = plain as NSString
        let matches = regex.matches(in: plain, range: NSRange(location: 0, length: nsText.length))
        guard !matches.isEmpty else {
            return plain
        }
        
        let mutable = NSMutableString(string: plain)
        for match in matches.reversed() where match.numberOfRanges > 1 {
            let tokenRange = match.range(at: 1)
            guard tokenRange.location != NSNotFound else { continue }
            let token = nsText.substring(with: tokenRange)
            mutable.replaceCharacters(in: match.range, with: token)
        }
        
        return String(mutable)
    }
    
    private func shouldRenderSetkaCustomEmoji(in message: String) -> Bool {
        guard message.count <= 90 else {
            return false
        }
        
        return SetkaCustomEmojiBodyView.canRenderCustomEmoji(htmlBody: nil,
                                                             plainBody: message,
                                                             knownEmojisByToken: knownSetkaEmojisByToken)
    }
}

struct HomeScreenRoomCellButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    
    let isSelected: Bool
    var isPinned = false
    let isTransparent: Bool
    var useBubbles = false
    var bubbleOpacity: CGFloat = 0.82
    var bubbleColor: Color?
    var profileColorHex: String?
    var profileBackgroundMxc: String?
    var mediaProvider: MediaProviderProtocol?
    
    private var showsProfileWallpaper: Bool {
        let hasColor = profileColorHex?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        let hasBackground = profileBackgroundMxc?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        return hasColor || hasBackground
    }
    
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: useBubbles ? 18 : 0, style: .continuous))
            .overlay {
                if useBubbles {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.compound.borderInteractiveSecondary.opacity(0.35), lineWidth: 1)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: useBubbles ? 18 : 0, style: .continuous))
            .animation(isSelected ? .none : .easeOut(duration: 0.1).disabledDuringTests(), value: isSelected)
    }
    
    @ViewBuilder
    private var background: some View {
        ZStack {
            if isSelected {
                Color.compound.bgSubtleSecondary
            } else if isPinned {
                pinnedFill
            } else if useBubbles {
                themedBubbleFill
            } else if isTransparent {
                Color.clear
            } else {
                Color.compound.bgCanvasDefault
            }
            
            if showsProfileWallpaper, !isSelected {
                SetkaRoomListRowWallpaper(colorHex: profileColorHex,
                                          backgroundMxc: profileBackgroundMxc,
                                          mediaProvider: mediaProvider)
            }
        }
    }
    
    private var pinnedFill: Color {
        if useBubbles {
            return Color.compound.bgSubtlePrimary.opacity(colorScheme == .dark ? 0.55 : 0.72)
        }
        if isTransparent {
            return Color.compound.bgSubtlePrimary.opacity(colorScheme == .dark ? 0.35 : 0.48)
        }
        return Color.compound.bgSubtlePrimary.opacity(colorScheme == .dark ? 0.45 : 0.65)
    }
    
    private var themedBubbleFill: Color {
        if let bubbleColor {
            return bubbleColor.opacity(bubbleOpacity)
        }
        switch colorScheme {
        case .dark:
            return Color.black.opacity(min(0.92, max(0.45, bubbleOpacity)))
        default:
            return Color.white.opacity(min(0.94, max(0.55, bubbleOpacity)))
        }
    }
}

private struct RoomListDividerModifier: ViewModifier {
    let showsDivider: Bool
    let horizontalInsets: CGFloat
    
    @ViewBuilder
    func body(content: Content) -> some View {
        if showsDivider {
            content.rowDivider(horizontalInsets: horizontalInsets)
        } else {
            content
        }
    }
}

private extension View {
    @MainActor
    func lastMessageFormatting(hasFailed: Bool, secondaryColor: Color) -> some View {
        foregroundColor(hasFailed ? .compound.textCriticalPrimary : secondaryColor)
            .lineLimit(2)
            .multilineTextAlignment(.leading)
    }
}

// MARK: - Previews

import MatrixRustSDKMocks

struct HomeScreenRoomCell_Previews: PreviewProvider, TestablePreview {
    static let summaryProviderGeneric = RoomSummaryProviderMock(.init(state: .loaded(.mockRooms)))
    static let genericRooms = summaryProviderGeneric.roomListPublisher.value.compactMap(mockRoom)
    
    static let summaryProviderForNotificationsState = RoomSummaryProviderMock(.init(state: .loaded(.mockRoomsWithNotificationsState)))
    static let notificationsStateRooms = summaryProviderForNotificationsState.roomListPublisher.value.compactMap(mockRoom)
    
    static let lastMessageStateRooms = [makeRoom(lastMessageState: .sending), makeRoom(lastMessageState: .failed)]
    
    static var previews: some View {
        VStack(spacing: 0) {
            ForEach(genericRooms) { room in
                HomeScreenRoomCell(room: room, isSelected: false, mediaProvider: MediaProviderMock(.init())) { _ in }
            }
            
            HomeScreenRoomCell(room: .placeholder(), isSelected: false, mediaProvider: MediaProviderMock(.init())) { _ in }
                .redacted(reason: .placeholder)
        }
        .previewDisplayName("Generic")
        
        VStack(spacing: 0) {
            ForEach(notificationsStateRooms) { room in
                HomeScreenRoomCell(room: room, isSelected: false, mediaProvider: MediaProviderMock(.init())) { _ in }
            }
        }
        .previewLayout(.sizeThatFits)
        .previewDisplayName("Notifications State")
        
        VStack(spacing: 0) {
            ForEach(lastMessageStateRooms) { room in
                HomeScreenRoomCell(room: room, isSelected: false, mediaProvider: MediaProviderMock(.init())) { _ in }
            }
        }
        .previewLayout(.sizeThatFits)
        .previewDisplayName("Last Message State")
    }
    
    static func mockRoom(summary: RoomSummary) -> HomeScreenRoom? {
        HomeScreenRoom(summary: summary)
    }
    
    static func makeViewModel(roomSummaryProvider: RoomSummaryProviderProtocol) -> HomeScreenViewModel {
        let userSession = UserSessionMock(.init(clientProxy: ClientProxyMock(.init(userID: "John Doe", roomSummaryProvider: roomSummaryProvider))))
        
        return HomeScreenViewModel(userSession: userSession,
                                   selectedRoomPublisher: CurrentValueSubject<String?, Never>(nil).asCurrentValuePublisher(),
                                   appSettings: .volatile(),
                                   analyticsService: AnalyticsServiceMock(.init()),
                                   notificationManager: NotificationManagerMock(),
                                   userIndicatorController: UserIndicatorControllerMock())
    }
    
    static func makeRoom(lastMessageState: RoomSummary.LastMessageState) -> HomeScreenRoom {
        let summary = RoomSummary(room: RoomSDKMock(),
                                  id: UUID().uuidString,
                                  joinRequestType: nil,
                                  name: "Foundation and Empire",
                                  isDirect: false,
                                  isSpace: false,
                                  avatarURL: .mockMXCAvatar,
                                  topic: nil,
                                  heroes: [],
                                  activeMembersCount: 0,
                                  lastMessage: AttributedString("How do you see the Emperor then? You think he keeps office hours?"),
                                  lastMessageDate: .mock,
                                  lastMessageState: lastMessageState,
                                  unreadMessagesCount: 2,
                                  unreadMentionsCount: 0,
                                  unreadNotificationsCount: 2,
                                  notificationMode: .mute,
                                  canonicalAlias: "#foundation-and-empire:matrix.org",
                                  alternativeAliases: [],
                                  hasOngoingCall: false,
                                  activeCallIntent: nil,
                                  isMarkedUnread: false,
                                  isFavourite: false,
                                  isTombstoned: false)
        
        return .init(summary: summary)
    }
}
