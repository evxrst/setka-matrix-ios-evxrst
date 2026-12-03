//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import AnalyticsEvents
import Combine
import MatrixRustSDK
import SwiftUI
import UIKit

typealias HomeScreenViewModelType = StateStoreViewModel<HomeScreenViewState, HomeScreenViewAction>

class HomeScreenViewModel: HomeScreenViewModelType, HomeScreenViewModelProtocol {
    private let userSession: UserSessionProtocol
    private let spaceFilterSubject: CurrentValueSubject<SpaceServiceFilter?, Never>
    private let analyticsService: AnalyticsServiceProtocol
    private let appSettings: AppSettings
    private let notificationManager: NotificationManagerProtocol
    private let userIndicatorController: UserIndicatorControllerProtocol
    
    private let roomSummaryProvider: RoomSummaryProviderProtocol?
    private let setkaAPIService: SetkaAPIService
    private let roomListTypingTracker = RoomListTypingTracker()
    private var setkaEnrichmentTask: Task<Void, Never>?
    private var setkaPresencePollTask: Task<Void, Never>?
    private var setkaEmojiIndexTask: Task<Void, Never>?
    private var messageSearchTask: Task<Void, Never>?
    private var hasLoadedSetkaEmojiIndex = false
    /// Profile decorations cache — presence uses `SetkaPresenceService` instead.
    private var setkaProfileCacheByUserID: [String: CachedSetkaListProfile] = [:]
    private var contactDisplayNamesByRoomID: [String: String] = [:]
    private var lastContactNamesFetchDate: Date = .distantPast
    private let contactNamesCacheTTL: TimeInterval = 60
    private var lastSetkaEnrichmentSignature: String?
    private var lastSetkaEnrichmentDate: Date = .distantPast
    private let setkaProfileCacheTTL: TimeInterval = 5 * 60
    private let minSetkaEnrichmentInterval: TimeInterval = 1.0
    private var lastTypingVisibleRoomIDs: [String] = []
    /// After the room list leaves skeletons, keep showing Updating until sync settles once.
    private var isAwaitingPostLoadSyncIdle = false
    private var postLoadStatusRevealTask: Task<Void, Never>?

    private struct CachedSetkaListProfile {
        var badgeEmojiMxc: String?
        var statusEmojiMxc: String?
        var colorHex: String?
        var backgroundMxc: String?
        var fetchedAt: Date
    }

    private struct EnrichedSetkaListProfile {
        let roomID: String
        let userID: String
        let badgeEmojiMxc: String?
        let statusEmojiMxc: String?
        let colorHex: String?
        let backgroundMxc: String?
    }
    
    private var actionsSubject: PassthroughSubject<HomeScreenViewModelAction, Never> = .init()
    var actions: AnyPublisher<HomeScreenViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    // swiftlint:disable:next function_body_length
    init(userSession: UserSessionProtocol,
         selectedRoomPublisher: CurrentValuePublisher<String?, Never>,
         appSettings: AppSettings,
         analyticsService: AnalyticsServiceProtocol,
         notificationManager: NotificationManagerProtocol,
         userIndicatorController: UserIndicatorControllerProtocol) {
        self.userSession = userSession
        self.analyticsService = analyticsService
        self.appSettings = appSettings
        self.notificationManager = notificationManager
        self.userIndicatorController = userIndicatorController
        
        spaceFilterSubject = CurrentValueSubject<SpaceServiceFilter?, Never>(nil)
        
        roomSummaryProvider = userSession.clientProxy.roomSummaryProvider
        setkaAPIService = SetkaAPIService(clientProxy: userSession.clientProxy)
        
        super.init(initialViewState: .init(userID: userSession.clientProxy.userID,
                                           bindings: .init(filtersState: .init(appSettings: appSettings))),
                   mediaProvider: userSession.mediaProvider)
        
        if appSettings.globalSearchEnabled, #available(iOS 26.0, *) {
            state.isRoomListSearchEnabled = false
        }
        
        state.clientProxy = userSession.clientProxy
        
        roomListTypingTracker.publisher
            .receive(on: DispatchQueue.main)
            .weakAssign(to: \.state.typingMembersByRoomID, on: self)
            .store(in: &cancellables)
        
        userSession.clientProxy.userAvatarURLPublisher
            .receive(on: DispatchQueue.main)
            .weakAssign(to: \.state.userAvatarURL, on: self)
            .store(in: &cancellables)
        
        userSession.clientProxy.userDisplayNamePublisher
            .receive(on: DispatchQueue.main)
            .weakAssign(to: \.state.userDisplayName, on: self)
            .store(in: &cancellables)
        
        userSession.sessionSecurityStatePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] securityState in
                guard let self else { return }
                
                switch securityState.recoveryState {
                case .disabled:
                    state.requiresExtraAccountSetup = true
                    if !state.securityBannerMode.isDismissed {
                        state.securityBannerMode = .show(.setUpRecovery)
                    }
                case .incomplete:
                    state.requiresExtraAccountSetup = true
                    state.securityBannerMode = .show(.recoveryOutOfSync)
                default:
                    state.securityBannerMode = .none
                    state.requiresExtraAccountSetup = false
                }
            }
            .store(in: &cancellables)
        
        userSession.sessionSecurityStatePublisher
            .receive(on: DispatchQueue.main)
            .filter { state in
                state.verificationState != .unknown
                    && state.recoveryState != .settingUp
                    && state.recoveryState != .unknown
            }
            .sink { [weak self] state in
                guard let self else { return }
                
                self.analyticsService.updateUserProperties(AnalyticsEvent.newVerificationStateUserProperty(verificationState: state.verificationState, recoveryState: state.recoveryState))
                self.analyticsService.trackSessionSecurityState(state)
            }
            .store(in: &cancellables)
        
        userSession.clientProxy.spaceService.spaceFilterPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] filters in
                guard let self else { return }
                
                state.shouldShowSpaceFilters = !filters.isEmpty
                
                if let selectedSpaceFilter = spaceFilterSubject.value,
                   !filters.contains(selectedSpaceFilter) {
                    // Clear the spaces filter if the space has been left.
                    spaceFilterSubject.send(nil)
                }
            }
            .store(in: &cancellables)
        
        selectedRoomPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] roomID in
                guard let self else { return }
                let previous = state.selectedRoomID
                state.selectedRoomID = roomID
                // Returning from a DM — refresh presence so the green dots match the chat header.
                if previous != nil, roomID == nil {
                    refreshPresence(force: true)
                }
            }
            .store(in: &cancellables)
        
        NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshPresence(force: true)
            }
            .store(in: &cancellables)
        
        appSettings.$roomListActivityVisibility
            .sink { [weak self] value in
                self?.state.roomListActivityVisibility = value
                self?.updateRooms()
            }
            .store(in: &cancellables)
        
        appSettings.$seenInvites
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.updateRooms()
            }
            .store(in: &cancellables)
        
        appSettings.$hasSeenNewSoundBanner
            .sink { [weak self] hasSeenNewSoundBanner in
                self?.state.shouldShowNewSoundBanner = !hasSeenNewSoundBanner
            }
            .store(in: &cancellables)
        
        userSession.clientProxy.hideInviteAvatarsPublisher
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .weakAssign(to: \.state.hideInviteAvatars, on: self)
            .store(in: &cancellables)
        
        spaceFilterSubject
            .receive(on: DispatchQueue.main)
            .weakAssign(to: \.state.selectedSpaceFilter, on: self)
            .store(in: &cancellables)
        
        Task {
            state.reportRoomEnabled = await userSession.clientProxy.isReportRoomSupported
        }
        
        let isSearchFieldFocused = context.$viewState.map(\.bindings.isSearchFieldFocused)
        let searchQuery = context.$viewState.map(\.bindings.searchQuery)
        let activeFilters = context.$viewState.map(\.bindings.filtersState.activeFilters)
        isSearchFieldFocused
            .combineLatest(searchQuery, activeFilters, spaceFilterSubject)
            .removeDuplicates { $0 == $1 }
            .sink { [weak self] isSearchFieldFocused, _, _, _ in
                guard let self else { return }
                // isSearchFieldFocused` is sometimes turning to true after cancelling the search. So to be extra sure we are updating the values correctly we read them directly in the next run loop, and we add a small delay if the value has changed
                let delay = isSearchFieldFocused == self.context.viewState.bindings.isSearchFieldFocused ? 0.0 : 0.05
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    self.updateFilter()
                }
            }
            .store(in: &cancellables)
        
        setupRoomListSubscriptions()
        
        updateRooms()
        
        setkaEmojiIndexTask = Task { [weak self] in
            await self?.loadSetkaEmojiIndexIfNeeded()
        }
        
        startPresencePolling()
        
        setupConnectionStatusSubscriptions()
        setupPlusSubscription()
        setupMessageSearchSubscriptions()
        Task { await loadOwnStatusEmojiAndPacks() }
    }
    
    // MARK: - Public
    
    override func process(viewAction: HomeScreenViewAction) {
        switch viewAction {
        case .selectRoom(let roomIdentifier):
            actionsSubject.send(.presentRoom(roomIdentifier: roomIdentifier))
        case .detachRoom(let roomIdentifier):
            actionsSubject.send(.detachRoom(roomIdentifier: roomIdentifier))
        case .showRoomDetails(let roomIdentifier):
            actionsSubject.send(.presentRoomDetails(roomIdentifier: roomIdentifier))
        case .leaveRoom(let roomIdentifier):
            startLeaveRoomProcess(roomID: roomIdentifier)
        case .confirmLeaveRoom(let roomIdentifier):
            Task { await leaveRoom(roomID: roomIdentifier) }
        case .reportRoom(let roomIdentifier):
            actionsSubject.send(.presentReportRoom(roomIdentifier: roomIdentifier))
        case .showSettings:
            actionsSubject.send(.presentSettingsScreen)
        case .setupRecovery:
            actionsSubject.send(.presentSecureBackupSettings)
        case .confirmRecoveryKey:
            actionsSubject.send(.presentRecoveryKeyScreen)
        case .resetEncryption:
            actionsSubject.send(.presentEncryptionResetScreen)
        case .skipRecoveryKeyConfirmation:
            state.securityBannerMode = .dismissed
        case .dismissNewSoundBanner:
            appSettings.hasSeenNewSoundBanner = true
        case .updateVisibleItemRange(let range):
            roomSummaryProvider?.updateVisibleRange(range)
            let rooms = state.visibleRooms
            let ids = range.compactMap { rooms.indices.contains($0) ? rooms[$0].id : nil }
            roomSummaryProvider?.subscribeToRoomIDs(ids)
            updateTypingSubscriptions(for: range)
        case .startChat:
            actionsSubject.send(.presentStartChatScreen)
        case .spaceFilters:
            toggleSpaceFilters()
        case .markRoomAsUnread(let roomIdentifier):
            Task {
                guard case let .joined(roomProxy) = await userSession.clientProxy.roomForIdentifier(roomIdentifier) else {
                    MXLog.error("Failed retrieving room for identifier: \(roomIdentifier)")
                    return
                }
                
                switch await roomProxy.flagAsUnread(true) {
                case .success:
                    analyticsService.trackInteraction(name: .MobileRoomListRoomContextMenuUnreadToggle)
                case .failure(let error):
                    MXLog.error("Failed marking room \(roomIdentifier) as unread with error: \(error)")
                }
            }
        case .markRoomAsRead(let roomIdentifier):
            Task {
                guard case let .joined(roomProxy) = await userSession.clientProxy.roomForIdentifier(roomIdentifier) else {
                    MXLog.error("Failed retrieving room for identifier: \(roomIdentifier)")
                    return
                }
                
                switch await roomProxy.flagAsUnread(false) {
                case .success:
                    analyticsService.trackInteraction(name: .MobileRoomListRoomContextMenuUnreadToggle)
                    
                    if case .failure(let error) = await roomProxy.markAsRead(receiptType: appSettings.sharePresence ? .read : .readPrivate) {
                        MXLog.error("Failed marking room \(roomIdentifier) as read with error: \(error)")
                    }
                case .failure(let error):
                    MXLog.error("Failed flagging room \(roomIdentifier) as read with error: \(error)")
                }
            }
        case .markRoomAsFavourite(let roomIdentifier, let isFavourite):
            Task {
                await markRoomAsFavourite(roomIdentifier, isFavourite: isFavourite)
            }
        case .acceptInvite(let roomIdentifier):
            Task {
                await acceptInvite(roomID: roomIdentifier)
            }
        case .declineInvite(let roomIdentifier):
            Task { await showDeclineInviteConfirmationAlert(roomID: roomIdentifier) }
        case .openStatusEmojiPicker:
            guard state.isPlusActive else { return }
            state.bindings.showStatusEmojiPicker = true
            Task { await loadOwnStatusEmojiAndPacks() }
        case .setOwnStatusEmoji(let mxc):
            guard state.isPlusActive else { return }
            Task { await saveOwnStatusEmoji(mxc) }
        case .refreshOnlineStories:
            refreshOnlineStories(force: true)
        case .selectOnlineStory(let roomIdentifier):
            actionsSubject.send(.presentRoom(roomIdentifier: roomIdentifier))
        case .openOwnStoryStub:
            userIndicatorController.submitIndicator(.init(title: UntranslatedL10n.screenHomeStoriesComingSoon, icon: \.info))
        case .applyFilterFromSwipe(let filter):
            applyFilterFromSwipe(filter)
        }
    }
    
    private func toggleSpaceFilters() {
        if spaceFilterSubject.value != nil {
            spaceFilterSubject.send(nil)
            return
        }
        
        state.bindings.spaceFiltersViewModel = ChatsSpaceFiltersScreenViewModel(spaceService: userSession.clientProxy.spaceService,
                                                                                mediaProvider: userSession.mediaProvider)
        
        state.bindings.spaceFiltersViewModel?.actionsPublisher.sink { [weak self] action in
            guard let self else { return }
            
            switch action {
            case .confirm(let spaceServiceFilter):
                spaceFilterSubject.send(spaceServiceFilter)
                state.bindings.spaceFiltersViewModel = nil
            case .cancel:
                state.bindings.spaceFiltersViewModel = nil
            }
        }
        .store(in: &cancellables)
    }
    
    // perphery: ignore - used in release mode
    func presentCrashedLastRunAlert() {
        // Delay setting the alert otherwise it automatically gets dismissed. Same as the force logout one.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            self.state.bindings.alertInfo = AlertInfo(id: UUID(),
                                                      title: L10n.crashDetectionDialogContent(InfoPlistReader.main.bundleDisplayName),
                                                      primaryButton: .init(title: L10n.actionNo, action: nil),
                                                      secondaryButton: .init(title: L10n.actionYes) { [weak self] in
                                                          self?.actionsSubject.send(.presentFeedbackScreen)
                                                      })
        }
    }
    
    // MARK: - Private
    
    private func updateFilter() {
        if state.shouldHideRoomList {
            roomSummaryProvider?.setFilter(.excludeAll)
            state.messageSearchHits = []
            state.isSearchingMessages = false
            Task { _ = await userSession.clientProxy.searchService.setQuery("") }
        } else {
            if state.bindings.isSearchFieldFocused {
                roomSummaryProvider?.setFilter(.search(query: state.bindings.searchQuery))
                scheduleMessageSearch(query: state.bindings.searchQuery)
            } else {
                state.messageSearchHits = []
                state.isSearchingMessages = false
                Task { _ = await userSession.clientProxy.searchService.setQuery("") }
                if let spaceFilter = spaceFilterSubject.value {
                    roomSummaryProvider?.setFilter(.rooms(roomsIDs: spaceFilter.descendants,
                                                          filters: state.bindings.filtersState.activeFilters.set))
                } else {
                    roomSummaryProvider?.setFilter(.all(filters: state.bindings.filtersState.activeFilters.set))
                }
            }
        }
    }
    
    /// Applies a filter change from the horizontal page swipe, seeding rooms from cache
    /// so the settled frame matches the adjacent preview (avoids a one-frame flash).
    private func applyFilterFromSwipe(_ filter: RoomListFilter) {
        guard state.bindings.filtersState.selectedFilter != filter else { return }
        state.bindings.filtersState.selectFilter(filter)
        if let cached = state.roomsByFilterCache[filter] {
            state.rooms = cached
            applyCachedSetkaProfiles(to: cached)
        } else {
            state.rooms = (0..<8).map { _ in .placeholder() }
        }
        // Push the Rust filter immediately; `activeFilters` sink also calls `updateFilter`,
        // but doing it here keeps the provider in sync with the seeded rooms.
        updateFilter()
        enrichSetkaRoomMetadata(for: state.rooms, force: false, presenceOnly: true)
    }
    
    /// Re-applies in-memory Setka profile decorations without network (emoji badges / status).
    private func applyCachedSetkaProfiles(to rooms: [HomeScreenRoom]) {
        var next = state.setkaRoomMetadata
        for room in rooms {
            guard room.isDirect,
                  let userID = room.directUserID else { continue }
            guard let cached = setkaProfileCacheByUserID[userID] else { continue }
            var entry = next[room.id] ?? SetkaRoomListMetadata()
            entry.badgeEmojiMxc = cached.badgeEmojiMxc
            entry.statusEmojiMxc = cached.statusEmojiMxc
            entry.colorHex = cached.colorHex
            entry.backgroundMxc = cached.backgroundMxc
            next[room.id] = entry
        }
        state.setkaRoomMetadata = next
    }
    
    private func scheduleMessageSearch(query: String) {
        messageSearchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            state.messageSearchHits = []
            state.isSearchingMessages = false
            messageSearchTask = Task { _ = await userSession.clientProxy.searchService.setQuery("") }
            return
        }
        state.isSearchingMessages = true
        messageSearchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled, let self else { return }
            _ = await userSession.clientProxy.searchService.setQuery(trimmed)
        }
    }
    
    private func setupMessageSearchSubscriptions() {
        userSession.clientProxy.searchService.resultsPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] results in
                guard let self else { return }
                guard state.bindings.isSearchFieldFocused,
                      !state.bindings.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    state.messageSearchHits = []
                    state.isSearchingMessages = false
                    return
                }
                state.messageSearchHits = results.prefix(30).map { result in
                    let summary = self.userSession.clientProxy.roomSummaryForIdentifier(result.roomID)
                    let message = SearchScreenMessage(result,
                                                      roomSummary: summary,
                                                      isOutgoing: result.sender.id == self.userSession.clientProxy.userID)
                    let previewText: String = {
                        if let preview = message.preview {
                            return String(preview.characters)
                        }
                        return message.roomName
                    }()
                    return HomeScreenMessageSearchHit(id: result.eventID,
                                                      roomID: result.roomID,
                                                      roomName: message.roomName,
                                                      preview: previewText)
                }
                state.isSearchingMessages = false
            }
            .store(in: &cancellables)
    }
    
    private func setupConnectionStatusSubscriptions() {
        userSession.clientProxy.homeserverReachabilityPublisher
            .combineLatest(userSession.clientProxy.loadingStatePublisher)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _, loadingState in
                guard let self else { return }
                if self.isAwaitingPostLoadSyncIdle, loadingState == .notLoading {
                    self.schedulePostLoadStatusReveal()
                } else {
                    self.refreshConnectionStatus()
                }
            }
            .store(in: &cancellables)
        
        // Initial paint — room list starts as skeletons.
        refreshConnectionStatus()
    }
    
    private func setupPlusSubscription() {
        state.isPlusActive = SetkaAppServices.shared.isPlusActive
        state.setkaStoriesEnabled = appSettings.setkaStoriesEnabled
        
        SetkaAppServices.shared.$isPlusActive
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isPlusActive in
                guard let self else { return }
                state.isPlusActive = isPlusActive
                if !isPlusActive {
                    state.bindings.showStatusEmojiPicker = false
                }
            }
            .store(in: &cancellables)
        
        appSettings.$setkaStoriesEnabled
            .receive(on: DispatchQueue.main)
            .weakAssign(to: \.state.setkaStoriesEnabled, on: self)
            .store(in: &cancellables)
        
        Task { await SetkaAppServices.shared.refreshPlusSubscription() }
    }
    
    /// Skeletons → Connecting immediately (don't wait for the SDK's sync-indicator delay).
    /// Loading while rooms are shown → Updating. Unreachable → Offline.
    /// Stories + «Чаты» only once the list is ready and sync is idle.
    private func refreshConnectionStatus() {
        let reachability = userSession.clientProxy.homeserverReachabilityPublisher.value
        let loadingState = userSession.clientProxy.loadingStatePublisher.value
        
        let nextStatus: HomeScreenConnectionStatus
        if reachability == .unreachable {
            nextStatus = .offline
        } else if state.roomListMode == .skeletons {
            nextStatus = .connecting
        } else if loadingState == .loading || isAwaitingPostLoadSyncIdle {
            nextStatus = .updating
        } else {
            nextStatus = .chats
        }
        
        guard nextStatus != state.connectionStatus else { return }
        withAnimation(.easeInOut(duration: 0.28)) {
            state.connectionStatus = nextStatus
        }
    }
    
    private func schedulePostLoadStatusReveal() {
        postLoadStatusRevealTask?.cancel()
        postLoadStatusRevealTask = Task { [weak self] in
            // Brief hold so «Обновление...» is visible before settling on «Чаты».
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled, let self else { return }
            await MainActor.run {
                self.isAwaitingPostLoadSyncIdle = false
                self.refreshConnectionStatus()
            }
        }
    }
    
    private func loadOwnStatusEmojiAndPacks() async {
        async let profileResult = setkaAPIService.getSetkaProfile(for: userSession.clientProxy.userID, isOwnUser: true)
        async let packsResult = setkaAPIService.getStickerPacks()
        
        if case .success(let profile) = await profileResult {
            // Header picker edits badge emoji (the field that sits next to the title / nickname).
            state.ownStatusEmojiMxc = profile.badgeEmojiMxc.flatMap { $0.isEmpty ? nil : $0 }
        }
        if case .success(let packs) = await packsResult {
            state.statusEmojiPacks = packs.filter { $0.kind == .emoji }
        }
    }
    
    private func saveOwnStatusEmoji(_ mxc: String?) async {
        var update = SetkaProfileUpdate(badgeEmojiMxc: mxc ?? "")
        if case .success(let profile) = await setkaAPIService.getSetkaProfile(for: userSession.clientProxy.userID, isOwnUser: true) {
            update = SetkaProfileUpdate(bio: profile.bio,
                                        color: profile.color,
                                        badgeEmojiMxc: mxc ?? "",
                                        statusEmojiMxc: profile.statusEmojiMxc,
                                        backgroundMxc: profile.backgroundMxc)
        }
        switch await setkaAPIService.updateSetkaProfile(update) {
        case .success(let profile):
            state.ownStatusEmojiMxc = profile.badgeEmojiMxc.flatMap { $0.isEmpty ? nil : $0 }
        case .failure(let error):
            MXLog.error("Failed updating badge emoji: \(error)")
        }
    }
    
    private func setupRoomListSubscriptions() {
        guard let roomSummaryProvider else {
            MXLog.error("Room summary provider unavailable")
            return
        }
        
        roomSummaryProvider.statePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                guard let self else { return }
                
                updateRoomListMode(with: state)
            }
            .store(in: &cancellables)
        
        roomSummaryProvider.roomListPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateRooms()
            }
            .store(in: &cancellables)
    }
    
    private func updateRoomListMode(with roomSummaryProviderState: RoomSummaryProviderState) {
        let isLoadingData = !roomSummaryProviderState.isLoaded
        let hasNoRooms = roomSummaryProviderState.isLoaded && roomSummaryProviderState.totalNumberOfRooms == 0
        
        var roomListMode = state.roomListMode
        if isLoadingData {
            roomListMode = .skeletons
        } else if hasNoRooms {
            roomListMode = .empty
        } else {
            roomListMode = .rooms
        }
        
        guard roomListMode != state.roomListMode else {
            return
        }
        
        if roomListMode == .rooms, state.roomListMode == .skeletons {
            analyticsService.signpost.finishTransaction(.cachedRoomList)
            isAwaitingPostLoadSyncIdle = true
        }
        
        state.roomListMode = roomListMode
        refreshConnectionStatus()
        
        MXLog.info("Received room summary provider update, setting view room list mode to \"\(state.roomListMode)\"")
        // Delay user profile detail loading until after the initial room list loads
        if roomListMode == .rooms {
            Task {
                await self.userSession.clientProxy.loadUserAvatarURL()
                await self.userSession.clientProxy.loadUserDisplayName()
            }
            let count = state.rooms.count
            if count > 0 {
                let range = 0..<min(count, SlidingSyncConstants.maximumVisibleRangeSize)
                roomSummaryProvider?.updateVisibleRange(range)
                roomSummaryProvider?.subscribeToRoomIDs(Array(state.rooms.prefix(range.count).map(\.id)))
            }
        }
        
        if roomListMode != .skeletons,
           userSession.clientProxy.loadingStatePublisher.value == .notLoading {
            schedulePostLoadStatusReveal()
        }
    }
    
    private func updateRooms() {
        guard let roomSummaryProvider else {
            MXLog.error("Room summary provider unavailable")
            return
        }
        
        var rooms = [HomeScreenRoom]()
        let seenInvites = appSettings.seenInvites
        let filter = state.bindings.filtersState.selectedFilter
        let summaries: [RoomSummary]
        switch filter {
        case .people:
            summaries = roomSummaryProvider.roomListPublisher.value
        case .rooms:
            summaries = roomSummaryProvider.roomListPublisher.value.filter { !$0.isPeopleListEntry && !$0.isSetkaChannel }
        default:
            summaries = roomSummaryProvider.roomListPublisher.value
        }
        
        for summary in summaries {
            let room = HomeScreenRoom(summary: summary,
                                      roomListActivityVisibility: appSettings.roomListActivityVisibility,
                                      seenInvites: seenInvites)
            rooms.append(room)
        }
        
        // Local pins (newest first) sit above the rest of the filtered list.
        let pinnedIDs = appSettings.pinnedRoomIDs(for: filter)
        let pinnedIDSet = Set(pinnedIDs)
        
        var roomsByID = Dictionary(rooms.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        var ordered = [HomeScreenRoom]()
        ordered.reserveCapacity(rooms.count)
        
        for pinnedID in pinnedIDs {
            guard var pinnedRoom = roomsByID.removeValue(forKey: pinnedID) else { continue }
            pinnedRoom.isPinned = true
            ordered.append(pinnedRoom)
        }
        
        for room in rooms where !pinnedIDSet.contains(room.id) {
            ordered.append(room)
        }
        
        state.rooms = ordered
        state.roomsByFilterCache[filter] = ordered
        if filter == .people {
            state.onlineStoryRooms = ordered.filter(\.isDirect)
        } else if state.onlineStoryRooms.isEmpty, let peopleRooms = state.roomsByFilterCache[.people] {
            state.onlineStoryRooms = peopleRooms.filter(\.isDirect)
        }
        applyCachedSetkaProfiles(to: ordered)
        enrichSetkaRoomMetadata(for: state.rooms, force: false)
    }
    
    private func refreshOnlineStories(force: Bool) {
        if force {
            SetkaPresenceService.shared.invalidateAll()
            setkaProfileCacheByUserID.removeAll()
            lastSetkaEnrichmentSignature = nil
            lastSetkaEnrichmentDate = .distantPast
            lastContactNamesFetchDate = .distantPast
        }
        enrichSetkaRoomMetadata(for: state.rooms, force: force)
    }

    private func startPresencePolling() {
        setkaPresencePollTask?.cancel()
        setkaPresencePollTask = Task { [weak self] in
            // Light idle loop — soft TTL in SetkaPresenceService is 90s, so most ticks are cache hits.
            let interval: TimeInterval = 75
            try? await Task.sleep(for: .seconds(interval))
            while !Task.isCancelled {
                guard let self else { return }
                // Skip while a room is open — RoomScreen owns that presence; home refreshes on return.
                // Also skip when the app is backgrounded.
                if state.selectedRoomID == nil,
                   UIApplication.shared.applicationState == .active {
                    refreshPresence(force: false)
                }
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    private func refreshPresence(force: Bool) {
        var rooms = state.rooms
        if !state.onlineStoryRooms.isEmpty {
            let seen = Set(rooms.map(\.id))
            rooms.append(contentsOf: state.onlineStoryRooms.filter { !seen.contains($0.id) })
        }
        enrichSetkaRoomMetadata(for: rooms, force: force, presenceOnly: true)
    }

    private func enrichSetkaRoomMetadata(for rooms: [HomeScreenRoom],
                                         force: Bool = false,
                                         presenceOnly: Bool = false) {
        let directRooms = rooms.compactMap { room -> (roomID: String, userID: String)? in
            guard room.isDirect,
                  let roomID = room.roomID,
                  let userID = room.directUserID else { return nil }
            return (roomID: roomID, userID: userID)
        }
        
        let signature = directRooms
            .sorted { ($0.roomID, $0.userID) < ($1.roomID, $1.userID) }
            .map { "\($0.roomID)|\($0.userID)" }
            .joined(separator: ",")
        
        let now = Date()
        if !force,
           !presenceOnly,
           signature == lastSetkaEnrichmentSignature,
           now.timeIntervalSince(lastSetkaEnrichmentDate) < minSetkaEnrichmentInterval {
            return
        }
        
        if !presenceOnly {
            lastSetkaEnrichmentSignature = signature
            lastSetkaEnrichmentDate = now
        }
        
        setkaEnrichmentTask?.cancel()
        setkaEnrichmentTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .milliseconds(force ? 30 : 150))
            guard !Task.isCancelled else { return }
            
            // Apply any soft-cached presence immediately so dots don't flash empty.
            applyPresenceSnapshot(directRooms: directRooms, onlineByUserID: [:], preferCache: true)
            
            let userIDs = directRooms.map(\.userID)
            let onlineByUserID = await SetkaPresenceService.shared.refresh(userIDs: userIDs,
                                                                           api: setkaAPIService,
                                                                           force: force)
            guard !Task.isCancelled else { return }
            applyPresenceSnapshot(directRooms: directRooms, onlineByUserID: onlineByUserID, preferCache: false)
            
            guard !presenceOnly else { return }
            await loadContactDisplayNamesIfNeeded(force: force)
            await enrichSetkaProfiles(directRooms: directRooms, force: force)
        }
    }

    private func loadContactDisplayNamesIfNeeded(force: Bool) async {
        let now = Date()
        if !force, now.timeIntervalSince(lastContactNamesFetchDate) < contactNamesCacheTTL {
            applyContactDisplayNames()
            return
        }

        lastContactNamesFetchDate = now
        switch await setkaAPIService.getContactList() {
        case .success(let contacts):
            contactDisplayNamesByRoomID = contacts.reduce(into: [:]) { result, contact in
                guard let name = contact.displayName?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                      !name.isEmpty else {
                    return
                }
                for key in SetkaContactHelper.roomIDLookupKeys(contact.roomID) {
                    result[key] = name
                }
            }
            SetkaAppServices.shared.setContactDisplayNames(contactDisplayNamesByRoomID)
            applyContactDisplayNames()
        case .failure:
            lastContactNamesFetchDate = .distantPast
        }
    }

    private func applyContactDisplayNames() {
        var next = state.setkaRoomMetadata
        let roomIDs = Set(state.rooms.map(\.id))

        for key in Array(next.keys) where !roomIDs.contains(key) {
            guard var entry = next[key], entry.contactDisplayName != nil else { continue }
            entry.contactDisplayName = nil
            next[key] = entry
        }

        for roomID in roomIDs {
            guard let name = SetkaContactHelper.contactDisplayName(from: contactDisplayNamesByRoomID, roomID: roomID) else {
                if var entry = next[roomID], entry.contactDisplayName != nil {
                    entry.contactDisplayName = nil
                    next[roomID] = entry
                }
                continue
            }
            var entry = next[roomID] ?? SetkaRoomListMetadata()
            entry.contactDisplayName = name
            next[roomID] = entry
        }

        state.setkaRoomMetadata = next
    }

    private func applyPresenceSnapshot(directRooms: [(roomID: String, userID: String)],
                                       onlineByUserID: [String: Bool],
                                       preferCache: Bool) {
        var next = state.setkaRoomMetadata
        let directIDs = Set(directRooms.map(\.roomID))
        
        for key in Array(next.keys) where !directIDs.contains(key) && !state.rooms.contains(where: { $0.id == key }) {
            next.removeValue(forKey: key)
        }
        
        for directRoom in directRooms {
            var entry = next[directRoom.roomID] ?? SetkaRoomListMetadata()
            if SetkaBotIdentity.isBotOrServiceUserID(directRoom.userID) {
                entry.isOnline = false
            } else if let isOnline = onlineByUserID[directRoom.userID] {
                entry.isOnline = isOnline
            } else if preferCache,
                      let cached = SetkaPresenceService.shared.lastKnownIsOnline(for: directRoom.userID) {
                entry.isOnline = cached
            }
            next[directRoom.roomID] = entry
        }
        
        state.setkaRoomMetadata = next
    }

    private func enrichSetkaProfiles(directRooms: [(roomID: String, userID: String)], force: Bool) async {
        await withTaskGroup(of: EnrichedSetkaListProfile?.self) { group in
            for directRoom in directRooms {
                if !force,
                   let cached = setkaProfileCacheByUserID[directRoom.userID],
                   Date().timeIntervalSince(cached.fetchedAt) < setkaProfileCacheTTL {
                    // Re-apply cached decorations so new rooms for a known user still get overlays.
                    var entry = state.setkaRoomMetadata[directRoom.roomID] ?? SetkaRoomListMetadata()
                    entry.badgeEmojiMxc = cached.badgeEmojiMxc
                    entry.statusEmojiMxc = cached.statusEmojiMxc
                    entry.colorHex = cached.colorHex
                    entry.backgroundMxc = cached.backgroundMxc
                    state.setkaRoomMetadata[directRoom.roomID] = entry
                    continue
                }
                group.addTask { [setkaAPIService] in
                    guard case .success(let profile) = await setkaAPIService.getSetkaProfile(for: directRoom.userID, isOwnUser: false) else {
                        return nil
                    }
                    let normalized = profile.normalized()
                    return EnrichedSetkaListProfile(roomID: directRoom.roomID,
                                                    userID: directRoom.userID,
                                                    badgeEmojiMxc: normalized.badgeEmojiMxc,
                                                    statusEmojiMxc: normalized.statusEmojiMxc,
                                                    colorHex: normalized.color,
                                                    backgroundMxc: normalized.backgroundMxc)
                }
            }
            
            for await result in group {
                guard !Task.isCancelled, let enriched = result else { continue }
                setkaProfileCacheByUserID[enriched.userID] = CachedSetkaListProfile(badgeEmojiMxc: enriched.badgeEmojiMxc,
                                                                                    statusEmojiMxc: enriched.statusEmojiMxc,
                                                                                    colorHex: enriched.colorHex,
                                                                                    backgroundMxc: enriched.backgroundMxc,
                                                                                    fetchedAt: Date())
                SetkaMediaWarmupService.shared.storeProfileDecoration(for: enriched.userID,
                                                                      statusEmojiMxc: enriched.statusEmojiMxc,
                                                                      badgeEmojiMxc: enriched.badgeEmojiMxc)
                var entry = state.setkaRoomMetadata[enriched.roomID] ?? SetkaRoomListMetadata()
                entry.badgeEmojiMxc = enriched.badgeEmojiMxc
                entry.statusEmojiMxc = enriched.statusEmojiMxc
                entry.colorHex = enriched.colorHex
                entry.backgroundMxc = enriched.backgroundMxc
                state.setkaRoomMetadata[enriched.roomID] = entry
            }
        }

        let wallpaperEntries = state.setkaRoomMetadata.values.map { ($0.backgroundMxc, $0.colorHex) }
        await SetkaMediaWarmupService.shared.warmRoomListBackgrounds(wallpaperEntries, mediaProvider: userSession.mediaProvider)
    }
    
    private func loadSetkaEmojiIndexIfNeeded(forceRefresh: Bool = false) async {
        guard forceRefresh || !hasLoadedSetkaEmojiIndex else {
            return
        }
        
        hasLoadedSetkaEmojiIndex = true
        switch await setkaAPIService.getStickerPacks() {
        case .success(let packs):
            var emojiByToken: [String: SetkaSticker] = [:]
            for pack in packs where pack.kind == .emoji {
                for sticker in pack.stickers {
                    emojiByToken[SetkaEmojiHelper.inlineEmojiToken(for: sticker)] = sticker
                }
            }
            state.setkaKnownEmojisByToken = emojiByToken
        case .failure(let error):
            MXLog.error("Failed loading Setka emoji packs for home preview: \(error.localizedDescription)")
        }
    }
    
    private func updateTypingSubscriptions(for range: Range<Int>) {
        guard let roomSummaryProvider else { return }
        
        let rooms = roomSummaryProvider.roomListPublisher.value
        guard !rooms.isEmpty else {
            lastTypingVisibleRoomIDs = []
            roomListTypingTracker.setVisibleRooms([])
            return
        }
        
        let lower = max(0, range.lowerBound)
        let upper = min(rooms.count, max(range.lowerBound, range.upperBound))
        guard lower < upper else {
            lastTypingVisibleRoomIDs = []
            roomListTypingTracker.setVisibleRooms([])
            return
        }
        
        let visible = rooms[lower..<upper].map { (id: $0.id, room: $0.room) }
        let visibleIDs = visible.map(\.id)
        guard visibleIDs != lastTypingVisibleRoomIDs else { return }
        lastTypingVisibleRoomIDs = visibleIDs
        roomListTypingTracker.setVisibleRooms(Array(visible))
    }
    
    private func markRoomAsFavourite(_ roomID: String, isFavourite: Bool) async {
        // Local Setka pins — Matrix favourite is intentionally unused until server sync lands.
        let filter = state.bindings.filtersState.selectedFilter
        
        if isFavourite {
            let didPin = appSettings.pinRoom(roomID, in: filter, isPlusActive: state.isPlusActive)
            if !didPin {
                userIndicatorController.submitIndicator(.init(title: UntranslatedL10n.errorPinLimitReached, icon: \.info))
                return
            }
        } else {
            appSettings.unpinRoom(roomID, in: filter)
        }
        
        updateRooms()
    }
    
    private static let leaveRoomLoadingID = "LeaveRoomLoading"
    
    private func startLeaveRoomProcess(roomID: String) {
        Task {
            defer {
                userIndicatorController.retractIndicatorWithId(Self.leaveRoomLoadingID)
            }
            userIndicatorController.submitIndicator(UserIndicator(id: Self.leaveRoomLoadingID, type: .modal, title: L10n.commonLoading, persistent: true))
            
            guard case let .joined(roomProxy) = await userSession.clientProxy.roomForIdentifier(roomID) else {
                state.bindings.alertInfo = AlertInfo(id: UUID(), title: L10n.errorUnknown)
                return
            }
            
            guard roomProxy.infoPublisher.value.joinedMembersCount > 1 else {
                state.bindings.leaveRoomAlertItem = LeaveRoomAlertItem(roomID: roomID,
                                                                       isDM: roomProxy.infoPublisher.value.isDM,
                                                                       state: roomProxy.infoPublisher.value.isPrivate ?? true ? .empty : .public)
                return
            }
            
            if !roomProxy.infoPublisher.value.isDM {
                if case let .success(ownMember) = await roomProxy.getMember(userID: roomProxy.ownUserID),
                   ownMember.role.isOwner {
                    await roomProxy.updateMembers()
                    var isLastOwner = true
                    for member in roomProxy.membersPublisher.value where member.userID != roomProxy.ownUserID && member.membership == .join {
                        if member.role.isOwner {
                            isLastOwner = false
                            break
                        }
                    }
                    
                    if isLastOwner {
                        state.bindings.alertInfo = .init(id: UUID(),
                                                         title: L10n.leaveRoomAlertSelectNewOwnerTitle,
                                                         message: L10n.leaveRoomAlertSelectNewOwnerSubtitle,
                                                         primaryButton: .init(title: L10n.actionCancel, role: .cancel, action: nil),
                                                         secondaryButton: .init(title: L10n.leaveRoomAlertSelectNewOwnerAction, role: .destructive) { [weak self] in
                                                             self?.actionsSubject.send(.transferOwnership(roomIdentifier: roomID))
                                                         })
                        return
                    }
                }
            }
            
            state.bindings.leaveRoomAlertItem = LeaveRoomAlertItem(roomID: roomID, isDM: roomProxy.infoPublisher.value.isDM, state: roomProxy.infoPublisher.value.isPrivate ?? true ? .private : .public)
        }
    }
    
    private func leaveRoom(roomID: String) async {
        defer {
            userIndicatorController.retractIndicatorWithId(Self.leaveRoomLoadingID)
        }
        userIndicatorController.submitIndicator(UserIndicator(id: Self.leaveRoomLoadingID, type: .modal, title: L10n.commonLeavingRoom, persistent: true))
        
        guard case let .joined(roomProxy) = await userSession.clientProxy.roomForIdentifier(roomID),
              case .success = await roomProxy.leaveRoom() else {
            state.bindings.alertInfo = AlertInfo(id: UUID(), title: L10n.errorUnknown)
            return
        }
        
        userIndicatorController.submitIndicator(UserIndicator(id: UUID().uuidString,
                                                              type: .toast,
                                                              title: L10n.commonCurrentUserLeftRoom,
                                                              icon: \.check))
        actionsSubject.send(.roomLeft(roomIdentifier: roomID))
    }
    
    // MARK: Invites
    
    private func acceptInvite(roomID: String) async {
        defer {
            userIndicatorController.retractIndicatorWithId(roomID)
        }
        
        userIndicatorController.submitIndicator(UserIndicator(id: roomID, type: .modal, title: L10n.commonLoading, persistent: true))
        
        guard case let .invited(roomProxy) = await userSession.clientProxy.roomForIdentifier(roomID) else {
            displayError()
            return
        }
        
        switch await userSession.clientProxy.joinRoom(roomID, via: []) {
        case .success:
            await finishAcceptInvite(roomProxy: roomProxy)
        case .failure(let error):
            switch error {
            case .invalidInvite:
                displayError(title: L10n.dialogTitleError, message: L10n.errorInvalidInvite)
            default:
                displayError()
            }
        }
    }
    
    private func finishAcceptInvite(roomProxy: InvitedRoomProxyProtocol) async {
        if roomProxy.info.isSpace {
            let spaceService = userSession.clientProxy.spaceService
            
            switch await spaceService.spaceRoomList(spaceID: roomProxy.id) {
            case .success(let spaceRoomListProxy):
                actionsSubject.send(.presentSpace(spaceRoomListProxy))
            case .failure(let error):
                MXLog.error("Failed to get the space room list after accepting invite: \(error)")
                displayError()
                return
            }
        } else {
            actionsSubject.send(.presentRoom(roomIdentifier: roomProxy.id))
        }
        
        analyticsService.trackJoinedRoom(isDM: roomProxy.info.isDirect,
                                         isSpace: roomProxy.info.isSpace,
                                         activeMemberCount: UInt(roomProxy.info.activeMembersCount))
        appSettings.seenInvites.remove(roomProxy.id)
    }
    
    private func showDeclineInviteConfirmationAlert(roomID: String) async {
        guard let room = state.rooms.first(where: { $0.id == roomID }) else {
            displayError()
            return
        }
        
        let roomPlaceholder = room.isDirect ? (room.inviter?.displayName ?? room.name) : room.name
        let title = room.isDirect ? L10n.screenInvitesDeclineDirectChatTitle : L10n.screenInvitesDeclineChatTitle
        let message = room.isDirect ? L10n.screenInvitesDeclineDirectChatMessage(roomPlaceholder) : L10n.screenInvitesDeclineChatMessage(roomPlaceholder)
        
        if await userSession.clientProxy.isReportRoomSupported, let userID = room.inviter?.id {
            state.bindings.alertInfo = .init(id: UUID(),
                                             title: title,
                                             message: message,
                                             primaryButton: .init(title: L10n.actionCancel, role: .cancel, action: nil),
                                             secondaryButton: .init(title: L10n.actionDeclineAndBlock, role: .destructive) { [weak self] in self?.declineAndBlockInvite(userID: userID, roomID: roomID) },
                                             verticalButtons: [.init(title: L10n.actionDecline) { [weak self] in Task { await self?.declineInvite(roomID: room.id) } }])
        } else {
            state.bindings.alertInfo = .init(id: UUID(),
                                             title: title,
                                             message: message,
                                             primaryButton: .init(title: L10n.actionCancel, role: .cancel, action: nil),
                                             secondaryButton: .init(title: L10n.actionDecline, role: .destructive) { [weak self] in Task { await self?.declineInvite(roomID: room.id) } })
        }
    }
    
    private func declineAndBlockInvite(userID: String, roomID: String) {
        actionsSubject.send(.presentDeclineAndBlock(userID: userID, roomID: roomID))
    }
    
    private func declineInvite(roomID: String) async {
        defer {
            userIndicatorController.retractIndicatorWithId(roomID)
        }
        
        userIndicatorController.submitIndicator(UserIndicator(id: roomID, type: .modal, title: L10n.commonLoading, persistent: true))
        
        guard case let .invited(roomProxy) = await userSession.clientProxy.roomForIdentifier(roomID) else {
            displayError()
            return
        }
        
        let result = await roomProxy.rejectInvitation()
        
        switch result {
        case .success:
            await notificationManager.removeDeliveredMessageNotifications(for: roomID) // Normally handled by the room flow, but that's never presented in this case.
            appSettings.seenInvites.remove(roomID)
        case .failure:
            displayError()
        }
    }
    
    private func displayError(title: String? = nil, message: String? = nil) {
        state.bindings.alertInfo = .init(id: UUID(),
                                         title: title ?? L10n.commonError,
                                         message: message ?? L10n.errorUnknown)
    }
}
