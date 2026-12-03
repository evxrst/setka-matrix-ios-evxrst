//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI

struct MediaEventsTimelineScreenCoordinatorParameters {
    let roomProxy: JoinedRoomProxyProtocol
    let mediaTimelineController: TimelineControllerProtocol
    let filesTimelineController: TimelineControllerProtocol
    let userSession: UserSessionProtocol
    let mediaPlayerProvider: MediaPlayerProviderProtocol
    let appMediator: AppMediatorProtocol
    let appSettings: AppSettings
    let analytics: AnalyticsServiceProtocol
    let emojiProvider: EmojiProviderProtocol
    let linkMetadataProvider: LinkMetadataProviderProtocol
    let userIndicatorController: UserIndicatorControllerProtocol
    let timelineControllerFactory: TimelineControllerFactoryProtocol
    /// Room info builds one filtered timeline. The standalone browser leaves this nil and owns both.
    var embeddedScreenMode: MediaEventsTimelineScreenMode?
}

enum MediaEventsTimelineScreenCoordinatorAction {
    case viewInRoomTimeline(TimelineItemIdentifier)
    case displayMessageForwarding(MessageForwardingItem)
}

final class MediaEventsTimelineScreenCoordinator: CoordinatorProtocol {
    private let parameters: MediaEventsTimelineScreenCoordinatorParameters
    private let viewModel: MediaEventsTimelineScreenViewModelProtocol
    private let mediaTimelineViewModel: TimelineViewModelProtocol
    private let filesTimelineViewModel: TimelineViewModelProtocol
    private var filesScreenViewModel: MediaEventsTimelineScreenViewModelProtocol?
    
    private var cancellables = Set<AnyCancellable>()
    
    private let actionsSubject: PassthroughSubject<MediaEventsTimelineScreenCoordinatorAction, Never> = .init()
    var actions: AnyPublisher<MediaEventsTimelineScreenCoordinatorAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    init(parameters: MediaEventsTimelineScreenCoordinatorParameters) {
        self.parameters = parameters
        
        let mediaTimelineViewModel = Self.makeTimelineViewModel(for: parameters.mediaTimelineController, parameters: parameters)
        let filesTimelineViewModel: TimelineViewModelProtocol
        let initialScreenMode: MediaEventsTimelineScreenMode
        if let embeddedScreenMode = parameters.embeddedScreenMode {
            let controller = embeddedScreenMode == .files ? parameters.filesTimelineController : parameters.mediaTimelineController
            let sameController = (controller as AnyObject) === (parameters.mediaTimelineController as AnyObject)
            filesTimelineViewModel = sameController
                ? mediaTimelineViewModel
                : Self.makeTimelineViewModel(for: controller, parameters: parameters)
            initialScreenMode = embeddedScreenMode
        } else {
            filesTimelineViewModel = Self.makeTimelineViewModel(for: parameters.filesTimelineController, parameters: parameters)
            initialScreenMode = .media
        }
        
        self.mediaTimelineViewModel = mediaTimelineViewModel
        self.filesTimelineViewModel = filesTimelineViewModel
        let screenViewModel = MediaEventsTimelineScreenViewModel(mediaTimelineViewModel: mediaTimelineViewModel,
                                                                 filesTimelineViewModel: filesTimelineViewModel,
                                                                 initialScreenMode: initialScreenMode,
                                                                 mediaProvider: parameters.userSession.mediaProvider,
                                                                 userIndicatorController: parameters.userIndicatorController,
                                                                 appMediator: parameters.appMediator)
        viewModel = screenViewModel
        bind(screenViewModel)
    }

    private static func makeTimelineViewModel(for controller: TimelineControllerProtocol,
                                              parameters: MediaEventsTimelineScreenCoordinatorParameters) -> TimelineViewModel {
        TimelineViewModel(roomProxy: parameters.roomProxy,
                          timelineController: controller,
                          userSession: parameters.userSession,
                          mediaPlayerProvider: parameters.mediaPlayerProvider,
                          userIndicatorController: parameters.userIndicatorController,
                          appMediator: parameters.appMediator,
                          appSettings: parameters.appSettings,
                          analyticsService: parameters.analytics,
                          emojiProvider: parameters.emojiProvider,
                          linkMetadataProvider: parameters.linkMetadataProvider,
                          timelineControllerFactory: parameters.timelineControllerFactory)
    }

    func stop() {
        viewModel.stop()
        filesScreenViewModel?.stop()
    }
    
    func toPresentable() -> AnyView {
        AnyView(MediaEventsTimelineScreen(context: viewModel.context))
    }

    func embeddedView(mode: MediaEventsTimelineScreenMode) -> AnyView {
        let model = parameters.embeddedScreenMode == nil ? screenViewModel(for: mode) : viewModel
        return AnyView(MediaEventsTimelineScreen(context: model.context, embedsInRoomDetails: true))
    }

    private func screenViewModel(for mode: MediaEventsTimelineScreenMode) -> MediaEventsTimelineScreenViewModelProtocol {
        switch mode {
        case .media:
            return viewModel
        case .files:
            if let filesScreenViewModel {
                return filesScreenViewModel
            }
            let model = MediaEventsTimelineScreenViewModel(mediaTimelineViewModel: mediaTimelineViewModel,
                                                           filesTimelineViewModel: filesTimelineViewModel,
                                                           initialScreenMode: .files,
                                                           mediaProvider: parameters.userSession.mediaProvider,
                                                           userIndicatorController: parameters.userIndicatorController,
                                                           appMediator: parameters.appMediator)
            bind(model)
            filesScreenViewModel = model
            return model
        }
    }

    private func bind(_ model: MediaEventsTimelineScreenViewModelProtocol) {
        model.actionsPublisher
            .sink { [weak self] action in
                guard let self else { return }
                switch action {
                case .displayMessageForwarding(let forwardingItem):
                    actionsSubject.send(.displayMessageForwarding(forwardingItem))
                case .viewInRoomTimeline(let itemID):
                    actionsSubject.send(.viewInRoomTimeline(itemID))
                }
            }
            .store(in: &cancellables)
    }
}
