//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation

@MainActor
protocol SetkaLoginVerificationScreenViewModelProtocol {
    var actions: AnyPublisher<SetkaLoginVerificationViewModelAction, Never> { get }
    var context: SetkaLoginVerificationViewModelType.Context { get }
}

final class SetkaLoginVerificationScreenViewModel: SetkaLoginVerificationViewModelType, SetkaLoginVerificationScreenViewModelProtocol {
    private let recoveryService: SetkaServerRecoveryService

    private let actionsSubject = PassthroughSubject<SetkaLoginVerificationViewModelAction, Never>()
    var actions: AnyPublisher<SetkaLoginVerificationViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }

    init(recoveryService: SetkaServerRecoveryService) {
        self.recoveryService = recoveryService
        super.init(initialViewState: SetkaLoginVerificationViewState())

        Task { await evaluateSilentLogin() }
    }

    override func process(viewAction: SetkaLoginVerificationViewAction) {
        switch viewAction {
        case .useEmojiVerification:
            actionsSubject.send(.useEmojiVerification)
        case .useRecoveryKey:
            actionsSubject.send(.useRecoveryKey)
        case .retry:
            Task { await evaluateSilentLogin() }
        case .clearError:
            state.statusLoadError = false
        }
    }

    private func evaluateSilentLogin() async {
        state.isLoading = true
        defer { state.isLoading = false }

        if let status = await recoveryService.fetchLoginVerificationStatus() {
            state.ip = status.ip
            state.region = status.region
            state.statusLoadError = false
        } else {
            state.statusLoadError = true
        }

        switch await recoveryService.evaluateLoginRecovery() {
        case .proceedWithoutFreshKey, .proceedWithFreshKey:
            state.shouldSkip = true
            actionsSubject.send(.finished)
        case .needsVerification:
            break
        }
    }
}
