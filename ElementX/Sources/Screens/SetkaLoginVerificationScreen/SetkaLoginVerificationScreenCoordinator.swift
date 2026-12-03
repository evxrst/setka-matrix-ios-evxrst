//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI

enum SetkaLoginVerificationScreenCoordinatorAction {
    case finished
    case useEmojiVerification
    case useRecoveryKey
}

final class SetkaLoginVerificationScreenCoordinator: CoordinatorProtocol {
    private let viewModel: SetkaLoginVerificationScreenViewModelProtocol
    private var cancellables = Set<AnyCancellable>()

    private let actionsSubject = PassthroughSubject<SetkaLoginVerificationScreenCoordinatorAction, Never>()
    var actions: AnyPublisher<SetkaLoginVerificationScreenCoordinatorAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }

    init(recoveryService: SetkaServerRecoveryService) {
        viewModel = SetkaLoginVerificationScreenViewModel(recoveryService: recoveryService)
    }

    func start() {
        viewModel.actions
            .sink { [weak self] action in
                switch action {
                case .finished:
                    self?.actionsSubject.send(.finished)
                case .useEmojiVerification:
                    self?.actionsSubject.send(.useEmojiVerification)
                case .useRecoveryKey:
                    self?.actionsSubject.send(.useRecoveryKey)
                }
            }
            .store(in: &cancellables)
    }

    func toPresentable() -> AnyView {
        AnyView(SetkaLoginVerificationScreen(context: viewModel.context))
    }
}
