//
// Copyright 2025 Element Creations Ltd.
// Copyright 2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import AVKit
import Combine
import Compound
import SwiftState
import SwiftUI

enum UserSessionFlowCoordinatorAction {
    case logout
    case clearCache
    /// Logout and disable App Lock without any confirmation. The user forgot their PIN.
    case forceLogout
}

class UserSessionFlowCoordinator: FlowCoordinatorProtocol {
    enum HomeTab: Hashable { case chats, feed, spaces, contacts, search }
    
    private let navigationRootCoordinator: NavigationRootCoordinator
    private let navigationTabCoordinator: NavigationTabCoordinator<HomeTab>
    private let appLockService: AppLockServiceProtocol
    private let flowParameters: CommonFlowParameters
    
    private var userSession: UserSessionProtocol {
        flowParameters.userSession
    }
    
    private let onboardingFlowCoordinator: OnboardingFlowCoordinator
    private let onboardingStackCoordinator: NavigationStackCoordinator
    private let chatsTabFlowCoordinator: ChatsTabFlowCoordinator
    private let chatsTabDetails: NavigationTabCoordinator<HomeTab>.TabDetails
    private let spacesTabFlowCoordinator: SpacesTabFlowCoordinator
    private let spacesTabDetails: NavigationTabCoordinator<HomeTab>.TabDetails
    
    // periphery:ignore - retaining purpose
    private var settingsFlowCoordinator: SettingsFlowCoordinator?
    
    private let contactsTabFlowCoordinator: ContactsTabFlowCoordinator
    private let contactsTabDetails: NavigationTabCoordinator<HomeTab>.TabDetails

    private let feedTabFlowCoordinator: FeedTabFlowCoordinator?
    private let feedTabNavigationStackCoordinator: NavigationStackCoordinator?
    private let feedTabDetails: NavigationTabCoordinator<HomeTab>.TabDetails?
    
    private let searchScreenCoordinator: SearchScreenCoordinator?
    private let searchTabNavigationStackCoordinator: NavigationStackCoordinator?
    private let searchTabDetails: NavigationTabCoordinator<HomeTab>.TabDetails?
    
    private var setkaLoginStackCoordinator: NavigationStackCoordinator?
    
    enum State: StateType {
        /// The state machine hasn't started.
        case initial
        /// The root screen for this flow.
        case tabBar
        /// Showing the settings screen.
        case settingsScreen
    }
    
    enum Event: EventType {
        /// The flow is being started.
        case start
        
        /// Request presentation of the settings screen.
        case showSettingsScreen
        /// The settings screen has been dismissed.
        case dismissedSettingsScreen
    }
    
    private let stateMachine: StateMachine<State, Event>
    private var cancellables: Set<AnyCancellable> = []
    
    private let actionsSubject: PassthroughSubject<UserSessionFlowCoordinatorAction, Never> = .init()
    var actionsPublisher: AnyPublisher<UserSessionFlowCoordinatorAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    init(isNewLogin: Bool,
         navigationRootCoordinator: NavigationRootCoordinator,
         appLockService: AppLockServiceProtocol,
         flowParameters: CommonFlowParameters) {
        self.navigationRootCoordinator = navigationRootCoordinator
        self.appLockService = appLockService
        self.flowParameters = flowParameters
        
        navigationTabCoordinator = NavigationTabCoordinator()
        navigationRootCoordinator.setRootCoordinator(navigationTabCoordinator)
        
        let chatsSplitCoordinator = NavigationSplitCoordinator(placeholderCoordinator: PlaceholderScreenCoordinator(hideBrandChrome: flowParameters.appSettings.hideBrandChrome))
        chatsTabFlowCoordinator = ChatsTabFlowCoordinator(isNewLogin: isNewLogin,
                                                          navigationSplitCoordinator: chatsSplitCoordinator,
                                                          flowParameters: flowParameters)
        chatsTabDetails = .init(tag: HomeTab.chats, title: L10n.screenHomeTabChats, icon: \.chat, selectedIcon: \.chatSolid)
        chatsTabDetails.navigationSplitCoordinator = chatsSplitCoordinator

        let isSetkaSession = SetkaServer.isSetkaHomeserver(flowParameters.userSession.clientProxy.userIDServerName)
        if isSetkaSession {
            let feedStackCoordinator = NavigationStackCoordinator()
            feedTabNavigationStackCoordinator = feedStackCoordinator
            feedTabFlowCoordinator = FeedTabFlowCoordinator(navigationStackCoordinator: feedStackCoordinator,
                                                            flowParameters: flowParameters)
            let feedDetails = NavigationTabCoordinator<HomeTab>.TabDetails(tag: HomeTab.feed,
                                                                           title: UntranslatedL10n.screenHomeTabChannels,
                                                                           icon: \.threads,
                                                                           selectedIcon: \.threadsSolid)
            feedDetails.navigationStackCoordinator = feedStackCoordinator
            feedTabDetails = feedDetails
        } else {
            feedTabNavigationStackCoordinator = nil
            feedTabFlowCoordinator = nil
            feedTabDetails = nil
        }
        
        let spacesSplitCoordinator = NavigationSplitCoordinator(placeholderCoordinator: PlaceholderScreenCoordinator(hideBrandChrome: flowParameters.appSettings.hideBrandChrome))
        spacesTabFlowCoordinator = SpacesTabFlowCoordinator(navigationSplitCoordinator: spacesSplitCoordinator,
                                                            flowParameters: flowParameters)
        spacesTabDetails = .init(tag: HomeTab.spaces, title: L10n.screenHomeTabSpaces, icon: \.space, selectedIcon: \.spaceSolid)
        spacesTabDetails.navigationSplitCoordinator = spacesSplitCoordinator
        
        let contactsStackCoordinator = NavigationStackCoordinator()
        contactsTabFlowCoordinator = ContactsTabFlowCoordinator(navigationStackCoordinator: contactsStackCoordinator,
                                                                flowParameters: flowParameters)
        contactsTabDetails = .init(tag: HomeTab.contacts, title: UntranslatedL10n.screenHomeTabContacts, icon: \.user, selectedIcon: \.userSolid)
        
        let searchCoordinator = SearchScreenCoordinator(parameters: .init(roomSummaryProvider: flowParameters.userSession.clientProxy.alternateRoomSummaryProvider,
                                                                          clientProxy: flowParameters.userSession.clientProxy,
                                                                          mediaProvider: flowParameters.userSession.mediaProvider))
        let searchStackCoordinator = NavigationStackCoordinator()
        searchStackCoordinator.setRootCoordinator(searchCoordinator)
        
        searchScreenCoordinator = searchCoordinator
        searchTabNavigationStackCoordinator = searchStackCoordinator
        searchTabDetails = .init(tag: HomeTab.search, title: UntranslatedL10n.screenHomeTabSearch, icon: \.search, selectedIcon: \.search, isSearch: true)
        
        onboardingStackCoordinator = NavigationStackCoordinator()
        onboardingFlowCoordinator = OnboardingFlowCoordinator(isNewLogin: isNewLogin,
                                                              appLockService: appLockService,
                                                              navigationStackCoordinator: onboardingStackCoordinator,
                                                              flowParameters: flowParameters)
        
        var tabs: [NavigationTabCoordinator<HomeTab>.Tab] = [
            .init(coordinator: chatsSplitCoordinator, details: chatsTabDetails)
        ]
        if let feedTabNavigationStackCoordinator, let feedTabDetails {
            tabs.append(.init(coordinator: feedTabNavigationStackCoordinator, details: feedTabDetails))
        }
        tabs.append(.init(coordinator: spacesSplitCoordinator, details: spacesTabDetails))
        tabs.append(.init(coordinator: contactsStackCoordinator, details: contactsTabDetails))
        if let searchTabNavigationStackCoordinator, let searchTabDetails {
            tabs.append(.init(coordinator: searchTabNavigationStackCoordinator, details: searchTabDetails))
        }
        navigationTabCoordinator.setTabs(tabs)
        
        stateMachine = flowParameters.stateMachineFactory.makeUserSessionFlowStateMachine(state: .initial)
        configureStateMachine()
        
        setupObservers()
        configureTabContextMenus()
    }
    
    func start(animated: Bool) {
        stateMachine.tryEvent(.start)
    }

    private func openPlusShopChat() {
        guard !isOpeningPlusShop else { return }
        isOpeningPlusShop = true
        let client = flowParameters.userSession.clientProxy
        let userID = SetkaPlusShopBot.userID
        Task { @MainActor in
            defer { isOpeningPlusShop = false }
            let roomID: String?
            if case .success(let existing) = client.directRoomForUserID(userID), let existing, !existing.isEmpty {
                roomID = existing
            } else if case .success(let created) = await client.createDirectRoom(with: userID, expectedRoomName: "Сетка Плюс") {
                roomID = created
            } else {
                roomID = nil
            }
            guard let roomID else { return }
            handleAppRoute(.room(roomID: roomID, via: []), animated: true)
        }
    }
    
    func stop() {
        chatsTabFlowCoordinator.stop()
        contactsTabFlowCoordinator.stop()
    }
    
    func handleAppRoute(_ appRoute: AppRoute, animated: Bool) {
        MXLog.info("Handling app route: \(appRoute)")
        
        switch appRoute {
        case .accountProvisioningLink, .oAuthCallback:
            break // We always ignore these flows when logged in.
        case .settings, .chatBackupSettings:
            if ProcessInfo.processInfo.isiOSAppOnMac, flowParameters.windowManager.secondaryWindowsEnabled {
                startSettingsFlow(detached: true)
            } else {
                if stateMachine.state != .settingsScreen {
                    stateMachine.tryEvent(.showSettingsScreen)
                }
                settingsFlowCoordinator?.handleAppRoute(appRoute, animated: animated)
            }
        case .call(let roomID, let isVoiceCall):
            Task { await presentCallScreen(roomID: roomID, isVoiceCall: isVoiceCall) }
        case .setkaSharedPack(let token):
            SetkaAppServices.shared.openSharedPack(token: token)
        case .setkaPlusPaymentReturn(let paymentReturn):
            SetkaAppServices.shared.handlePlusPaymentReturn(paymentReturn)
        case .roomList, .room, .roomAlias, .childRoom, .childRoomAlias,
             .roomDetails, .roomMemberDetails, .userProfile,
             .event, .eventOnRoomAlias, .childEvent, .childEventOnRoomAlias,
             .share, .transferOwnership, .thread, .globalSearch:
            clearPresentedSheets(animated: animated) // Make sure the presented route is visible.
            chatsTabFlowCoordinator.handleAppRoute(appRoute, animated: animated)
            if navigationTabCoordinator.selectedTab != .chats {
                navigationTabCoordinator.selectedTab = .chats
            }
        case .search:
            if searchTabNavigationStackCoordinator != nil {
                navigationTabCoordinator.selectedTab = .search
            } else {
                clearPresentedSheets(animated: animated)
                chatsTabFlowCoordinator.handleAppRoute(.globalSearch, animated: animated)
                if navigationTabCoordinator.selectedTab != .chats {
                    navigationTabCoordinator.selectedTab = .chats
                }
            }
        }
    }
    
    func clearRoute(animated: Bool) {
        clearPresentedSheets(animated: animated)
        chatsTabFlowCoordinator.clearRoute(animated: animated)
    }
    
    /// Clearing routes is more complicated than it first seems. When passing routes
    /// to the chats flow we can't clear all routes as e.g. childRoom/childEvent etc
    /// expect to push into the existing stack. But we do need to hide any sheets that
    /// might cover up the presented route. BUT! We probably shouldn't dismiss onboarding
    /// or verification flows until they're complete… This needs more thought before we
    /// codify it all into the state machine.
    private func clearPresentedSheets(animated: Bool) {
        switch stateMachine.state {
        case .initial, .tabBar:
            break
        case .settingsScreen:
            navigationTabCoordinator.setSheetCoordinator(nil, animated: animated)
        }
    }
    
    func isDisplayingRoomScreen(withRoomID roomID: String) -> Bool {
        guard navigationTabCoordinator.selectedTab == .chats else { return false }
        return chatsTabFlowCoordinator.isDisplayingRoomScreen(withRoomID: roomID)
    }
    
    // MARK: - Private
    
    private func configureStateMachine() {
        stateMachine.addRoutes(event: .start, transitions: [.initial => .tabBar]) { [weak self] _ in
            guard let self else { return }
            
            chatsTabFlowCoordinator.start()
            feedTabFlowCoordinator?.start()
            spacesTabFlowCoordinator.start()
            contactsTabFlowCoordinator.start()
            presentSetkaLoginGateThenOnboarding()
        }
        
        stateMachine.addRoutes(event: .showSettingsScreen, transitions: [.tabBar => .settingsScreen]) { [weak self] _ in
            self?.startSettingsFlow(detached: false)
        }
        stateMachine.addRoutes(event: .dismissedSettingsScreen, transitions: [.settingsScreen => .tabBar]) { [weak self] _ in
            self?.settingsFlowCoordinator = nil
        }
        
        stateMachine.addErrorHandler { context in
            fatalError("Unexpected transition: \(context)")
        }
    }
    
    // MARK: Tab bar menus
    
    private func configureTabContextMenus() {
        chatsTabDetails.contextMenu = { [weak self] in self?.chatsTabMenu() ?? [] }
        feedTabDetails?.contextMenu = { [weak self] in self?.feedTabMenu() ?? [] }
        // The TikTok-style pager must keep the bar pinned; it looked broken when it collapsed over videos.
        feedTabDetails?.minimizesTabBarOnScroll = false
        spacesTabDetails.contextMenu = { [weak self] in self?.spacesTabMenu() ?? [] }
        contactsTabDetails.contextMenu = { [weak self] in self?.contactsTabMenu() ?? [] }
    }
    
    /// Selects `tab` before running a menu action so the result is always visible.
    private func tabMenuItem(_ title: String, systemImage: String, tab: HomeTab, isSelected: Bool = false, handler: @escaping () -> Void) -> TabBarMenuItem {
        TabBarMenuItem(title: title, systemImage: systemImage, isSelected: isSelected) { [weak self] in
            self?.navigationTabCoordinator.selectedTab = tab
            handler()
        }
    }
    
    private func chatsTabMenu() -> [TabBarMenuSection] {
        let foldersStore = SetkaChatFoldersStore.shared
        let folders = foldersStore.folders.map { folder in
            tabMenuItem(folder.title, systemImage: "folder", tab: .chats, isSelected: folder.id == foldersStore.selectedFolderID) {
                foldersStore.select(folderID: folder.id)
            }
        }
        let actions = [
            tabMenuItem(UntranslatedL10n.screenHomeTabMenuNewChat, systemImage: "square.and.pencil", tab: .chats) { [weak self] in
                self?.chatsTabFlowCoordinator.presentStartChat(animated: true)
            },
            tabMenuItem(UntranslatedL10n.screenHomeTabMenuReadAll, systemImage: "checkmark.message", tab: .chats) { [weak self] in
                guard let self else { return }
                Task { await self.flowParameters.userSession.clientProxy.markAllRoomsAsRead() }
            },
            tabMenuItem(UntranslatedL10n.screenHomeTabMenuEditFolders, systemImage: "folder.badge.gearshape", tab: .chats) {
                NotificationCenter.default.post(name: .setkaShowChatFoldersEditor, object: nil)
            }
        ]
        return [TabBarMenuSection(items: folders), TabBarMenuSection(items: actions)]
    }
    
    private func feedTabMenu() -> [TabBarMenuSection] {
        guard let feedTabFlowCoordinator else { return [] }
        let tabs = SetkaFeedTab.allCases.map { feedTab in
            let (title, image) = switch feedTab {
            case .recommended: (UntranslatedL10n.screenHomeFeedTabRecommended, "sparkles")
            case .subscriptions: (UntranslatedL10n.screenHomeFeedTabSubscriptions, "heart.text.square")
            case .channels: (UntranslatedL10n.screenHomeFeedTabChannels, "megaphone")
            }
            return tabMenuItem(title, systemImage: image, tab: .feed, isSelected: feedTabFlowCoordinator.selectedFeedTab == feedTab) {
                feedTabFlowCoordinator.selectFeedTab(feedTab)
            }
        }
        let search = tabMenuItem(UntranslatedL10n.screenHomeFeedSearch, systemImage: "magnifyingglass", tab: .feed) {
            feedTabFlowCoordinator.openSearch()
        }
        return [TabBarMenuSection(items: tabs), TabBarMenuSection(items: [search])]
    }
    
    private func spacesTabMenu() -> [TabBarMenuSection] {
        [TabBarMenuSection(items: [tabMenuItem(L10n.actionCreateSpace, systemImage: "plus.square.on.square", tab: .spaces) { [weak self] in
            self?.spacesTabFlowCoordinator.presentCreateSpace()
        }])]
    }
    
    private func contactsTabMenu() -> [TabBarMenuSection] {
        [TabBarMenuSection(items: [
            tabMenuItem(UntranslatedL10n.screenHomeTabMenuNewContact, systemImage: "person.badge.plus", tab: .contacts) { [weak self] in
                self?.contactsTabFlowCoordinator.showAddContact()
            },
            tabMenuItem(UntranslatedL10n.screenHomeTabMenuFindFriends, systemImage: "person.crop.rectangle.stack", tab: .contacts) { [weak self] in
                self?.contactsTabFlowCoordinator.syncPhonebook()
            },
            tabMenuItem(UntranslatedL10n.screenHomeTabMenuInvite, systemImage: "square.and.arrow.up", tab: .contacts) { [weak self] in
                self?.contactsTabFlowCoordinator.shareInviteLink()
            }
        ])]
    }
    
    private var isOpeningPlusShop = false

    private func setupObservers() {
        NotificationCenter.default.publisher(for: .setkaOpenPlusShop)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.openPlusShopChat()
            }
            .store(in: &cancellables)

        chatsTabFlowCoordinator.actionsPublisher
            .sink { [weak self] action in
                guard let self else { return }
                switch action {
                case .switchToChatsTab:
                    navigationTabCoordinator.selectedTab = .chats
                case .showSettings:
                    handleAppRoute(.settings, animated: true)
                case .showChatBackupSettings:
                    handleAppRoute(.chatBackupSettings, animated: true)
                case .sessionVerification(let flow):
                    presentSessionVerificationScreen(flow: flow)
                case .showCallScreen(let roomProxy, let isVoiceCall):
                    presentCallScreen(roomProxy: roomProxy, voiceOnly: isVoiceCall)
                case .hideCallScreenOverlay:
                    hideCallScreenOverlay()
                case .logout:
                    Task { await self.runLogoutFlow() }
                }
            }
            .store(in: &cancellables)
        
        setupContactsTabObserver()
        setupFeedTabObserver()
        setupSearchScreenObserver()
        observeIncomingCalls()
        
        spacesTabFlowCoordinator.actionsPublisher
            .sink { [weak self] action in
                guard let self else { return }
                switch action {
                case .presentCallScreen(let roomProxy, let isVoiceCall):
                    presentCallScreen(roomProxy: roomProxy, voiceOnly: isVoiceCall)
                case .verifyUser(let userID):
                    presentSessionVerificationScreen(flow: .userInitiator(userID: userID))
                case .showSettings:
                    handleAppRoute(.settings, animated: true)
                }
            }
            .store(in: &cancellables)
        
        userSession.sessionSecurityStatePublisher
            .map(\.verificationState)
            .filter { $0 != .unknown }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                
                attemptStartingOnboarding()
                setupSessionVerificationRequestsObserver()
            }
            .store(in: &cancellables)
        
        let reachabilityNotificationID = "io.element.elementx.reachability.notification"
        userSession.clientProxy.homeserverReachabilityPublisher.removeDuplicates()
            .combineLatest(flowParameters.appMediator.networkMonitor.reachabilityPublisher.removeDuplicates())
            .receive(on: DispatchQueue.main)
            .sink { [weak self] homeserverReachability, networkReachability in
                MXLog.info("Homeserver reachability: \(homeserverReachability)")
                
                guard let self else { return }
                switch (networkReachability, homeserverReachability) {
                case (.reachable, .reachable):
                    flowParameters.userIndicatorController.retractIndicatorWithId(reachabilityNotificationID)
                case (.reachable, .unreachable):
                    flowParameters.userIndicatorController.submitIndicator(.init(id: reachabilityNotificationID,
                                                                                 title: L10n.commonServerUnreachable,
                                                                                 persistent: true))
                case (.unreachable, _):
                    flowParameters.userIndicatorController.submitIndicator(.init(id: reachabilityNotificationID,
                                                                                 title: L10n.commonOffline,
                                                                                 persistent: true))
                }
            }
            .store(in: &cancellables)
        
        onboardingFlowCoordinator.actions
            .sink { [weak self] action in
                guard let self else { return }
                
                switch action {
                case .requestPresentation(let animated):
                    navigationTabCoordinator.setFullScreenCoverCoordinator(onboardingStackCoordinator, animated: animated)
                case .dismiss:
                    navigationTabCoordinator.setFullScreenCoverCoordinator(nil)
                case .logoutConfirmed:
                    actionsSubject.send(.logout)
                }
            }
            .store(in: &cancellables)
        
        flowParameters.elementCallService.actions
            .receive(on: DispatchQueue.main)
            .sink { [weak self] action in
                switch action {
                case .endCall:
                    self?.dismissCallScreenIfNeeded()
                default:
                    break
                }
            }
            .store(in: &cancellables)
    }

    private func setupContactsTabObserver() {
        contactsTabFlowCoordinator.actionsPublisher
            .sink { [weak self] action in
                guard let self else { return }
                switch action {
                case .openRoom(let roomID):
                    handleAppRoute(.room(roomID: roomID, via: []), animated: true)
                case .showSettings:
                    handleAppRoute(.settings, animated: true)
                }
            }
            .store(in: &cancellables)
    }

    private func setupFeedTabObserver() {
        feedTabFlowCoordinator?.actionsPublisher
            .sink { [weak self] action in
                guard let self else { return }
                switch action {
                case .showSettings:
                    handleAppRoute(.settings, animated: true)
                case .startChat:
                    navigationTabCoordinator.selectedTab = .chats
                    chatsTabFlowCoordinator.presentStartChat(animated: true)
                case .presentCallScreen(let roomProxy, let isVoiceCall):
                    presentCallScreen(roomProxy: roomProxy, voiceOnly: isVoiceCall)
                case .sessionVerification(let flow):
                    presentSessionVerificationScreen(flow: flow)
                }
            }
            .store(in: &cancellables)
    }
    
    private func setupSearchScreenObserver() {
        searchScreenCoordinator?.actionsPublisher
            .sink { [weak self] action in
                guard let self else { return }
                switch action {
                case .presentRoom(let roomID, let eventID):
                    if let eventID {
                        handleAppRoute(.event(eventID: eventID, roomID: roomID, via: []), animated: true)
                    } else {
                        handleAppRoute(.room(roomID: roomID, via: []), animated: true)
                    }
                case .cancel:
                    navigationTabCoordinator.selectedTab = navigationTabCoordinator.previousTab == .search ? .chats : navigationTabCoordinator.previousTab ?? .chats
                }
            }
            .store(in: &cancellables)
    }
    
    // MARK: - Setka S/Key login gate
    
    private func presentSetkaLoginGateThenOnboarding() {
        guard let recoveryService = SetkaAppServices.shared.serverRecoveryService,
              recoveryService.isEnabledForSession else {
            attemptStartingOnboarding()
            return
        }

        Task { [weak self] in
            guard let self else { return }
            await waitForNetworkConnectivity()
            await userSession.clientProxy.waitForHomeserverReachability()
            switch await recoveryService.evaluateLoginRecovery() {
            case .proceedWithoutFreshKey:
                SetkaAppServices.shared.analyticsService?.trackEvent(SetkaAnalyticsEvents.loginSkeySilentSuccess)
                SetkaAppServices.shared.analyticsService?.trackSession()
                flowParameters.appSettings.hasRunIdentityConfirmationOnboarding = true
                attemptStartingOnboarding()
            case .proceedWithFreshKey:
                SetkaAppServices.shared.analyticsService?.trackEvent(SetkaAnalyticsEvents.loginSkeySilentSuccess)
                if recoveryService.shouldPublishFreshKeyAfterLogin() {
                    await recoveryService.publishFreshRecoveryKeyAfterLogin()
                    recoveryService.markFreshKeyPublished()
                }
                SetkaAppServices.shared.analyticsService?.trackSession()
                flowParameters.appSettings.hasRunIdentityConfirmationOnboarding = true
                attemptStartingOnboarding()
            case .needsVerification:
                presentSetkaLoginVerificationScreen(recoveryService: recoveryService)
            }
        }
    }

    private func presentSetkaLoginVerificationScreen(recoveryService: SetkaServerRecoveryService) {
        let stack = NavigationStackCoordinator()
        let coordinator = SetkaLoginVerificationScreenCoordinator(recoveryService: recoveryService)
        coordinator.actions
            .sink { [weak self] action in
                guard let self else { return }
                switch action {
                case .finished:
                    finishSetkaLoginGate()
                case .useEmojiVerification:
                    presentSetkaLoginEmojiVerification(on: stack, recoveryService: recoveryService)
                case .useRecoveryKey:
                    presentSetkaLoginRecoveryKey(on: stack, recoveryService: recoveryService)
                }
            }
            .store(in: &cancellables)
        
        stack.setRootCoordinator(coordinator)
        setkaLoginStackCoordinator = stack
        navigationTabCoordinator.setFullScreenCoverCoordinator(stack, animated: false)
    }
    
    private func presentSetkaLoginEmojiVerification(on stack: NavigationStackCoordinator,
                                                    recoveryService: SetkaServerRecoveryService) {
        guard let sessionVerificationController = userSession.clientProxy.sessionVerificationController else {
            MXLog.error("Setka S/Key emoji verification unavailable: no session verification controller")
            flowParameters.userIndicatorController.submitIndicator(.init(title: UntranslatedL10n.screenSetkaLoginVerificationEmojiUnavailable))
            return
        }

        let parameters = SessionVerificationScreenCoordinatorParameters(sessionVerificationControllerProxy: sessionVerificationController,
                                                                        flow: .deviceInitiator,
                                                                        appSettings: flowParameters.appSettings,
                                                                        mediaProvider: userSession.mediaProvider)
        let coordinator = SessionVerificationScreenCoordinator(parameters: parameters)
        coordinator.actions
            .sink { [weak self] action in
                guard let self else { return }
                switch action {
                case .done:
                    stack.setFullScreenCoverCoordinator(nil)
                    Task { await self.completeSetkaLoginFallback(.emoji, recoveryService: recoveryService) }
                }
            }
            .store(in: &cancellables)

        let fallbackStack = NavigationStackCoordinator()
        fallbackStack.setRootCoordinator(coordinator)
        stack.setFullScreenCoverCoordinator(fallbackStack, animated: true)
    }

    private func presentSetkaLoginRecoveryKey(on stack: NavigationStackCoordinator,
                                              recoveryService: SetkaServerRecoveryService) {
        let parameters = SecureBackupRecoveryKeyScreenCoordinatorParameters(secureBackupController: userSession.clientProxy.secureBackupController,
                                                                            userIndicatorController: flowParameters.userIndicatorController,
                                                                            isModallyPresented: true,
                                                                            forcedMode: .fixRecovery,
                                                                            storeConfirmedKeyForSetkaLogin: true,
                                                                            dismissOnlyOnCancel: true)
        let coordinator = SecureBackupRecoveryKeyScreenCoordinator(parameters: parameters)
        coordinator.actions
            .sink { [weak self] action in
                guard let self else { return }
                switch action {
                case .complete:
                    stack.setFullScreenCoverCoordinator(nil)
                    Task { await self.completeSetkaLoginFallback(.recoveryKey, recoveryService: recoveryService) }
                case .cancelled:
                    stack.setFullScreenCoverCoordinator(nil)
                }
            }
            .store(in: &cancellables)

        let fallbackStack = NavigationStackCoordinator()
        fallbackStack.setRootCoordinator(coordinator)
        stack.setFullScreenCoverCoordinator(fallbackStack, animated: true)
    }
    
    private func completeSetkaLoginFallback(_ method: SetkaLoginVerificationFallbackMethod,
                                            recoveryService: SetkaServerRecoveryService) async {
        switch await recoveryService.completeFallbackAndSync(method: method) {
        case .success:
            finishSetkaLoginGate()
        case .failure(let error):
            MXLog.error("Setka S/Key fallback failed: \(error)")
            flowParameters.userIndicatorController.submitIndicator(.init(title: UntranslatedL10n.screenSetkaLoginVerificationFallbackFailed))
        }
    }

    private func waitForNetworkConnectivity() async {
        let networkMonitor = flowParameters.appMediator.networkMonitor
        guard networkMonitor.reachabilityPublisher.value != .reachable else { return }

        for await reachability in networkMonitor.reachabilityPublisher.values {
            if reachability == .reachable {
                return
            }
        }
    }
    
    private func finishSetkaLoginGate() {
        navigationTabCoordinator.setFullScreenCoverCoordinator(nil, animated: true)
        setkaLoginStackCoordinator = nil
        flowParameters.appSettings.hasRunIdentityConfirmationOnboarding = true
        SetkaAppServices.shared.analyticsService?.trackSession()
        Task {
            if let recoveryService = SetkaAppServices.shared.serverRecoveryService,
               recoveryService.shouldPublishFreshKeyAfterLogin() {
                await recoveryService.publishFreshRecoveryKeyAfterLogin()
                recoveryService.markFreshKeyPublished()
            }
            attemptStartingOnboarding()
            await promptThreePIDIfNeeded()
        }
    }

    private func promptThreePIDIfNeeded() async {
        let api = SetkaAPIService(clientProxy: userSession.clientProxy)
        let threePids = await (try? api.getThreePids().get()) ?? []
        if threePids.contains(where: { $0.medium == .email }) {
            return
        }
        let suggested = await api.suggestedAccountEmail()
        await MainActor.run {
            NotificationCenter.default.post(name: .setkaPromptThreePID,
                                            object: nil,
                                            userInfo: suggested.map { ["email": $0] })
        }
    }
    
    // MARK: - Onboarding
    
    private func attemptStartingOnboarding() {
        MXLog.info("Attempting to start onboarding")
        
        if onboardingFlowCoordinator.shouldStart {
            clearRoute(animated: false)
            onboardingFlowCoordinator.start()
        }
    }
    
    // MARK: - Settings
    
    private func startSettingsFlow(detached: Bool) {
        let navigationStackCoordinator = NavigationStackCoordinator()
        let coordinator = SettingsFlowCoordinator(appLockService: appLockService,
                                                  isInSecondaryWindow: detached,
                                                  navigationStackCoordinator: navigationStackCoordinator,
                                                  flowParameters: flowParameters)
        
        coordinator.actions.sink { [weak self] action in
            guard let self else { return }
            
            switch action {
            case .dismiss:
                navigationTabCoordinator.setSheetCoordinator(nil)
            case .clearCache:
                actionsSubject.send(.clearCache)
            case .runLogoutFlow:
                Task {
                    self.navigationTabCoordinator.setSheetCoordinator(nil)
                    
                    // The sheet needs to be dismissed before the alert can be shown
                    try await Task.sleep(for: .milliseconds(100))
                    await self.runLogoutFlow()
                }
            case .forceLogout:
                actionsSubject.send(.forceLogout)
            case .openRoom(let roomID):
                navigationTabCoordinator.setSheetCoordinator(nil)
                handleAppRoute(.room(roomID: roomID, via: []), animated: true)
            }
        }
        .store(in: &cancellables)
        
        coordinator.handleAppRoute(.settings, animated: false)
        
        if detached {
            flowParameters.windowManager.registerCoordinator(navigationStackCoordinator,
                                                             flowCoordinator: coordinator,
                                                             forWindowType: .settings)
        } else {
            settingsFlowCoordinator = coordinator
            
            navigationTabCoordinator.setSheetCoordinator(navigationStackCoordinator) { [weak self] in
                self?.stateMachine.tryEvent(.dismissedSettingsScreen)
            }
        }
    }
    
    // MARK: - Session Verification
    
    private func setupSessionVerificationRequestsObserver() {
        userSession.clientProxy.sessionVerificationController?.actions
            .receive(on: DispatchQueue.main)
            .sink { [weak self] action in
                guard let self, case .receivedVerificationRequest(let details) = action else {
                    return
                }
                
                MXLog.info("Received session verification request")
                
                if details.senderProfile.userID == userSession.clientProxy.userID {
                    presentSessionVerificationScreen(flow: .deviceResponder(requestDetails: details))
                } else {
                    presentSessionVerificationScreen(flow: .userResponder(requestDetails: details))
                }
            }
            .store(in: &cancellables)
    }
    
    private func presentSessionVerificationScreen(flow: SessionVerificationScreenFlow) {
        guard let sessionVerificationController = userSession.clientProxy.sessionVerificationController else {
            fatalError("The sessionVerificationController should aways be valid at this point")
        }
        
        let navigationStackCoordinator = NavigationStackCoordinator()
        
        let parameters = SessionVerificationScreenCoordinatorParameters(sessionVerificationControllerProxy: sessionVerificationController,
                                                                        flow: flow,
                                                                        appSettings: flowParameters.appSettings,
                                                                        mediaProvider: userSession.mediaProvider)
        
        let coordinator = SessionVerificationScreenCoordinator(parameters: parameters)
        
        coordinator.actions
            .sink { [weak self] action in
                switch action {
                case .done:
                    self?.navigationTabCoordinator.setSheetCoordinator(nil)
                }
            }
            .store(in: &cancellables)
        
        navigationStackCoordinator.setRootCoordinator(coordinator)
        
        navigationTabCoordinator.setSheetCoordinator(navigationStackCoordinator)
    }
    
    // MARK: - Calls
    
    private var presentedIncomingCallRoomID: String?
    private var presentedIncomingCallName = ""
    private var presentedIncomingCallIsVoice = false
    private var incomingCallEvaluationTask: Task<Void, Never>?
    private var incomingCallRoomInfoCancellable: AnyCancellable?
    /// Calls that must not ring in-app: declined ones and those already running at launch. Cleared once the call ends.
    private var silencedCallRoomIDs = Set<String>()
    private var lastCallKitIncomingRoomID: String?
    private var incomingCallObservationStartDate = Date.now
    /// The first loaded room list may already contain a call. Those must not ring again.
    private var didSeedExistingCalls = false
    
    private func observeIncomingCalls() {
        incomingCallObservationStartDate = .now
        userSession.clientProxy.roomSummaryProvider.roomListPublisher
            .combineLatest(flowParameters.elementCallService.ongoingCallRoomIDPublisher,
                           flowParameters.elementCallService.incomingCallRoomIDPublisher)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] rooms, ongoingCallRoomID, callKitIncomingRoomID in
                self?.evaluateIncomingCalls(rooms: rooms,
                                            ongoingCallRoomID: ongoingCallRoomID,
                                            callKitIncomingRoomID: callKitIncomingRoomID)
            }
            .store(in: &cancellables)
        
        NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.handOffIncomingCallToSystem()
            }
            .store(in: &cancellables)
    }
    
    private func evaluateIncomingCalls(rooms: [RoomSummary],
                                       ongoingCallRoomID: String?,
                                       callKitIncomingRoomID: String?) {
        updateSilencedCalls(rooms: rooms, callKitIncomingRoomID: callKitIncomingRoomID)
        
        // One-to-one chats use the system phone UI. Group calls arrive as notifications.
        let candidates = rooms.filter { summary in
            summary.hasOngoingCall
                && summary.ringsAsPhoneCall
                && !silencedCallRoomIDs.contains(summary.id)
                && summary.id != ongoingCallRoomID
                && summary.id != callKitIncomingRoomID
        }
        
        incomingCallEvaluationTask?.cancel()
        incomingCallEvaluationTask = Task { [weak self] in
            guard let self else { return }
            
            // Prefer system CallKit UI when it is already ringing.
            if let callKitIncomingRoomID,
               self.presentedIncomingCallRoomID == callKitIncomingRoomID {
                await MainActor.run { self.dismissIncomingCallScreen() }
                return
            }
            
            if let presentedIncomingCallRoomID = self.presentedIncomingCallRoomID {
                let stillRinging = candidates.contains { $0.id == presentedIncomingCallRoomID }
                if !stillRinging {
                    await MainActor.run { self.dismissIncomingCallScreen() }
                }
                return
            }
            
            guard callKitIncomingRoomID == nil else { return }
            guard ongoingCallRoomID == nil else { return }
            
            for summary in candidates {
                guard !Task.isCancelled else { return }
                if await self.presentIncomingCandidate(summary) {
                    return
                }
            }
        }
    }
    
    private func updateSilencedCalls(rooms: [RoomSummary], callKitIncomingRoomID: String?) {
        let roomsWithCalls = Set(rooms.lazy.filter(\.hasOngoingCall).map(\.id))
        silencedCallRoomIDs.formIntersection(roomsWithCalls)
        if !didSeedExistingCalls {
            let listHasLoaded = !rooms.isEmpty || Date.now.timeIntervalSince(incomingCallObservationStartDate) > 8
            if listHasLoaded {
                didSeedExistingCalls = true
                silencedCallRoomIDs.formUnion(roomsWithCalls)
            }
        }
        // Declining in CallKit leaves the call running for the caller; don't follow up with the in-app screen.
        if let lastCallKitIncomingRoomID, lastCallKitIncomingRoomID != callKitIncomingRoomID {
            silencedCallRoomIDs.insert(lastCallKitIncomingRoomID)
        }
        lastCallKitIncomingRoomID = callKitIncomingRoomID
    }
    
    /// In the foreground the banner rings. In the background CallKit shows the system screen.
    private func presentIncomingCandidate(_ summary: RoomSummary) async -> Bool {
        guard case let .joined(roomProxy) = await userSession.clientProxy.roomForIdentifier(summary.id) else {
            return false
        }
        
        roomProxy.subscribeToRoomInfoUpdates()
        let info = roomProxy.infoPublisher.value
        let ownUserID = userSession.clientProxy.userID
        guard info.hasRoomCall, !info.activeRoomCallParticipants.contains(ownUserID) else {
            return false
        }
        
        let isVoiceCall = summary.activeCallIntent == .audio
        let inForeground = await MainActor.run { UIApplication.shared.applicationState == .active }
        if inForeground {
            await MainActor.run {
                presentIncomingCallScreen(summary: summary, roomProxy: roomProxy, isVoiceCall: isVoiceCall)
            }
            return true
        }
        
        let reported = flowParameters.elementCallService.reportIncomingDirectCall(roomID: summary.id,
                                                                                  roomDisplayName: summary.name,
                                                                                  isVoiceCall: isVoiceCall)
        if !reported {
            await MainActor.run {
                presentIncomingCallScreen(summary: summary, roomProxy: roomProxy, isVoiceCall: isVoiceCall)
            }
        }
        return true
    }
    
    private func presentIncomingCallScreen(summary: RoomSummary,
                                           roomProxy: JoinedRoomProxyProtocol,
                                           isVoiceCall: Bool) {
        guard presentedIncomingCallRoomID == nil else { return }
        guard navigationTabCoordinator.fullScreenCoverCoordinator == nil else { return }
        guard navigationTabCoordinator.overlayCoordinator == nil else { return }
        
        presentedIncomingCallRoomID = summary.id
        presentedIncomingCallName = summary.name
        presentedIncomingCallIsVoice = isVoiceCall
        MXLog.info("Presenting in-app incoming call UI for room \(summary.id)")
        
        let coordinator = SetkaIncomingCallCoordinator(parameters: .init(roomID: summary.id,
                                                                         roomName: summary.name,
                                                                         avatar: summary.avatar,
                                                                         isVoiceCall: isVoiceCall,
                                                                         mediaProvider: userSession.mediaProvider))
        
        coordinator.actionsPublisher
            .sink { [weak self] action in
                guard let self else { return }
                switch action {
                case .accept(let roomID, let isVoiceCall):
                    dismissIncomingCallScreen()
                    Task { await self.presentCallScreen(roomID: roomID, isVoiceCall: isVoiceCall) }
                case .decline:
                    silencedCallRoomIDs.insert(summary.id)
                    dismissIncomingCallScreen()
                }
            }
            .store(in: &cancellables)
        
        incomingCallRoomInfoCancellable = roomProxy.infoPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] info in
                guard let self, presentedIncomingCallRoomID == summary.id else { return }
                let ownUserID = userSession.clientProxy.userID
                if !info.hasRoomCall || info.activeRoomCallParticipants.contains(ownUserID) {
                    dismissIncomingCallScreen()
                }
            }
        
        navigationTabCoordinator.setOverlayCoordinator(coordinator, presentationMode: .fullScreen) { [weak self] in
            guard let self else { return }
            // Still set here only when the user dismissed the cover themselves, which counts as declining.
            if let presentedIncomingCallRoomID {
                silencedCallRoomIDs.insert(presentedIncomingCallRoomID)
            }
            presentedIncomingCallRoomID = nil
            incomingCallRoomInfoCancellable = nil
        }
    }
    
    /// Locking the phone while the banner is up should become the system call screen.
    private func handOffIncomingCallToSystem() {
        guard let roomID = presentedIncomingCallRoomID else { return }
        let reported = flowParameters.elementCallService.reportIncomingDirectCall(roomID: roomID,
                                                                                  roomDisplayName: presentedIncomingCallName,
                                                                                  isVoiceCall: presentedIncomingCallIsVoice)
        if reported {
            dismissIncomingCallScreen()
        }
    }
    
    private func dismissIncomingCallScreen() {
        incomingCallRoomInfoCancellable = nil
        presentedIncomingCallRoomID = nil
        if navigationTabCoordinator.overlayCoordinator is SetkaIncomingCallCoordinator {
            navigationTabCoordinator.setOverlayCoordinator(nil)
        }
    }
    
    private func presentCallScreen(roomID: String, isVoiceCall: Bool) async {
        guard case let .joined(roomProxy) = await userSession.clientProxy.roomForIdentifier(roomID) else {
            return
        }
        
        presentCallScreen(roomProxy: roomProxy, voiceOnly: isVoiceCall)
    }
    
    private func presentCallScreen(roomProxy: JoinedRoomProxyProtocol, voiceOnly: Bool) {
        guard flowParameters.ongoingCallRoomIDPublisher.value != roomProxy.id else {
            MXLog.info("Returning to existing call.")
            (navigationTabCoordinator.overlayCoordinator as? SetkaNativeCallCoordinator)?.expand()
            return
        }

        let coordinator = SetkaNativeCallCoordinator(clientProxy: userSession.clientProxy,
                                                     roomProxy: roomProxy,
                                                     voiceOnly: voiceOnly,
                                                     mediaProvider: userSession.mediaProvider)
        coordinator.actions
            .sink { [weak self] action in
                guard let self else { return }
                switch action {
                case .dismiss:
                    navigationTabCoordinator.setOverlayCoordinator(nil)
                    flowParameters.elementCallService.tearDownCallSession()
                }
            }
            .store(in: &cancellables)

        navigationTabCoordinator.setOverlayCoordinator(coordinator, animated: true)
        Task {
            await flowParameters.elementCallService.setupCallSession(roomID: roomProxy.id,
                                                                     roomDisplayName: roomProxy.infoPublisher.value.displayName ?? roomProxy.id)
        }
        flowParameters.analytics.track(screen: .RoomCall)
    }

    private func hideCallScreenOverlay() {
        // Navigation used to tear the overlay down, which hung up the native call
        // and left call buttons hidden for that room. Collapse to the pill instead.
        if let call = navigationTabCoordinator.overlayCoordinator as? SetkaNativeCallCoordinator {
            call.minimize()
            return
        }
        dismissCallScreenIfNeeded()
    }
    
    private func dismissCallScreenIfNeeded() {
        guard navigationTabCoordinator.overlayCoordinator is SetkaNativeCallCoordinator else {
            return
        }
        
        navigationTabCoordinator.setOverlayCoordinator(nil)
    }
    
    // MARK: - Logout
    
    private func runLogoutFlow() async {
        let secureBackupController = userSession.clientProxy.secureBackupController
        
        guard case let .success(isLastDevice) = await userSession.clientProxy.isOnlyDeviceLeft() else {
            navigationRootCoordinator.alertInfo = .init(id: .init())
            return
        }
        
        guard isLastDevice else {
            navigationRootCoordinator.alertInfo = .init(id: .init(),
                                                        title: L10n.screenSignoutConfirmationDialogTitle,
                                                        message: L10n.screenSignoutConfirmationDialogContent,
                                                        primaryButton: .init(title: L10n.screenSignoutConfirmationDialogSubmit, role: .destructive) { [weak self] in
                                                            self?.actionsSubject.send(.logout)
                                                        })
            return
        }
        
        guard secureBackupController.recoveryState.value == .enabled else {
            navigationRootCoordinator.alertInfo = .init(id: .init(),
                                                        title: L10n.screenSignoutRecoveryDisabledTitle,
                                                        message: L10n.screenSignoutRecoveryDisabledSubtitle,
                                                        primaryButton: .init(title: L10n.screenSignoutConfirmationDialogSubmit, role: .destructive) { [weak self] in
                                                            self?.actionsSubject.send(.logout)
                                                        }, secondaryButton: .init(title: L10n.commonSettings, role: .cancel) { [weak self] in
                                                            self?.chatsTabFlowCoordinator.handleAppRoute(.chatBackupSettings, animated: true)
                                                        })
            return
        }
        
        guard secureBackupController.keyBackupState.value == .enabled else {
            navigationRootCoordinator.alertInfo = .init(id: .init(),
                                                        title: L10n.screenSignoutKeyBackupDisabledTitle,
                                                        message: L10n.screenSignoutKeyBackupDisabledSubtitle,
                                                        primaryButton: .init(title: L10n.screenSignoutConfirmationDialogSubmit, role: .destructive) { [weak self] in
                                                            self?.actionsSubject.send(.logout)
                                                        }, secondaryButton: .init(title: L10n.commonSettings, role: .cancel) { [weak self] in
                                                            self?.chatsTabFlowCoordinator.handleAppRoute(.chatBackupSettings, animated: true)
                                                        })
            return
        }
        
        presentSecureBackupLogoutConfirmationScreen()
    }
    
    private func presentSecureBackupLogoutConfirmationScreen() {
        let coordinator = SecureBackupLogoutConfirmationScreenCoordinator(parameters: .init(secureBackupController: userSession.clientProxy.secureBackupController,
                                                                                            homeserverReachabilityPublisher: userSession.clientProxy.homeserverReachabilityPublisher))
        
        coordinator.actions
            .sink { [weak self] action in
                guard let self else { return }
                
                switch action {
                case .cancel:
                    navigationTabCoordinator.setSheetCoordinator(nil)
                case .settings:
                    chatsTabFlowCoordinator.handleAppRoute(.chatBackupSettings, animated: true)
                    navigationTabCoordinator.setSheetCoordinator(nil)
                case .logout:
                    actionsSubject.send(.logout)
                }
            }
            .store(in: &cancellables)
        
        navigationTabCoordinator.setSheetCoordinator(coordinator, animated: true)
    }
}
