//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Compound
import HTMLParser
import SwiftUI

@Observable
final class SetkaFeedCommentsSheetCoordinator: CoordinatorProtocol {
    private let flowParameters: CommonFlowParameters
    private let roomID: String
    private let threadRootEventID: String
    private let commentCount: Int
    func dismissSheet() {
        onDismiss()
    }

    private let onDismiss: () -> Void

    private(set) var innerStackCoordinator: NavigationStackCoordinator?
    private var threadCoordinator: ThreadTimelineScreenCoordinator?
    private var roomProxy: JoinedRoomProxyProtocol?
    private var cancellables = Set<AnyCancellable>()

    init(flowParameters: CommonFlowParameters,
         roomID: String,
         threadRootEventID: String,
         commentCount: Int,
         onDismiss: @escaping () -> Void) {
        self.flowParameters = flowParameters
        self.roomID = roomID
        self.threadRootEventID = threadRootEventID
        self.commentCount = commentCount
        self.onDismiss = onDismiss
    }

    func start() {
        Task { await buildThreadIfNeeded() }
    }

    func stop() {
        threadCoordinator?.stop()
        threadCoordinator = nil
        innerStackCoordinator = nil
        roomProxy = nil
    }

    func toPresentable() -> AnyView {
        AnyView(SetkaFeedCommentsSheetHost(coordinator: self))
    }

    var sheetTitle: String {
        if commentCount > 0 {
            L10n.commonReplies(commentCount)
        } else {
            UntranslatedL10n.screenSetkaChannelComments
        }
    }

    @MainActor
    func buildThreadIfNeeded() async {
        guard threadCoordinator == nil else { return }

        let userSession = flowParameters.userSession
        let clientProxy = userSession.clientProxy

        if clientProxy.roomSummaryForIdentifier(roomID) == nil {
            _ = await clientProxy.joinRoom(roomID, via: [])
        }

        guard case let .joined(roomProxy) = await clientProxy.roomForIdentifier(roomID) else {
            MXLog.error("Setka feed comments: failed to open room \(roomID)")
            return
        }

        self.roomProxy = roomProxy
        await roomProxy.subscribeForUpdates()

        let timelineItemFactory = RoomTimelineItemFactory(userID: clientProxy.userID,
                                                          attributedStringBuilder: AttributedStringBuilder(mentionBuilder: MentionBuilder()),
                                                          stateEventStringBuilder: RoomStateEventStringBuilder(userID: clientProxy.userID))

        guard case let .success(timelineController) = await flowParameters.timelineControllerFactory.buildThreadTimelineController(threadRootEventID: threadRootEventID,
                                                                                                                                   initialFocussedEventID: nil,
                                                                                                                                   roomProxy: roomProxy,
                                                                                                                                   timelineItemFactory: timelineItemFactory,
                                                                                                                                   mediaProvider: userSession.mediaProvider) else {
            MXLog.error("Setka feed comments: failed to build thread timeline")
            return
        }

        let completionSuggestionService = CompletionSuggestionService(roomProxy: roomProxy,
                                                                      roomListPublisher: clientProxy.staticRoomSummaryProvider.roomListPublisher.eraseToAnyPublisher(),
                                                                      botCommandsPublisher: SetkaBotCommandService.shared(roomProxy: roomProxy,
                                                                                                                           api: SetkaAPIService(clientProxy: clientProxy)).commandsPublisher)
        let composerDraftService = ComposerDraftService(roomProxy: roomProxy,
                                                        timelineItemfactory: timelineItemFactory,
                                                        threadRootEventID: threadRootEventID)

        let coordinator = ThreadTimelineScreenCoordinator(parameters: .init(userSession: userSession,
                                                                            roomProxy: roomProxy,
                                                                            focussedEventID: nil,
                                                                            timelineController: timelineController,
                                                                            mediaPlayerProvider: flowParameters.mediaPlayerProvider,
                                                                            emojiProvider: flowParameters.emojiProvider,
                                                                            linkMetadataProvider: flowParameters.linkMetadataProvider,
                                                                            completionSuggestionService: completionSuggestionService,
                                                                            appMediator: flowParameters.appMediator,
                                                                            appSettings: flowParameters.appSettings,
                                                                            analytics: flowParameters.analytics,
                                                                            composerDraftService: composerDraftService,
                                                                            timelineControllerFactory: flowParameters.timelineControllerFactory,
                                                                            userIndicatorController: flowParameters.userIndicatorController))

        let stackCoordinator = NavigationStackCoordinator()
        stackCoordinator.setRootCoordinator(coordinator)

        coordinator.actions
            .sink { [weak self] action in
                self?.handleThreadAction(action, timelineController: timelineController)
            }
            .store(in: &cancellables)

        coordinator.start()

        threadCoordinator = coordinator
        innerStackCoordinator = stackCoordinator
    }

    private func handleThreadAction(_ action: ThreadTimelineScreenCoordinatorAction,
                                    timelineController: TimelineControllerProtocol) {
        guard let innerStackCoordinator else { return }

        switch action {
        case .presentEmojiPicker(let itemID, let selectedEmojis):
            let coordinator = EmojiPickerScreenCoordinator(parameters: .init(itemID: itemID,
                                                                             selectedEmojis: selectedEmojis,
                                                                             emojiProvider: flowParameters.emojiProvider,
                                                                             timelineController: timelineController,
                                                                             setkaAPIService: SetkaAPIService(clientProxy: flowParameters.userSession.clientProxy),
                                                                             mediaProvider: flowParameters.userSession.mediaProvider))
            coordinator.actions
                .sink { [weak innerStackCoordinator] _ in
                    innerStackCoordinator?.setSheetCoordinator(nil)
                }
                .store(in: &cancellables)
            innerStackCoordinator.setSheetCoordinator(coordinator)
        case .presentMediaUploadPicker(let mode, let caption):
            presentMediaUploadPicker(mode: mode, caption: caption, timelineController: timelineController)
        case .presentMediaUploadPreviewScreen(let mediaURLs, let caption):
            presentMediaUploadPreview(urls: mediaURLs, caption: caption, timelineController: timelineController)
        case .presentReportContent, .presentLocationPicker, .presentLocationViewer,
             .presentLiveLocationViewer, .presentPollForm, .presentRoomMemberDetails,
             .presentMessageForwarding, .presentResolveSendFailure:
            break
        }
    }

    private func presentMediaUploadPicker(mode: MediaPickerScreenMode,
                                          caption: NSAttributedString,
                                          timelineController: TimelineControllerProtocol) {
        guard let innerStackCoordinator else { return }
        let stackCoordinator = NavigationStackCoordinator()
        let mediaPickerCoordinator = MediaPickerScreenCoordinator(mode: mode,
                                                                  userIndicatorController: flowParameters.userIndicatorController,
                                                                  orientationManager: flowParameters.appMediator.windowManager) { [weak self] action in
            guard let self else { return }
            switch action {
            case .cancel:
                innerStackCoordinator.setSheetCoordinator(nil)
            case .selectedMediaAtURLs(let urls):
                innerStackCoordinator.setSheetCoordinator(nil)
                presentMediaUploadPreview(urls: urls, caption: caption, timelineController: timelineController)
            }
        }
        stackCoordinator.setRootCoordinator(mediaPickerCoordinator)
        innerStackCoordinator.setSheetCoordinator(stackCoordinator)
    }

    private func presentMediaUploadPreview(urls: [URL],
                                           caption: NSAttributedString?,
                                           timelineController: TimelineControllerProtocol) {
        guard let innerStackCoordinator, let roomProxy else { return }
        let stackCoordinator = NavigationStackCoordinator()
        let title: String? = urls.count == 1 ? urls.first?.lastPathComponent : nil
        let coordinator = MediaUploadPreviewScreenCoordinator(parameters: .init(mediaURLs: urls,
                                                                                caption: caption,
                                                                                title: title,
                                                                                isRoomEncrypted: roomProxy.infoPublisher.value.isEncrypted,
                                                                                shouldShowCaptionWarning: flowParameters.appSettings.shouldShowMediaCaptionWarning,
                                                                                mediaUploadingPreprocessor: MediaUploadingPreprocessor(appSettings: flowParameters.appSettings),
                                                                                timelineController: timelineController,
                                                                                clientProxy: flowParameters.userSession.clientProxy,
                                                                                userIndicatorController: flowParameters.userIndicatorController))
        coordinator.actions
            .sink { [weak innerStackCoordinator] _ in
                innerStackCoordinator?.setSheetCoordinator(nil)
            }
            .store(in: &cancellables)
        stackCoordinator.setRootCoordinator(coordinator)
        innerStackCoordinator.setSheetCoordinator(stackCoordinator)
    }
}

private struct SetkaFeedCommentsSheetHost: View {
    @Bindable var coordinator: SetkaFeedCommentsSheetCoordinator

    var body: some View {
        SetkaFeedCommentsSheetView(title: coordinator.sheetTitle,
                                   onDismiss: coordinator.dismissSheet) {
            if let innerStackCoordinator = coordinator.innerStackCoordinator {
                innerStackCoordinator.toPresentable()
                    .toolbar(.hidden, for: .navigationBar)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .task {
                        await coordinator.buildThreadIfNeeded()
                    }
            }
        }
        .presentationDetents([.fraction(0.72), .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(20)
    }
}

private struct SetkaFeedCommentsSheetView<Content: View>: View {
    let title: String
    let onDismiss: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title)
                    .font(.compound.bodyMDSemibold)
                    .foregroundStyle(Color.compound.textPrimary)
                    .frame(maxWidth: .infinity)

                Button(action: onDismiss) {
                    CompoundIcon(\.close, size: .small, relativeTo: .compound.bodyMD)
                        .foregroundStyle(Color.compound.iconSecondary)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.actionClose)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 8)

            Divider()
                .overlay(Color.compound.borderDisabled)

            content()
        }
        .background(Color.compound.bgCanvasDefault)
    }
}
