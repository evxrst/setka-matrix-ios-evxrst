//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import MatrixRustSDK
import SwiftUI

enum FeedTabFlowCoordinatorAction {
    case showSettings
    case startChat
    case presentCallScreen(roomProxy: JoinedRoomProxyProtocol, isVoiceCall: Bool)
    case sessionVerification(SessionVerificationScreenFlow)
}

class FeedTabFlowCoordinator: FlowCoordinatorProtocol {
    private let navigationStackCoordinator: NavigationStackCoordinator
    private let flowParameters: CommonFlowParameters
    private var cancellables = Set<AnyCancellable>()
    private var feedCoordinator: SetkaFeedScreenCoordinator?
    private var roomFlowCoordinator: RoomFlowCoordinator?
    private var commentsSheetCoordinator: SetkaFeedCommentsSheetCoordinator?

    private let actionsSubject = PassthroughSubject<FeedTabFlowCoordinatorAction, Never>()
    var actionsPublisher: AnyPublisher<FeedTabFlowCoordinatorAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }

    init(navigationStackCoordinator: NavigationStackCoordinator,
         flowParameters: CommonFlowParameters) {
        self.navigationStackCoordinator = navigationStackCoordinator
        self.flowParameters = flowParameters
    }

    func start(animated: Bool = true) {
        let coordinator = SetkaFeedScreenCoordinator(flowParameters: flowParameters)
        feedCoordinator = coordinator
        coordinator.start()

        coordinator.actionsPublisher
            .sink { [weak self] action in
                guard let self else { return }
                switch action {
                case .openRoom(let roomID):
                    openRoom(roomID: roomID)
                case .openComments(let post):
                    openComments(for: post)
                case .sharePost(let post):
                    sharePost(post)
                case .showSettings:
                    actionsSubject.send(.showSettings)
                case .startChat:
                    actionsSubject.send(.startChat)
                }
            }
            .store(in: &cancellables)

        navigationStackCoordinator.setRootCoordinator(coordinator, animated: animated)
    }

    func stop() {
        commentsSheetCoordinator?.stop()
        commentsSheetCoordinator = nil
    }

    func handleAppRoute(_ appRoute: AppRoute, animated: Bool) { }

    var selectedFeedTab: SetkaFeedTab? {
        feedCoordinator?.selectedFeedTab
    }

    func selectFeedTab(_ tab: SetkaFeedTab) {
        navigationStackCoordinator.popToRoot(animated: true)
        feedCoordinator?.selectFeedTab(tab)
    }

    func openSearch() {
        navigationStackCoordinator.popToRoot(animated: true)
        feedCoordinator?.openSearch()
    }

    func clearRoute(animated: Bool) {
        navigationStackCoordinator.setSheetCoordinator(nil)
        navigationStackCoordinator.popToRoot(animated: animated)
        roomFlowCoordinator = nil
    }

    // MARK: - Private

    private func openRoom(roomID: String) {
        navigationStackCoordinator.setSheetCoordinator(nil)

        let coordinator = RoomFlowCoordinator(roomID: roomID,
                                              isChildFlow: true,
                                              navigationStackCoordinator: navigationStackCoordinator,
                                              flowParameters: flowParameters)
        roomFlowCoordinator = coordinator

        coordinator.actions
            .sink { [weak self] action in
                guard let self else { return }
                switch action {
                case .presentCallScreen(let roomProxy, let isVoiceCall):
                    actionsSubject.send(.presentCallScreen(roomProxy: roomProxy, isVoiceCall: isVoiceCall))
                case .verifyUser(let userID):
                    actionsSubject.send(.sessionVerification(.userInitiator(userID: userID)))
                case .continueWithSpaceFlow:
                    MXLog.warning("Setka feed: space flow from channel open is not supported")
                case .finished:
                    roomFlowCoordinator = nil
                }
            }
            .store(in: &cancellables)

        coordinator.handleAppRoute(.room(roomID: roomID, via: []), animated: true)
    }

    private func openComments(for post: SetkaFeedPost) {
        let coordinator = SetkaFeedCommentsSheetCoordinator(flowParameters: flowParameters,
                                                            roomID: post.roomID,
                                                            threadRootEventID: post.eventID,
                                                            commentCount: post.commentCount) { [weak self] in
            self?.dismissCommentsSheet()
        }
        commentsSheetCoordinator = coordinator
        coordinator.start()

        navigationStackCoordinator.setSheetCoordinator(coordinator) { [weak self] in
            self?.commentsSheetCoordinator?.stop()
            self?.commentsSheetCoordinator = nil
        }
    }

    private func dismissCommentsSheet() {
        navigationStackCoordinator.setSheetCoordinator(nil)
        commentsSheetCoordinator?.stop()
        commentsSheetCoordinator = nil
    }

    /// The live timeline only holds recent events, so older feed posts are loaded through a focused timeline.
    private func forwardableContent(for post: SetkaFeedPost, in roomProxy: JoinedRoomProxyProtocol) async -> RoomMessageEventContentWithoutRelation? {
        if let content = await roomProxy.timeline.messageEventContent(forEventID: post.eventID) {
            return content
        }
        guard case let .success(focusedTimeline) = await roomProxy.timelineFocusedOnEvent(eventID: post.eventID, numberOfEvents: 1) else {
            return nil
        }
        return await focusedTimeline.messageEventContent(forEventID: post.eventID)
    }

    private func presentLinkShare(for post: SetkaFeedPost, in roomProxy: JoinedRoomProxyProtocol) async {
        guard case let .success(matrixToURL) = await roomProxy.matrixToEventPermalink(post.eventID),
              var presenter = flowParameters.windowManager.mainWindow?.rootViewController else {
            MXLog.error("Setka feed share: no permalink for \(post.eventID)")
            return
        }
        while let presented = presenter.presentedViewController {
            presenter = presented
        }
        let activityViewController = UIActivityViewController(activityItems: [SetkaServer.sharePermalink(from: matrixToURL)],
                                                              applicationActivities: nil)
        activityViewController.popoverPresentationController?.sourceView = presenter.view
        presenter.present(activityViewController, animated: true)
    }

    private func sharePost(_ post: SetkaFeedPost) {
        Task { await presentShareSheet(for: post) }
    }

    private static let shareLoadingIndicatorID = "\(FeedTabFlowCoordinator.self)-ShareLoading"

    @MainActor
    private func presentShareSheet(for post: SetkaFeedPost) async {
        // Joining and loading an old post takes a moment; without feedback the button looked dead.
        flowParameters.userIndicatorController.submitIndicator(UserIndicator(id: Self.shareLoadingIndicatorID,
                                                                             type: .modal,
                                                                             title: L10n.commonLoading,
                                                                             persistent: true),
                                                               delay: .milliseconds(250))
        defer { flowParameters.userIndicatorController.retractIndicatorWithId(Self.shareLoadingIndicatorID) }

        let clientProxy = flowParameters.userSession.clientProxy
        if clientProxy.roomSummaryForIdentifier(post.roomID) == nil {
            _ = await clientProxy.joinRoom(post.roomID, via: [])
        }
        guard case let .joined(roomProxy) = await clientProxy.roomForIdentifier(post.roomID) else {
            MXLog.error("Setka feed share: failed to open room \(post.roomID)")
            return
        }

        guard let content = await forwardableContent(for: post, in: roomProxy) else {
            // Stickers, video notes and posts that cannot be loaded are shared as a link instead.
            await presentLinkShare(for: post, in: roomProxy)
            return
        }

        let itemID = TimelineItemIdentifier.event(uniqueID: .init(post.eventID),
                                                  eventOrTransactionID: .eventID(post.eventID))
        let forwardingItem = MessageForwardingItem(id: itemID, roomID: post.roomID, content: content)

        let sheetStackCoordinator = NavigationStackCoordinator()
        let coordinator = MessageForwardingScreenCoordinator(parameters: .init(forwardingItem: forwardingItem,
                                                                                 userSession: flowParameters.userSession,
                                                                                 roomSummaryProvider: clientProxy.alternateRoomSummaryProvider,
                                                                                 userIndicatorController: flowParameters.userIndicatorController))
        coordinator.actions
            .sink { [weak self] (action: MessageForwardingScreenCoordinatorAction) in
                self?.navigationStackCoordinator.setSheetCoordinator(nil)
                if case .sent = action { }
            }
            .store(in: &cancellables)
        coordinator.start()
        sheetStackCoordinator.setRootCoordinator(coordinator)
        navigationStackCoordinator.setSheetCoordinator(sheetStackCoordinator)
    }
}
