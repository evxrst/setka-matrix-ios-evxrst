//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI

final class SetkaContactsScreenCoordinator: CoordinatorProtocol {
    private let viewModel: SetkaContactsScreenViewModel
    private let userSession: UserSessionProtocol
    private let mediaProvider: MediaProviderProtocol?
    private var cancellables = Set<AnyCancellable>()

    private let actionsSubject = PassthroughSubject<SetkaContactsScreenViewModelAction, Never>()
    var actionsPublisher: AnyPublisher<SetkaContactsScreenViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }

    init(setkaAPIService: SetkaAPIServiceProtocol,
         userSession: UserSessionProtocol,
         mediaProvider: MediaProviderProtocol?) {
        viewModel = SetkaContactsScreenViewModel(setkaAPIService: setkaAPIService, clientProxy: userSession.clientProxy)
        self.userSession = userSession
        self.mediaProvider = mediaProvider
    }

    func start() {
        viewModel.actions
            .sink { [weak self] action in
                self?.actionsSubject.send(action)
            }
            .store(in: &cancellables)
    }

    func send(viewAction: SetkaContactsScreenViewAction) {
        viewModel.context.send(viewAction: viewAction)
    }

    func toPresentable() -> AnyView {
        AnyView(SetkaContactsScreenView(context: viewModel.context,
                                        userSession: userSession,
                                        mediaProvider: mediaProvider))
    }
}
