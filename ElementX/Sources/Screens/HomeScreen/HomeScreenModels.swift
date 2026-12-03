//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation
import UIKit

enum HomeScreenViewModelAction {
    case presentRoom(roomIdentifier: String)
    case detachRoom(roomIdentifier: String)
    case presentRoomDetails(roomIdentifier: String)
    case presentReportRoom(roomIdentifier: String)
    case presentDeclineAndBlock(userID: String, roomID: String)
    case presentSpace(SpaceRoomListProxyProtocol)
    case roomLeft(roomIdentifier: String)
    case transferOwnership(roomIdentifier: String)
    case presentSecureBackupSettings
    case presentRecoveryKeyScreen
    case presentEncryptionResetScreen
    case presentSettingsScreen
    case presentFeedbackScreen
    case presentStartChatScreen
    case presentThread(roomID: String, threadRootEventID: String)
    case logout
}

enum HomeScreenViewAction {
    case selectRoom(roomIdentifier: String)
    case detachRoom(roomIdentifier: String)
    case showRoomDetails(roomIdentifier: String)
    case leaveRoom(roomIdentifier: String)
    case confirmLeaveRoom(roomIdentifier: String)
    case reportRoom(roomIdentifier: String)
    case showSettings
    case startChat
    case setupRecovery
    case confirmRecoveryKey
    case resetEncryption
    case skipRecoveryKeyConfirmation
    case dismissNewSoundBanner
    case updateVisibleItemRange(Range<Int>)
    case spaceFilters
    case markRoomAsUnread(roomIdentifier: String)
    case markRoomAsRead(roomIdentifier: String)
    case markRoomAsFavourite(roomIdentifier: String, isFavourite: Bool)
    
    case acceptInvite(roomIdentifier: String)
    case declineInvite(roomIdentifier: String)
    
    case openStatusEmojiPicker
    case setOwnStatusEmoji(String?)
    case refreshOnlineStories
    case selectOnlineStory(roomIdentifier: String)
    case openOwnStoryStub
    /// Instant filter switch used by the horizontal page-swipe (seeds rooms from cache to avoid a flash).
    case applyFilterFromSwipe(RoomListFilter)
}

enum HomeScreenConnectionStatus: Equatable {
    case chats
    case connecting
    case updating
    case offline
    
    var usesAnimatedEllipsis: Bool {
        switch self {
        case .connecting, .updating:
            true
        case .chats, .offline:
            false
        }
    }
    
    var title: String {
        switch self {
        case .chats:
            L10n.screenRoomlistMainSpaceTitle
        case .connecting:
            UntranslatedL10n.screenHomeStatusConnecting
        case .updating:
            UntranslatedL10n.screenHomeStatusUpdating
        case .offline:
            L10n.commonOffline
        }
    }
}

struct HomeScreenMessageSearchHit: Identifiable, Equatable {
    let id: String
    let roomID: String
    let roomName: String
    let preview: String
}

struct HomeScreenOnlineStory: Identifiable, Equatable {
    let id: String
    let roomID: String
    let name: String
    let avatar: RoomAvatar
}

enum HomeScreenRoomListMode: CustomStringConvertible {
    case skeletons
    case empty
    case rooms
    
    var description: String {
        switch self {
        case .skeletons:
            return "Showing placeholders"
        case .empty:
            return "Showing empty state"
        case .rooms:
            return "Showing rooms"
        }
    }
}

enum HomeScreenSecurityBannerMode: Equatable {
    case none
    case dismissed
    case show(HomeScreenRecoveryKeyConfirmationBanner.State)
    
    var isDismissed: Bool {
        switch self {
        case .dismissed: true
        default: false
        }
    }
    
    var isShown: Bool {
        switch self {
        case .show: true
        default: false
        }
    }
}

struct HomeScreenViewState: BindableState {
    let userID: String
    var userDisplayName: String?
    var userAvatarURL: URL?
    
    var securityBannerMode = HomeScreenSecurityBannerMode.none
    var shouldShowNewSoundBanner = false
    
    var requiresExtraAccountSetup = false
    
    var rooms: [HomeScreenRoom] = []
    /// Last known room lists per filter — used to preview adjacent pages while swiping.
    var roomsByFilterCache: [RoomListFilter: [HomeScreenRoom]] = [:]
    var setkaRoomMetadata: [String: SetkaRoomListMetadata] = [:]
    var setkaKnownEmojisByToken: [String: SetkaSticker] = [:]
    /// Room ID → display names of members who are currently typing.
    var typingMembersByRoomID: [String: [String]] = [:]
    var roomListMode: HomeScreenRoomListMode = .skeletons
    
    var hasPendingInvitations = false
    
    var selectedRoomID: String?
    
    var hideInviteAvatars = false
    
    var roomListActivityVisibility: RoomListActivityVisibility = .current
    
    var reportRoomEnabled = false
    
    var shouldShowSpaceFilters = false
    var selectedSpaceFilter: SpaceServiceFilter?
    
    /// Inline room list search is disabled when the dedicated global search tab is shown instead.
    var isRoomListSearchEnabled = true
    
    /// Telegram-style connection title status.
    var connectionStatus: HomeScreenConnectionStatus = .connecting
    /// Own Setka badge emoji (mxc) shown next to the Chats title (Plus only).
    /// Header edits the badge field; status emoji is shown on avatars.
    var ownStatusEmojiMxc: String?
    var statusEmojiPacks: [SetkaStickerPack] = []
    /// Status emoji next to «Чаты» requires Setka Plus.
    var isPlusActive = false
    /// Labs opt-in for experimental Stories on the home screen.
    var setkaStoriesEnabled = false
    /// Message hits for the room-list search field (in addition to room-name filter).
    var messageSearchHits: [HomeScreenMessageSearchHit] = []
    var isSearchingMessages = false
    
    /// Cached direct-chat rooms for stories — independent of the active list filter.
    var onlineStoryRooms: [HomeScreenRoom] = []

    /// Online DM contacts for the Stories stub row (green ring avatars).
    var onlineStories: [HomeScreenOnlineStory] {
        let source = onlineStoryRooms.isEmpty ? rooms : onlineStoryRooms
        return source.compactMap { room in
            guard room.isDirect,
                  let roomID = room.roomID,
                  let userID = room.directUserID,
                  !SetkaBotIdentity.isBotOrServiceUserID(userID),
                  setkaRoomMetadata[room.id]?.isOnline == true else { return nil }
            return HomeScreenOnlineStory(id: room.id,
                                         roomID: roomID,
                                         name: room.name,
                                         avatar: room.avatar)
        }
    }
    
    /// Stories only for Plus users who opted in via Labs, once the title settles on «Чаты».
    var shouldShowStoriesStub: Bool {
        isPlusActive
            && setkaStoriesEnabled
            && connectionStatus == .chats
            && (roomListMode == .rooms || roomListMode == .empty)
    }
    
    var showsConnectionActivityIndicator: Bool {
        switch connectionStatus {
        case .connecting, .updating:
            true
        case .chats, .offline:
            false
        }
    }
    
    var visibleRooms: [HomeScreenRoom] {
        if roomListMode == .skeletons {
            return placeholderRooms
        }
        
        return rooms
    }
    
    var bindings: HomeScreenViewStateBindings
    
    var placeholderRooms: [HomeScreenRoom] {
        (1...10).map { _ in
            HomeScreenRoom.placeholder()
        }
    }
    
    /// Used to hide all the rooms when the search field is focused and the query is empty
    var shouldHideRoomList: Bool {
        bindings.isSearchFieldFocused && bindings.searchQuery.isEmpty
    }
    
    var shouldShowEmptyFilterState: Bool {
        !bindings.isSearchFieldFocused &&
            (bindings.filtersState.isFiltering || selectedSpaceFilter != nil) &&
            visibleRooms.isEmpty
    }
    
    var shouldShowFilters: Bool {
        !bindings.isSearchFieldFocused && roomListMode == .rooms
    }
    
    var shouldShowBanner: Bool {
        securityBannerMode.isShown || shouldShowNewSoundBanner
    }
    
    weak var clientProxy: ClientProxyProtocol?
}

struct HomeScreenViewStateBindings {
    var filtersState: RoomListFiltersState
    var searchQuery = ""
    var isSearchFieldFocused = false
    
    var alertInfo: AlertInfo<UUID>?
    var leaveRoomAlertItem: LeaveRoomAlertItem?
    
    var spaceFiltersViewModel: ChatsSpaceFiltersScreenViewModel?
    var showStatusEmojiPicker = false
}

enum CallBadgeType {
    case voice, video, none
}

struct HomeScreenRoom: Identifiable, Equatable {
    enum RoomType: Equatable {
        case placeholder
        case room
        case invite(inviterDetails: RoomInviterDetails?)
        case knock
    }
    
    static let placeholderLastMessage = AttributedString("Hidden last message")
    
    /// The list item identifier is it's room identifier.
    let id: String
    
    /// The real room identifier this item points to
    let roomID: String?
    
    let type: RoomType
    
    var inviter: RoomInviterDetails? {
        if case .invite(let inviter) = type {
            return inviter
        }
        return nil
    }
    
    let badges: Badges
    struct Badges: Equatable {
        let isDotShown: Bool
        let isMentionShown: Bool
        let isMuteShown: Bool
        let callBadgeType: CallBadgeType
    }
    
    var hasUnreads = false
    
    let name: String
    
    let isDirect: Bool
    
    let isSpace: Bool
    
    let isSetkaChannel: Bool
    
    let isHighlighted: Bool
    
    let isFavourite: Bool
    
    /// Local Setka pin (independent from Matrix favourite tag).
    var isPinned = false
    
    let timestamp: String?
    
    let lastMessage: AttributedString?
    
    enum LastMessageState { case sending, failed }
    let lastMessageState: LastMessageState?
    
    let avatar: RoomAvatar
    
    let canonicalAlias: String?
    
    let isTombstoned: Bool
    
    /// Other member in a direct chat, used for Setka presence and badge emoji.
    let directUserID: String?
    
    var displayedLastMessage: AttributedString? {
        if isTombstoned {
            AttributedString(L10n.screenRoomlistTombstonedRoomDescription)
        } else if lastMessageState == .failed {
            AttributedString(L10n.commonMessageFailedToSend)
        } else {
            lastMessage
        }
    }
    
    static func placeholder() -> HomeScreenRoom {
        HomeScreenRoom(id: UUID().uuidString,
                       roomID: nil,
                       type: .placeholder,
                       badges: .init(isDotShown: false, isMentionShown: false, isMuteShown: false, callBadgeType: .none),
                       name: "Placeholder room name",
                       isDirect: false,
                       isSpace: false,
                       isSetkaChannel: false,
                       isHighlighted: false,
                       isFavourite: false,
                       timestamp: "Now",
                       lastMessage: placeholderLastMessage,
                       lastMessageState: nil,
                       avatar: .room(id: "", name: "", avatarURL: nil),
                       canonicalAlias: nil,
                       isTombstoned: false,
                       directUserID: nil)
    }
}

extension HomeScreenRoom {
    init(summary: RoomSummary,
         roomListActivityVisibility: RoomListActivityVisibility = .current,
         seenInvites: Set<String> = []) {
        let roomID = summary.id
        
        let isUnseenInvite = summary.joinRequestType?.isInvite == true && !seenInvites.contains(roomID)
        
        let isDotShown = switch roomListActivityVisibility {
        case .current:
            summary.hasUnreadMessages || summary.hasUnreadMentions || summary.hasUnreadNotifications || summary.isMarkedUnread || isUnseenInvite
        case .hide, .show:
            (!summary.isMuted && (summary.hasUnreadNotifications || summary.hasUnreadMentions)) || summary.isMarkedUnread || isUnseenInvite
        }
        
        let isMentionShown = summary.hasUnreadMentions && !summary.isMuted
        let isMuteShown = summary.isMuted
        let isHighlighted = summary.isMarkedUnread || (!summary.isMuted && (summary.hasUnreadNotifications || summary.hasUnreadMentions)) || isUnseenInvite
        
        let callBadge = if summary.hasOngoingCall {
            summary.activeCallIntent == .audio ? CallBadgeType.voice : CallBadgeType.video
        } else { CallBadgeType.none }
        
        let type: HomeScreenRoom.RoomType = switch summary.joinRequestType {
        case .invite(let inviter): .invite(inviterDetails: inviter.map(RoomInviterDetails.init))
        case .knock: .knock
        case .none: .room
        }
        
        self.init(id: roomID,
                  roomID: summary.id,
                  type: type,
                  badges: .init(isDotShown: isDotShown,
                                isMentionShown: isMentionShown,
                                isMuteShown: isMuteShown,
                                callBadgeType: callBadge),
                  hasUnreads: summary.hasUnreadMessages,
                  name: summary.name,
                  isDirect: summary.isDirect,
                  isSpace: summary.isSpace,
                  isSetkaChannel: summary.isSetkaChannel,
                  isHighlighted: isHighlighted,
                  isFavourite: summary.isFavourite,
                  timestamp: summary.lastMessageDate?.formattedMinimal(),
                  lastMessage: summary.lastMessage,
                  lastMessageState: summary.homeScreenLastMessageState,
                  avatar: summary.avatar,
                  canonicalAlias: summary.canonicalAlias,
                  isTombstoned: summary.isTombstoned,
                  directUserID: summary.isDirect
                      ? summary.heroes.first?.userID
                      : SetkaBotIdentity.serviceNotificationsUserID(among: summary.heroes.map(\.userID)))
    }
}

private extension RoomSummary {
    var homeScreenLastMessageState: HomeScreenRoom.LastMessageState? {
        if isTombstoned {
            nil
        } else {
            switch lastMessageState {
            case .sending: .sending
            case .failed: .failed
            case .none: .none
            }
        }
    }
}
