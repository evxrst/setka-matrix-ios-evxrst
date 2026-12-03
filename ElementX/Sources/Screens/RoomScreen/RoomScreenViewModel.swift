//
// Copyright 2025 Element Creations Ltd.
// Copyright 2024-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation
import MatrixRustSDK
import OrderedCollections
import SwiftUI
import UIKit

typealias RoomScreenViewModelType = StateStoreViewModel<RoomScreenViewState, RoomScreenViewAction>

class RoomScreenViewModel: RoomScreenViewModelType, RoomScreenViewModelProtocol {
    private let clientProxy: ClientProxyProtocol
    private let roomProxy: JoinedRoomProxyProtocol
    private let appSettings: AppSettings
    private let analyticsService: AnalyticsServiceProtocol
    private let userIndicatorController: UserIndicatorControllerProtocol
    
    private var initialSelectedPinnedEventID: String?
    private let pinnedEventStringBuilder: RoomEventStringBuilder
    
    private var identityPinningViolations = [String: RoomMemberProxyProtocol]()
    private var identityVerificationViolations = [String: RoomMemberProxyProtocol]()
    private var dmPresencePollTask: Task<Void, Never>?
    
    private let actionsSubject: PassthroughSubject<RoomScreenViewModelAction, Never> = .init()
    var actions: AnyPublisher<RoomScreenViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    private var pinnedEventsTimelineItemProvider: TimelineItemProviderProtocol? {
        didSet {
            guard let pinnedEventsTimelineItemProvider else {
                return
            }
            
            buildPinnedEventContents(timelineItems: pinnedEventsTimelineItemProvider.itemProxies)
            pinnedEventsTimelineItemProvider.updatePublisher
                // When pinning or unpinning an item, the timeline might return empty for a short while, so we need to debounce it to prevent weird UI behaviours like the banner disappearing
                .debounce(for: .milliseconds(100), scheduler: DispatchQueue.main)
                .sink { [weak self] updatedItems, _ in
                    guard let self else { return }
                    buildPinnedEventContents(timelineItems: updatedItems)
                }
                .store(in: &cancellables)
        }
    }
    
    init(userSession: UserSessionProtocol,
         roomProxy: JoinedRoomProxyProtocol,
         initialSelectedPinnedEventID: String?,
         ongoingCallRoomIDPublisher: CurrentValuePublisher<String?, Never>,
         appSettings: AppSettings,
         appHooks: AppHooks,
         analyticsService: AnalyticsServiceProtocol,
         userIndicatorController: UserIndicatorControllerProtocol) {
        clientProxy = userSession.clientProxy
        self.roomProxy = roomProxy
        self.appSettings = appSettings
        self.analyticsService = analyticsService
        self.userIndicatorController = userIndicatorController
        
        self.initialSelectedPinnedEventID = initialSelectedPinnedEventID
        pinnedEventStringBuilder = .pinnedEventStringBuilder(userID: roomProxy.ownUserID)
        
        let viewState = RoomScreenViewState(roomID: roomProxy.id,
                                            roomTitle: roomProxy.infoPublisher.value.displayName ?? roomProxy.id,
                                            roomAvatar: roomProxy.infoPublisher.value.avatar,
                                            hasOngoingCall: roomProxy.infoPublisher.value.hasRoomCall,
                                            isDM: roomProxy.infoPublisher.value.isDM,
                                            isDirect: roomProxy.infoPublisher.value.isDirect,
                                            hasSuccessor: roomProxy.infoPublisher.value.successor != nil,
                                            roomHistorySharingState: roomProxy.infoPublisher.value.historySharingState)
        super.init(initialViewState: appHooks.roomScreenHook.update(viewState),
                   mediaProvider: userSession.mediaProvider)
        
        seedDMPresencePlaceholderIfNeeded()
        updateRoomInfo(roomProxy.infoPublisher.value)
        setupSubscriptions(ongoingCallRoomIDPublisher: ongoingCallRoomIDPublisher)
        
        Task {
            await loadSavedContactNameIfNeeded()
            await updateVerificationBadge()
            await updateDMPresence(showLoadingPlaceholder: state.isDMPresenceLoading)
            startDMPresencePollingIfNeeded()
        }
    }
    
    override func process(viewAction: RoomScreenViewAction) {
        switch viewAction {
        case .tappedPinnedEventsBanner:
            handleTappedPinnedEventsBanner()
        case .viewAllPins:
            analyticsService.trackInteraction(name: .PinnedMessageBannerViewAllButton)
            actionsSubject.send(.displayPinnedEventsTimeline)
        case .displayRoomDetails:
            actionsSubject.send(.displayRoomDetails)
        case .displayCall(let isVoiceCall):
            actionsSubject.send(.displayCall(isVoiceCall: isVoiceCall))
            actionsSubject.send(.removeComposerFocus)
            analyticsService.trackInteraction(name: .MobileRoomCallButton)
        case .footerViewAction(let action):
            switch action {
            case .resolvePinViolation(let userID):
                Task { await resolveIdentityPinningViolation(userID) }
            case .resolveVerificationViolation(let userID):
                Task { await resolveIdentityVerificationViolation(userID) }
            }
        case .acceptKnock(let eventID):
            Task { await acceptKnock(eventID: eventID) }
        case .dismissKnockRequests:
            Task { await markAllKnocksAsSeen() }
        case .viewKnockRequests:
            actionsSubject.send(.displayKnockRequests)
        case .displaySuccessorRoom:
            guard let successorID = roomProxy.infoPublisher.value.successor?.roomId else { return }
            let serverNames = roomProxy.knownServerNames(maxCount: 50) // Limit to the same number used by ClientProxy.resolveRoomAlias(_:)
            actionsSubject.send(.displayRoom(roomID: successorID, via: Array(serverNames)))
        case .displayThreadList:
            actionsSubject.send(.displayThreadList)
        case .tappedStopLiveLocation:
            actionsSubject.send(.stopLiveLocationSharing)
        case .tappedOpenLiveLocation:
            actionsSubject.send(.displayLiveLocation)
        case .toggleChannelNotifications:
            Task { await toggleChannelNotifications() }
        }
    }
    
    func stop() {
        // When navigating away from the room, we need to mark the room as fully read.
        // This does not affect the read receipts only the notification count.
        Task { await roomProxy.markAsRead(receiptType: .fullyRead) }
        // Work around QLPreviewController dismissal issues, see the InteractiveQuickLookModifier.
        state.bindings.mediaPreviewViewModel = nil
    }
    
    func timelineHasScrolled(direction: ScrollDirection) {
        state.lastScrollDirection = direction
    }
    
    func setSelectedPinnedEventID(_ eventID: String) {
        state.pinnedEventsBannerState.setSelectedPinnedEventID(eventID)
    }
    
    func displayMediaPreview(_ mediaPreviewViewModel: TimelineMediaPreviewViewModel) {
        mediaPreviewViewModel.actions.sink { [weak self] action in
            guard let self else { return }
            switch action {
            case .dismiss:
                state.bindings.mediaPreviewViewModel = nil
            case .displayMessageForwarding(let forwardingItem):
                state.bindings.mediaPreviewViewModel = nil
                // We need a small delay because we need to wait for the media preview to be fully dismissed.
                DispatchQueue.main.asyncAfter(deadline: .now() + TimelineMediaPreviewViewModel.displayMessageForwardingDelay) {
                    self.actionsSubject.send(.displayMessageForwarding(forwardingItem))
                }
            case .viewInRoomTimeline:
                fatalError("\(action) should not be visible on a room preview.")
            }
        }
        .store(in: &cancellables)
        
        state.bindings.mediaPreviewViewModel = mediaPreviewViewModel
    }
    
    // MARK: - Private
    
    private func setupSubscriptions(ongoingCallRoomIDPublisher: CurrentValuePublisher<String?, Never>) {
        appSettings.$roomThreadListEnabled
            .weakAssign(to: \.state.roomThreadListEnabled, on: self)
            .store(in: &cancellables)
        
        appSettings.$liveLocationSharingSessionsByRoomID
            .receive(on: DispatchQueue.main)
            .sink { [weak self] sessionsByRoomID in
                guard let self else { return }
                state.isSharingLiveLocation = sessionsByRoomID.keys.contains(roomProxy.id)
            }
            .store(in: &cancellables)
        
        roomProxy.infoPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] roomInfo in
                self?.updateRoomInfo(roomInfo)
            }
            .store(in: &cancellables)
        
        roomProxy.typingMembersPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] members in
                // Assign through `state` so `@Published viewState` always notifies the toolbar.
                self?.state.typingMembers = members
            }
            .store(in: &cancellables)
        
        roomProxy.membersPublisher
            .receive(on: DispatchQueue.main)
            .debounce(for: .milliseconds(300), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                Task { await self.updateDMPresence() }
            }
            .store(in: &cancellables)
        
        let identityStatusChangesPublisher = roomProxy.identityStatusChangesPublisher.receive(on: DispatchQueue.main)
        
        Task { [weak self] in
            for await changes in identityStatusChangesPublisher.values {
                guard !Task.isCancelled else {
                    return
                }
                
                await self?.processIdentityStatusChanges(changes)
                await self?.updateVerificationBadge()
            }
        }
        .store(in: &cancellables)
        
        clientProxy.homeserverReachabilityPublisher
            .filter { $0 == .reachable }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.setupPinnedEventsTimelineItemProviderIfNeeded()
            }
            .store(in: &cancellables)
        
        ongoingCallRoomIDPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] ongoingCallRoomID in
                guard let self else { return }
                state.isParticipatingInOngoingCall = ongoingCallRoomID == roomProxy.id
            }
            .store(in: &cancellables)
        
        roomProxy.knockRequestsStatePublisher
            // We only care about unseen requests
            .map { knockRequestsState in
                guard case let .loaded(requests) = knockRequestsState else {
                    return []
                }
                
                return requests
                    .filter { !$0.isSeen }
                    .map(KnockRequestInfo.init)
            }
            // If the requests have the same event ids we can discard the output
            .removeDuplicates { Set($0.map(\.eventID)) == Set($1.map(\.eventID)) }
            .throttle(for: .milliseconds(100), scheduler: DispatchQueue.main, latest: true)
            .weakAssign(to: \.state.unseenKnockRequests, on: self)
            .store(in: &cancellables)
        
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in
                self?.roomProxy.timeline.retryDecryption(sessionIDs: nil)
            }
            .store(in: &cancellables)
    }
    
    private func processIdentityStatusChanges(_ changes: [IdentityStatusChange]) async {
        for change in changes {
            switch change.changedTo {
            case .pinViolation:
                guard case let .success(member) = await roomProxy.getMember(userID: change.userId) else {
                    MXLog.error("Failed retrieving room member for identity status change: \(change)")
                    continue
                }
                
                identityPinningViolations[change.userId] = member
            case .verificationViolation:
                guard case let .success(member) = await roomProxy.getMember(userID: change.userId) else {
                    MXLog.error("Failed retrieving room member for identity status change: \(change)")
                    continue
                }
                
                identityVerificationViolations[change.userId] = member
            default:
                identityVerificationViolations[change.userId] = nil
                identityPinningViolations[change.userId] = nil
            }
        }
        
        if let member = identityVerificationViolations.values.first {
            state.footerDetails = .verificationViolation(member: member,
                                                         learnMoreURL: appSettings.identityPinningViolationDetailsURL)
        } else if let member = identityPinningViolations.values.first {
            state.footerDetails = .pinViolation(member: member,
                                                learnMoreURL: appSettings.identityPinningViolationDetailsURL)
        } else {
            state.footerDetails = nil
        }
    }
    
    private func updateVerificationBadge() async {
        guard roomProxy.infoPublisher.value.isDM,
              let dmRecipient = roomProxy.directRecipient else {
            state.dmRecipientVerificationState = .notVerified
            return
        }

        // Bots and service accounts often have no crypto identity; never abort the room.
        if isBotRecipient(dmRecipient.userID) || SetkaBotIdentity.isBotOrServiceUserID(dmRecipient.userID) {
            state.dmRecipientVerificationState = .notVerified
            return
        }
        
        guard case let .success(userIdentity) = await clientProxy.userIdentity(for: dmRecipient.userID, fallBackToServer: true),
              let userIdentity else {
            state.dmRecipientVerificationState = .notVerified
            return
        }
        
        state.dmRecipientVerificationState = userIdentity.verificationState
    }
    
    private func updateDMPresence(showLoadingPlaceholder: Bool = false) async {
        // Official `@server` rooms are often not `m.direct`, but still a 1:1.
        let isDirectChat = roomProxy.isDirectStyleChat
        guard isDirectChat else {
            state.dmPresenceText = nil
            state.isDMPresenceLoading = false
            state.dmStatusEmojiMxc = nil
            state.dmBadgeEmojiMxc = nil
            return
        }
        
        let recipientID = roomProxy.directRecipientUserID
        
        guard let recipientID else {
            state.dmPresenceText = nil
            state.isDMPresenceLoading = false
            state.dmStatusEmojiMxc = nil
            state.dmBadgeEmojiMxc = nil
            return
        }

        if let directoryLabel = SetkaBotIdentity.directoryLabel(for: recipientID) {
            state.dmPresenceText = directoryLabel
            state.isDMPresenceLoading = false
            await loadDMProfileDecorations(for: recipientID)
            return
        }

        if isBotRecipient(recipientID) {
            state.dmPresenceText = UntranslatedL10n.screenRoomDmBotStatus
            state.isDMPresenceLoading = false
            await loadDMProfileDecorations(for: recipientID)
            return
        }

        if showLoadingPlaceholder {
            state.dmPresenceText = UntranslatedL10n.screenRoomDmPresenceUpdating
            state.isDMPresenceLoading = true
        }
        
        let setkaAPIService = SetkaAPIService(clientProxy: clientProxy)
        
        // Public profile: GET /_matrix/client/v3/profile/{user}/setka_profile (setka_profile.py)
        async let presenceRequest = setkaAPIService.getPresenceStatus(for: recipientID)
        async let profileRequest = setkaAPIService.getSetkaProfile(for: recipientID, isOwnUser: false)
        
        switch await presenceRequest {
        case .success(let raw):
            state.dmPresenceText = SetkaPresence.text(fromRaw: raw)
            SetkaPresenceService.shared.update(userID: recipientID,
                                               isOnline: SetkaPresence.isOnline(fromRaw: raw))
        case .failure:
            if state.isDMPresenceLoading {
                state.dmPresenceText = nil
            }
        }
        
        switch await profileRequest {
        case .success(let profile):
            applyDMProfile(profile.normalized(), userID: recipientID)
            MXLog.info("DM header Setka profile for \(recipientID): status=\(state.dmStatusEmojiMxc != nil) badge=\(state.dmBadgeEmojiMxc != nil)")
        case .failure(let error):
            MXLog.error("Failed loading DM header Setka profile for \(recipientID): \(error)")
        }

        if showLoadingPlaceholder {
            state.isDMPresenceLoading = false
        }
    }

    private func seedDMPresencePlaceholderIfNeeded() {
        guard roomProxy.isDirectStyleChat else { return }

        if let recipientID = dmRecipientUserID, let directoryLabel = SetkaBotIdentity.directoryLabel(for: recipientID) {
            state.dmPresenceText = directoryLabel
            state.isDMPresenceLoading = false
        } else if let recipientID = dmRecipientUserID, isBotRecipient(recipientID) {
            state.dmPresenceText = UntranslatedL10n.screenRoomDmBotStatus
            state.isDMPresenceLoading = false
        } else {
            state.dmPresenceText = UntranslatedL10n.screenRoomDmPresenceUpdating
            state.isDMPresenceLoading = true
        }

        guard let recipientID = dmRecipientUserID else { return }

        if let cached = SetkaMediaWarmupService.shared.profileDecoration(for: recipientID),
           let mediaProvider = context.mediaProvider {
            Task { [weak self] in
                await SetkaMediaWarmupService.shared.warmProfileEmojis(statusEmojiMxc: cached.statusEmojiMxc,
                                                                       badgeEmojiMxc: cached.badgeEmojiMxc,
                                                                       mediaProvider: mediaProvider)
                guard let self else { return }
                state.dmStatusEmojiMxc = cached.statusEmojiMxc
                state.dmBadgeEmojiMxc = cached.badgeEmojiMxc
            }
        }
    }

    private var dmRecipientUserID: String? {
        roomProxy.directRecipientUserID
    }

    private func isBotRecipient(_ userID: String) -> Bool {
        if SetkaBotIdentity.isBotUserID(userID) {
            return true
        }
        if let member = roomProxy.membersPublisher.value.first(where: { $0.userID == userID }),
           member.isServiceMember {
            return true
        }
        return SetkaBotCommandService.commands(forRoomID: roomProxy.id).contains { $0.botUserID == userID }
    }

    private func loadDMProfileDecorations(for recipientID: String) async {
        let setkaAPIService = SetkaAPIService(clientProxy: clientProxy)
        switch await setkaAPIService.getSetkaProfile(for: recipientID, isOwnUser: false) {
        case .success(let profile):
            applyDMProfile(profile.normalized(), userID: recipientID)
        case .failure:
            break
        }
    }

    private func applyDMProfile(_ normalized: SetkaProfile, userID: String) {
        SetkaMediaWarmupService.shared.storeProfileDecoration(for: userID,
                                                              statusEmojiMxc: normalized.statusEmojiMxc,
                                                              badgeEmojiMxc: normalized.badgeEmojiMxc)
        state.dmStatusEmojiMxc = normalized.statusEmojiMxc
        state.dmBadgeEmojiMxc = normalized.badgeEmojiMxc
        guard let mediaProvider = context.mediaProvider else { return }
        Task {
            await SetkaMediaWarmupService.shared.warmProfileEmojis(statusEmojiMxc: normalized.statusEmojiMxc,
                                                                   badgeEmojiMxc: normalized.badgeEmojiMxc,
                                                                   mediaProvider: mediaProvider)
        }
    }

    private func startDMPresencePollingIfNeeded() {
        dmPresencePollTask?.cancel()
        guard roomProxy.isDirectStyleChat else { return }
        
        dmPresencePollTask = Task { [weak self] in
            let interval: TimeInterval = 60
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval))
                guard let self, !Task.isCancelled else { return }
                guard UIApplication.shared.applicationState == .active else { continue }
                if let recipientID = dmRecipientUserID,
                   SetkaBotIdentity.isBotOrServiceUserID(recipientID) || isBotRecipient(recipientID) {
                    continue
                }
                await updateDMPresence()
            }
        }
    }
    
    private func resolveIdentityPinningViolation(_ userID: String) async {
        defer {
            hideLoadingIndicator()
        }
        
        showLoadingIndicator()
        
        if case .failure = await clientProxy.pinUserIdentity(userID) {
            state.bindings.alertInfo = .init(id: .unknown, title: L10n.commonError)
        }
    }
    
    private func resolveIdentityVerificationViolation(_ userID: String) async {
        defer {
            hideLoadingIndicator()
        }
        
        showLoadingIndicator()
        
        if case .failure = await clientProxy.withdrawUserIdentityVerification(userID) {
            state.bindings.alertInfo = .init(id: .unknown, title: L10n.commonError)
        }
    }
    
    private func buildPinnedEventContents(timelineItems: [TimelineItemProxy]) {
        var pinnedEventContents = OrderedDictionary<String, AttributedString>()
        
        for item in timelineItems {
            // Only remote events are pinned
            if case let .event(event) = item,
               let eventID = event.id.eventID {
                pinnedEventContents.updateValue(pinnedEventStringBuilder.buildAttributedString(for: event) ?? AttributedString(L10n.commonUnsupportedEvent),
                                                forKey: eventID)
            }
        }
        
        state.pinnedEventsBannerState.setPinnedEventContents(pinnedEventContents)
        
        // If it's the first time we are setting the pinned events, we should select the initial event if available.
        if let initialSelectedPinnedEventID {
            state.pinnedEventsBannerState.setSelectedPinnedEventID(initialSelectedPinnedEventID)
            self.initialSelectedPinnedEventID = nil
        }
    }
    
    private func updateRoomInfo(_ roomInfo: RoomInfoProxyProtocol) {
        if let savedName = SetkaAppServices.shared.contactDisplayName(for: roomProxy.id) {
            state.roomTitle = savedName
        } else {
            state.roomTitle = roomInfo.displayName ?? roomProxy.id
        }
        state.roomAvatar = roomInfo.avatar
        state.hasOngoingCall = roomInfo.hasRoomCall
        state.activeRoomCallIntent = roomInfo.activeRoomCallIntent
        state.hasSuccessor = roomInfo.successor != nil
        let wasDirectChat = state.isDirect || state.isDM || SetkaBotIdentity.isServiceNotifications(dmRecipientUserID ?? "")
        state.isDM = roomInfo.isDM
        state.isDirect = roomInfo.isDirect
        let isDirectChat = roomProxy.isDirectStyleChat
        if isDirectChat, !wasDirectChat {
            seedDMPresencePlaceholderIfNeeded()
            Task {
                await updateDMPresence(showLoadingPlaceholder: true)
                startDMPresencePollingIfNeeded()
            }
        }
        
        let pinnedEventIDs = roomInfo.pinnedEventIDs
        // Only update the loading state of the banner
        if state.pinnedEventsBannerState.isLoading {
            state.pinnedEventsBannerState = .loading(numbersOfEvents: pinnedEventIDs.count)
        }
        
        switch (roomInfo.isDM, roomInfo.joinRule) {
        case (false, .knock), (false, .knockRestricted):
            state.isKnockableRoom = true
        default:
            state.isKnockableRoom = false
        }
        
        if let powerLevels = roomInfo.powerLevels {
            let isChannel = SetkaChannelConfig.isChannelTopic(roomInfo.topic)
            state.isSetkaChannel = isChannel
            if isChannel {
                state.channelSubscribersText = UntranslatedL10n.screenSetkaChannelSubscribers(roomInfo.joinedMembersCount)
                state.channelNotificationsMuted = clientProxy.roomSummaryForIdentifier(roomProxy.id)?.isMuted ?? false
                state.dmPresenceText = nil
                state.isDMPresenceLoading = false
                Task {
                    await SetkaChannelConfig.migrateLegacyEventsDefaultIfNeeded(roomProxy: roomProxy,
                                                                                powerLevels: powerLevels)
                }
            } else {
                state.channelSubscribersText = nil
                state.channelNotificationsMuted = false
            }
            let ownPowerLevel = Int(powerLevels.userPowerLevels[roomProxy.ownUserID] ?? powerLevels.values.usersDefault)
            let canPostToFeed = !isChannel || ownPowerLevel >= SetkaChannelConfig.moderatorPowerLevel
            state.canSendMessage = powerLevels.canOwnUser(sendMessage: .roomMessage) && canPostToFeed
            let canCall = powerLevels.canOwnUserJoinCall()
            state.canJoinCall = SetkaChannelConfig.canUseChannelCall(isSetkaChannel: isChannel,
                                                                     permissionsCanCall: canCall,
                                                                     ownPowerLevel: ownPowerLevel)
            state.canAcceptKnocks = powerLevels.canOwnUserInvite()
            state.canDeclineKnocks = powerLevels.canOwnUserKick()
            state.canBan = powerLevels.canOwnUserBan()
        }
        
        state.roomHistorySharingState = roomInfo.historySharingState
    }

    private func loadSavedContactNameIfNeeded() async {
        if let savedName = SetkaAppServices.shared.contactDisplayName(for: roomProxy.id) {
            state.roomTitle = savedName
            return
        }

        guard let api = SetkaAppServices.shared.setkaAPIService else { return }
        switch await api.getContactList() {
        case .success(let contacts):
            var map: [String: String] = SetkaAppServices.shared.contactDisplayNamesByRoomID
            for contact in contacts {
                guard let name = contact.displayName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
                    continue
                }
                for key in SetkaContactHelper.roomIDLookupKeys(contact.roomID) {
                    map[key] = name
                }
            }
            SetkaAppServices.shared.setContactDisplayNames(map)
            if let savedName = SetkaAppServices.shared.contactDisplayName(for: roomProxy.id) {
                state.roomTitle = savedName
            }
        case .failure:
            break
        }
    }
    
    private func setupPinnedEventsTimelineItemProviderIfNeeded() {
        guard pinnedEventsTimelineItemProvider == nil else {
            return
        }
        
        Task {
            guard case let .success(pinnedEventsTimeline) = await roomProxy.pinnedEventsTimeline() else {
                return
            }
            
            if pinnedEventsTimelineItemProvider == nil {
                pinnedEventsTimelineItemProvider = pinnedEventsTimeline.timelineItemProvider
            }
        }
    }
    
    private func acceptKnock(eventID: String) async {
        guard case let .loaded(requests) = roomProxy.knockRequestsStatePublisher.value,
              let request = requests.first(where: { $0.eventID == eventID }) else {
            return
        }

        state.handledEventIDs.insert(eventID)
        switch await request.accept() {
        case .success:
            break
        case .failure:
            userIndicatorController.submitIndicator(.init(id: Self.errorIndicatorIdentifier, type: .toast, title: L10n.errorUnknown))
            state.handledEventIDs.remove(eventID)
        }
    }

    private func toggleChannelNotifications() async {
        guard state.isSetkaChannel, !state.channelBottomBarInProgress else { return }
        state.channelBottomBarInProgress = true
        defer { state.channelBottomBarInProgress = false }

        let isEncrypted = roomProxy.infoPublisher.value.isEncrypted
        let isOneToOne = roomProxy.infoPublisher.value.activeMembersCount == 2
        do {
            if state.channelNotificationsMuted {
                try await clientProxy.notificationSettings.unmuteRoom(roomId: roomProxy.id,
                                                                      isEncrypted: isEncrypted,
                                                                      isOneToOne: isOneToOne)
                state.channelNotificationsMuted = false
            } else {
                try await clientProxy.notificationSettings.setNotificationMode(roomId: roomProxy.id, mode: .mute)
                state.channelNotificationsMuted = true
            }
        } catch {
            MXLog.error("Failed toggling channel notifications: \(error)")
            userIndicatorController.submitIndicator(.init(id: Self.errorIndicatorIdentifier, type: .toast, title: L10n.errorUnknown))
        }
    }

    private func markAllKnocksAsSeen() async {
        guard case let .loaded(requests) = roomProxy.knockRequestsStatePublisher.value else {
            return
        }
        state.handledEventIDs.formUnion(Set(requests.map(\.eventID)))
        
        let failedIDs = await withTaskGroup(of: (String, Result<Void, KnockRequestProxyError>).self) { group in
            for request in requests {
                group.addTask {
                    await (request.eventID, request.markAsSeen())
                }
            }
            
            var failedIDs = [String]()
            for await result in group where result.1.isFailure {
                failedIDs.append(result.0)
            }
            return failedIDs
        }
        state.handledEventIDs.subtract(failedIDs)
    }
    
    private func handleTappedPinnedEventsBanner() {
        analyticsService.trackInteraction(name: .PinnedMessageBannerClick)
        if let eventID = state.pinnedEventsBannerState.selectedPinnedEventID {
            Task {
                switch await roomProxy.loadOrFetchEventDetails(for: eventID) {
                case .success(let event):
                    if appSettings.threadsEnabled,
                       let threadRootEventID = event.threadRootEventId() {
                        actionsSubject.send(.focusEvent(eventID: threadRootEventID))
                        actionsSubject.send(.displayThread(threadRootEventID: threadRootEventID, focussedEventID: eventID))
                    } else {
                        actionsSubject.send(.focusEvent(eventID: eventID))
                    }
                case .failure:
                    userIndicatorController.submitIndicator(.init(title: L10n.errorUnknown))
                }
            }
        }
        state.pinnedEventsBannerState.previousPin()
    }
    
    // MARK: Loading indicators
    
    private static let loadingIndicatorIdentifier = "\(RoomScreenViewModel.self)-Loading"
    private static let errorIndicatorIdentifier = "\(RoomScreenViewModel.self)-Error"
    
    private func showLoadingIndicator() {
        userIndicatorController.submitIndicator(.init(id: Self.loadingIndicatorIdentifier, type: .toast, title: L10n.commonLoading))
    }
    
    private func hideLoadingIndicator() {
        userIndicatorController.retractIndicatorWithId(Self.loadingIndicatorIdentifier)
    }
}

extension RoomScreenViewModel {
    static func mock(roomProxyMock: JoinedRoomProxyMock,
                     clientProxyMock: ClientProxyMock = ClientProxyMock(.init()),
                     appHooks: AppHooks = AppHooks()) -> RoomScreenViewModel {
        RoomScreenViewModel(userSession: UserSessionMock(.init(clientProxy: clientProxyMock)),
                            roomProxy: roomProxyMock,
                            initialSelectedPinnedEventID: nil,
                            ongoingCallRoomIDPublisher: .init(.init(nil)),
                            appSettings: .volatile(),
                            appHooks: appHooks,
                            analyticsService: AnalyticsServiceMock(.init()),
                            userIndicatorController: UserIndicatorControllerMock())
    }
}

private extension KnockRequestInfo {
    init(from proxy: KnockRequestProxyProtocol) {
        self.init(displayName: proxy.displayName,
                  avatarURL: proxy.avatarURL,
                  userID: proxy.userID,
                  reason: proxy.reason,
                  eventID: proxy.eventID)
    }
}
