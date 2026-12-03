//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI

enum SetkaFeedScreenCoordinatorAction {
    case openRoom(roomID: String)
    case openComments(SetkaFeedPost)
    case sharePost(SetkaFeedPost)
    case showSettings
    case startChat
}

final class SetkaFeedScreenCoordinator: CoordinatorProtocol {
    private let viewModel: SetkaFeedViewModel
    private let flowParameters: CommonFlowParameters
    private let mediaProvider: MediaProviderProtocol

    private let actionsSubject = PassthroughSubject<SetkaFeedScreenCoordinatorAction, Never>()
    var actionsPublisher: AnyPublisher<SetkaFeedScreenCoordinatorAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }

    init(flowParameters: CommonFlowParameters) {
        self.flowParameters = flowParameters
        let clientProxy = flowParameters.userSession.clientProxy
        viewModel = SetkaFeedViewModel(api: SetkaAPIService(clientProxy: clientProxy),
                                       clientProxy: clientProxy,
                                       mediaProvider: flowParameters.userSession.mediaProvider)
        mediaProvider = flowParameters.userSession.mediaProvider
    }

    func start() {
        viewModel.onOpenRoom = { [weak self] roomID in
            self?.actionsSubject.send(.openRoom(roomID: roomID))
        }
        viewModel.onOpenComments = { [weak self] post in
            self?.actionsSubject.send(.openComments(post))
        }
        viewModel.onSharePost = { [weak self] post in
            self?.actionsSubject.send(.sharePost(post))
        }
        viewModel.appearIfNeeded()
    }

    var selectedFeedTab: SetkaFeedTab {
        viewModel.selectedTab
    }

    func selectFeedTab(_ tab: SetkaFeedTab) {
        viewModel.closeSearch()
        viewModel.selectTab(tab)
    }

    func openSearch() {
        viewModel.openSearch()
    }

    func toPresentable() -> AnyView {
        AnyView(SetkaFeedScreen(viewModel: viewModel,
                                userSession: flowParameters.userSession,
                                mediaProvider: mediaProvider,
                                onShowSettings: { [weak self] in
                                    self?.actionsSubject.send(.showSettings)
                                },
                                onStartChat: { [weak self] in
                                    self?.actionsSubject.send(.startChat)
                                }))
    }
}
