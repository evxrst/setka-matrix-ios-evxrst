//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI

enum SetkaChannelDiscoveryScreenCoordinatorAction {
    case openRoom(roomID: String)
    case dismiss
}

final class SetkaChannelDiscoveryScreenCoordinator: CoordinatorProtocol {
    private let viewModel: SetkaChannelDiscoveryScreenViewModelProtocol
    private var cancellables = Set<AnyCancellable>()

    private let actionsSubject = PassthroughSubject<SetkaChannelDiscoveryScreenCoordinatorAction, Never>()
    var actions: AnyPublisher<SetkaChannelDiscoveryScreenCoordinatorAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }

    init(setkaAPIService: SetkaAPIServiceProtocol,
         clientProxy: ClientProxyProtocol,
         userIndicatorController: UserIndicatorControllerProtocol) {
        viewModel = SetkaChannelDiscoveryScreenViewModel(setkaAPIService: setkaAPIService,
                                                         clientProxy: clientProxy,
                                                         userIndicatorController: userIndicatorController)
    }

    func start() {
        viewModel.actions
            .sink { [weak self] action in
                switch action {
                case .openRoom(let roomID):
                    self?.actionsSubject.send(.openRoom(roomID: roomID))
                case .dismiss:
                    self?.actionsSubject.send(.dismiss)
                }
            }
            .store(in: &cancellables)
    }

    func toPresentable() -> AnyView {
        AnyView(SetkaChannelDiscoveryScreen(context: viewModel.context))
    }
}
