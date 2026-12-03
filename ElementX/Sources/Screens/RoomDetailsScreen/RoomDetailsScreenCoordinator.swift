//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI

struct SetkaRoomInfoTimelineServices {
    let mediaPlayerProvider: MediaPlayerProviderProtocol
    let appMediator: AppMediatorProtocol
    let emojiProvider: EmojiProviderProtocol
    let linkMetadataProvider: LinkMetadataProviderProtocol
    let timelineControllerFactory: TimelineControllerFactoryProtocol
}

struct RoomDetailsScreenCoordinatorParameters {
    let roomProxy: JoinedRoomProxyProtocol
    let userSession: UserSessionProtocol
    let analyticsService: AnalyticsServiceProtocol
    let userIndicatorController: UserIndicatorControllerProtocol
    let notificationSettings: NotificationSettingsProxyProtocol
    let attributedStringBuilder: AttributedStringBuilderProtocol
    let appSettings: AppSettings
    var timelineServices: SetkaRoomInfoTimelineServices?
}

enum RoomDetailsScreenCoordinatorAction {
    case leftRoom
    case presentRoomMembersList
    case presentRecipientDetails(userID: String)
    case presentRoomDetailsEditScreen
    case presentNotificationSettingsScreen
    case presentInviteUsersScreen
    case presentInviteToNewRoom(invitee: UserProfileProxy)
    case presentPollsHistory
    case presentRolesAndPermissionsScreen
    case presentCall(isVoiceCall: Bool)
    case presentPinnedEventsTimeline
    case presentMediaEventsTimeline
    case presentKnockingRequestsListScreen
    case presentSecurityAndPrivacyScreen
    case presentReportRoomScreen
    case transferOwnership
    case focusEvent(eventID: String, threadRootEventID: String?, pin: Bool)
    case forwardMessage(MessageForwardingItem)
    case editPoll(pollStartID: String, poll: Poll, timelineController: TimelineControllerProtocol)
    case displayUser(userID: String)
}

final class RoomDetailsScreenCoordinator: CoordinatorProtocol {
    private var viewModel: RoomDetailsScreenViewModelProtocol
    private let parameters: RoomDetailsScreenCoordinatorParameters
    private let isSpace: Bool
    private let setkaAPIService: SetkaAPIService
    private let embeddedPages = SetkaRoomInfoEmbeddedPages()
    private var mediaCoordinator: MediaEventsTimelineScreenCoordinator?
    private var filesGalleryCoordinator: MediaEventsTimelineScreenCoordinator?
    private var pinnedCoordinator: PinnedEventsTimelineScreenCoordinator?
    private var pollsCoordinator: RoomPollsHistoryScreenCoordinator?
    private var pollsTimelineController: TimelineControllerProtocol?
    private var pinnedTimelineController: TimelineControllerProtocol?
    
    private let actionsSubject: PassthroughSubject<RoomDetailsScreenCoordinatorAction, Never> = .init()
    private var cancellables = Set<AnyCancellable>()
    
    var actions: AnyPublisher<RoomDetailsScreenCoordinatorAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    init(parameters: RoomDetailsScreenCoordinatorParameters) {
        self.parameters = parameters
        isSpace = parameters.roomProxy.infoPublisher.value.isSpace
        setkaAPIService = SetkaAPIService(clientProxy: parameters.userSession.clientProxy)
        viewModel = RoomDetailsScreenViewModel(roomProxy: parameters.roomProxy,
                                               userSession: parameters.userSession,
                                               analyticsService: parameters.analyticsService,
                                               userIndicatorController: parameters.userIndicatorController,
                                               notificationSettingsProxy: parameters.notificationSettings,
                                               attributedStringBuilder: parameters.attributedStringBuilder,
                                               appSettings: parameters.appSettings,
                                               setkaAPIService: setkaAPIService)
        if parameters.timelineServices != nil {
            embeddedPages.loadPage = { [weak self] page in
                Task { @MainActor in
                    await self?.buildEmbedded(page: page)
                }
            }
        }
    }
    
    // MARK: - Public
    
    func start() {
        viewModel.actions
            .sink { [weak self] action in
                guard let self else { return }
                
                switch action {
                case .requestMemberDetailsPresentation:
                    actionsSubject.send(.presentRoomMembersList)
                case .requestInvitePeoplePresentation:
                    actionsSubject.send(.presentInviteUsersScreen)
                case .requestInviteToNewRoomPresentation(let invitee):
                    actionsSubject.send(.presentInviteToNewRoom(invitee: invitee))
                case .leftRoom:
                    actionsSubject.send(.leftRoom)
                case .requestEditDetailsPresentation:
                    actionsSubject.send(.presentRoomDetailsEditScreen)
                case .requestNotificationSettingsPresentation:
                    actionsSubject.send(.presentNotificationSettingsScreen)
                case .requestPollsHistoryPresentation:
                    actionsSubject.send(.presentPollsHistory)
                case .requestRolesAndPermissionsPresentation:
                    actionsSubject.send(.presentRolesAndPermissionsScreen)
                case .startCall(let isVoiceCall):
                    actionsSubject.send(.presentCall(isVoiceCall: isVoiceCall))
                case .displayPinnedEventsTimeline:
                    actionsSubject.send(.presentPinnedEventsTimeline)
                case .displayMediaEventsTimeline:
                    actionsSubject.send(.presentMediaEventsTimeline)
                case .displayKnockingRequests:
                    actionsSubject.send(.presentKnockingRequestsListScreen)
                case .displaySecurityAndPrivacy:
                    actionsSubject.send(.presentSecurityAndPrivacyScreen)
                case .requestRecipientDetailsPresentation(let userID):
                    actionsSubject.send(.presentRecipientDetails(userID: userID))
                case .displayReportRoom:
                    actionsSubject.send(.presentReportRoomScreen)
                case .transferOwnership:
                    actionsSubject.send(.transferOwnership)
                }
            }
            .store(in: &cancellables)
    }
    
    func stop() {
        viewModel.stop()
        mediaCoordinator?.stop()
        filesGalleryCoordinator?.stop()
        pinnedCoordinator?.stop()
    }
    
    func toPresentable() -> AnyView {
        if isSpace {
            AnyView(SpaceSettingsScreen(context: viewModel.context))
        } else {
            AnyView(RoomDetailsScreen(context: viewModel.context,
                                      setkaAPIService: setkaAPIService,
                                      embeddedPages: embeddedPages))
        }
    }

    @MainActor
    private func buildEmbedded(page: Int) async {
        guard let services = parameters.timelineServices else {
            embeddedPages.fail(page)
            return
        }
        let roomProxy = parameters.roomProxy
        let userSession = parameters.userSession
        let userID = userSession.clientProxy.userID
        let timelineItemFactory = RoomTimelineItemFactory(userID: userID,
                                                          attributedStringBuilder: AttributedStringBuilder(mentionBuilder: MentionBuilder()),
                                                          stateEventStringBuilder: RoomStateEventStringBuilder(userID: userID))
        switch page {
        case 0:
            await buildGallery(page: 0,
                               mode: .media,
                               services: services,
                               roomProxy: roomProxy,
                               userSession: userSession,
                               timelineItemFactory: timelineItemFactory)
        case 1:
            await buildGallery(page: 1,
                               mode: .files,
                               services: services,
                               roomProxy: roomProxy,
                               userSession: userSession,
                               timelineItemFactory: timelineItemFactory)
        case 2:
            await buildPinned(services: services,
                              roomProxy: roomProxy,
                              userSession: userSession,
                              timelineItemFactory: timelineItemFactory)
        case 3:
            buildPolls(services: services, roomProxy: roomProxy, userSession: userSession, timelineItemFactory: timelineItemFactory)
        default:
            await MainActor.run { embeddedPages.fail(page) }
        }
    }

    @MainActor
    private func buildGallery(page: Int,
                              mode: MediaEventsTimelineScreenMode,
                              services: SetkaRoomInfoTimelineServices,
                              roomProxy: JoinedRoomProxyProtocol,
                              userSession: UserSessionProtocol,
                              timelineItemFactory: RoomTimelineItemFactoryProtocol) async {
        let allowed: [TimelineAllowedMessageType] = mode == .media ? [.image, .video] : [.file, .audio]
        guard case let .success(timelineController) = await services.timelineControllerFactory.buildMessageFilteredTimelineController(focus: .live,
                                                                                                                                      allowedMessageTypes: allowed,
                                                                                                                                      presentation: .mediaFilesScreen,
                                                                                                                                      roomProxy: roomProxy,
                                                                                                                                      timelineItemFactory: timelineItemFactory,
                                                                                                                                      mediaProvider: userSession.mediaProvider) else {
            await MainActor.run { embeddedPages.fail(page) }
            return
        }
        let coordinator = MediaEventsTimelineScreenCoordinator(parameters: .init(roomProxy: roomProxy,
                                                                                 mediaTimelineController: timelineController,
                                                                                 filesTimelineController: timelineController,
                                                                                 userSession: userSession,
                                                                                 mediaPlayerProvider: services.mediaPlayerProvider,
                                                                                 appMediator: services.appMediator,
                                                                                 appSettings: parameters.appSettings,
                                                                                 analytics: parameters.analyticsService,
                                                                                 emojiProvider: services.emojiProvider,
                                                                                 linkMetadataProvider: services.linkMetadataProvider,
                                                                                 userIndicatorController: parameters.userIndicatorController,
                                                                                 timelineControllerFactory: services.timelineControllerFactory,
                                                                                 embeddedScreenMode: mode))
        coordinator.actions.sink { [weak self] action in
            guard let self else { return }
            switch action {
            case .viewInRoomTimeline(let itemID):
                guard let eventID = itemID.eventID else { return }
                actionsSubject.send(.focusEvent(eventID: eventID, threadRootEventID: nil, pin: false))
            case .displayMessageForwarding(let item):
                actionsSubject.send(.forwardMessage(item))
            }
        }
        .store(in: &cancellables)
        if mode == .media {
            mediaCoordinator = coordinator
        } else {
            filesGalleryCoordinator = coordinator
        }
        let view = coordinator.embeddedView(mode: mode)
        await MainActor.run { embeddedPages.store(page, view: view) }
    }

    @MainActor
    private func buildPinned(services: SetkaRoomInfoTimelineServices,
                             roomProxy: JoinedRoomProxyProtocol,
                             userSession: UserSessionProtocol,
                             timelineItemFactory: RoomTimelineItemFactoryProtocol) async {
        guard case let .success(timelineController) = await services.timelineControllerFactory.buildPinnedEventsTimelineController(roomProxy: roomProxy,
                                                                                                                                   timelineItemFactory: timelineItemFactory,
                                                                                                                                   mediaProvider: userSession.mediaProvider) else {
            await MainActor.run { embeddedPages.fail(2) }
            return
        }
        pinnedTimelineController = timelineController
        let coordinator = PinnedEventsTimelineScreenCoordinator(parameters: .init(roomProxy: roomProxy,
                                                                                  timelineController: timelineController,
                                                                                  userSession: userSession,
                                                                                  mediaPlayerProvider: services.mediaPlayerProvider,
                                                                                  appMediator: services.appMediator,
                                                                                  appSettings: parameters.appSettings,
                                                                                  analytics: parameters.analyticsService,
                                                                                  emojiProvider: services.emojiProvider,
                                                                                  linkMetadataProvider: services.linkMetadataProvider,
                                                                                  timelineControllerFactory: services.timelineControllerFactory,
                                                                                  userIndicatorController: parameters.userIndicatorController))
        coordinator.start()
        coordinator.actions.sink { [weak self] action in
            guard let self else { return }
            switch action {
            case .dismiss:
                break
            case .displayUser(let userID):
                actionsSubject.send(.displayUser(userID: userID))
            case .displayMessageForwarding(let forwardingItem):
                actionsSubject.send(.forwardMessage(forwardingItem))
            case .displayRoomScreenWithFocussedPin(let eventID, let threadRootEventID):
                actionsSubject.send(.focusEvent(eventID: eventID, threadRootEventID: threadRootEventID, pin: true))
            case .presentLocationViewer, .presentLiveLocationViewer:
                break
            }
        }
        .store(in: &cancellables)
        pinnedCoordinator = coordinator
        let view = coordinator.embeddedView()
        await MainActor.run { embeddedPages.store(2, view: view) }
    }

    @MainActor
    private func buildPolls(services: SetkaRoomInfoTimelineServices,
                            roomProxy: JoinedRoomProxyProtocol,
                            userSession: UserSessionProtocol,
                            timelineItemFactory: RoomTimelineItemFactoryProtocol) {
        let timelineController = services.timelineControllerFactory.buildTimelineController(roomProxy: roomProxy,
                                                                                            initialFocussedEventID: nil,
                                                                                            timelineItemFactory: timelineItemFactory,
                                                                                            mediaProvider: userSession.mediaProvider)
        pollsTimelineController = timelineController
        let coordinator = RoomPollsHistoryScreenCoordinator(parameters: .init(pollInteractionHandler: PollInteractionHandler(analyticsService: parameters.analyticsService,
                                                                                                                             timelineController: timelineController),
                                                                              timelineController: timelineController,
                                                                              userIndicatorController: parameters.userIndicatorController))
        coordinator.start()
        coordinator.actions.sink { [weak self] action in
            guard let self else { return }
            switch action {
            case .editPoll(let pollStartID, let poll):
                actionsSubject.send(.editPoll(pollStartID: pollStartID, poll: poll, timelineController: timelineController))
            }
        }
        .store(in: &cancellables)
        pollsCoordinator = coordinator
        let view = coordinator.embeddedView()
        Task { @MainActor in
            embeddedPages.store(3, view: view)
        }
    }
}

final class SetkaRoomInfoEmbeddedPages: ObservableObject {
    static let placeholder = SetkaRoomInfoEmbeddedPages()
    @Published private(set) var views: [Int: AnyView] = [:]
    @Published private(set) var loadingPage: Int?
    @Published private(set) var failedPages = Set<Int>()
    var loadPage: ((Int) -> Void)?
    var canLoad: Bool {
        loadPage != nil
    }

    func request(_ page: Int) {
        guard views[page] == nil, loadingPage != page, !failedPages.contains(page) else { return }
        guard let loadPage else { return }
        loadingPage = page
        loadPage(page)
    }

    func store(_ page: Int, view: AnyView) {
        views[page] = view
        loadingPage = nil
        failedPages.remove(page)
    }

    func fail(_ page: Int) {
        loadingPage = nil
        failedPages.insert(page)
    }

    func retry(_ page: Int) {
        failedPages.remove(page)
        request(page)
    }
}
