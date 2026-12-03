//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI
import UIKit

typealias SecureBackupScreenViewModelType = StateStoreViewModelV2<SecureBackupScreenViewState, SecureBackupScreenViewAction>

class SecureBackupScreenViewModel: SecureBackupScreenViewModelType, SecureBackupScreenViewModelProtocol {
    private let secureBackupController: SecureBackupControllerProtocol
    private let userIndicatorController: UserIndicatorControllerProtocol
    private let setkaServerRecoveryService: SetkaServerRecoveryService?
    
    private var actionsSubject: PassthroughSubject<SecureBackupScreenViewModelAction, Never> = .init()
    var actions: AnyPublisher<SecureBackupScreenViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    init(secureBackupController: SecureBackupControllerProtocol,
         userIndicatorController: UserIndicatorControllerProtocol,
         chatBackupDetailsURL: URL,
         setkaServerRecoveryService: SetkaServerRecoveryService? = nil,
         isSetkaSession: Bool? = nil) {
        self.secureBackupController = secureBackupController
        self.userIndicatorController = userIndicatorController
        self.setkaServerRecoveryService = setkaServerRecoveryService
        
        let isSetka = isSetkaSession ?? (setkaServerRecoveryService?.isEnabledForSession == true)
        super.init(initialViewState: .init(chatBackupDetailsURL: chatBackupDetailsURL,
                                           isSetkaSession: isSetka,
                                           setkaServerBackupEnabled: setkaServerRecoveryService?.serverBackupEnabled ?? false,
                                           setkaSyncState: setkaServerRecoveryService?.syncState ?? .unknown,
                                           bindings: .init(keyStorageEnabled: secureBackupController.keyBackupState.value.keyStorageToggleState,
                                                           setkaServerBackupEnabled: setkaServerRecoveryService?.serverBackupEnabled ?? false)))
        
        secureBackupController.recoveryState
            .receive(on: DispatchQueue.main)
            .weakAssign(to: \.state.recoveryState, on: self)
            .store(in: &cancellables)
        
        secureBackupController.keyBackupState
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                guard let self else { return }
                self.state.keyBackupState = state
                self.state.bindings.keyStorageEnabled = state.keyStorageToggleState
            }
            .store(in: &cancellables)

        if let setkaServerRecoveryService {
            setkaServerRecoveryService.$syncState
                .receive(on: DispatchQueue.main)
                .sink { [weak self] syncState in
                    guard let self else { return }
                    state.setkaSyncState = syncState
                    let enabled = syncState == .synced
                    state.setkaServerBackupEnabled = enabled
                    state.bindings.setkaServerBackupEnabled = enabled
                }
                .store(in: &cancellables)

            Task { await setkaServerRecoveryService.syncWhenReady() }
        }
    }
    
    // MARK: - Public
    
    override func process(viewAction: SecureBackupScreenViewAction) {
        switch viewAction {
        case .recoveryKey:
            actionsSubject.send(.manageRecoveryKey)
        case .keyStorageToggled(let enable):
            let keyBackupState = secureBackupController.keyBackupState.value
            switch (keyBackupState, enable) {
            case (.unknown, true):
                state.bindings.keyStorageEnabled = keyBackupState.keyStorageToggleState // Reset the toggle in case enabling fails
                Task { await enableBackup() }
            case (.enabled, false):
                state.bindings.keyStorageEnabled = keyBackupState.keyStorageToggleState // Reset the toggle in case the user cancels
                actionsSubject.send(.disableKeyBackup)
            default:
                break
            }
        case .setkaSKeyToggled(let enable):
            state.bindings.setkaServerBackupEnabled = state.setkaServerBackupEnabled
            Task { await toggleSetkaSKey(enable: enable) }
        case .copySetkaRecoveryKey:
            Task { await copySetkaRecoveryKey() }
        }
    }
    
    // MARK: - Private
    
    private func enableBackup() async {
        let loadingIndicatorIdentifier = "SecureBackupScreenLoading"
        userIndicatorController.submitIndicator(.init(id: loadingIndicatorIdentifier, type: .modal, title: L10n.commonLoading, persistent: true))
        switch await secureBackupController.enable() {
        case .success:
            break
        case .failure(let error):
            MXLog.error("Failed enabling key backup with error: \(error)")
            state.bindings.alertInfo = .init(id: .init())
        }
        
        userIndicatorController.retractIndicatorWithId(loadingIndicatorIdentifier)
    }

    private func toggleSetkaSKey(enable: Bool) async {
        guard let setkaServerRecoveryService else { return }
        state.isSetkaToggleBusy = true
        defer { state.isSetkaToggleBusy = false }

        let result: Result<Void, SetkaAPIError>
        if enable {
            result = await setkaServerRecoveryService.uploadKeysToServer()
        } else {
            result = await setkaServerRecoveryService.disableServerBackup()
        }

        switch result {
        case .success:
            let enabled = setkaServerRecoveryService.serverBackupEnabled
            state.setkaServerBackupEnabled = enabled
            state.bindings.setkaServerBackupEnabled = enabled
        case .failure(let error):
            MXLog.error("Failed toggling Setka S/Key: \(error)")
            state.bindings.setkaServerBackupEnabled = state.setkaServerBackupEnabled
            state.bindings.alertInfo = .init(id: .init(), title: L10n.commonError, message: error.localizedDescription)
        }
    }

    private func copySetkaRecoveryKey() async {
        guard let setkaServerRecoveryService else { return }
        if let key = await setkaServerRecoveryService.fetchRecoveryKeyForCopy() {
            UIPasteboard.general.string = key
            userIndicatorController.submitIndicator(.init(id: .init(),
                                                          type: .toast(progress: nil),
                                                          title: UntranslatedL10n.screenSetkaSkeyCopied,
                                                          icon: \.check,
                                                          persistent: false))
        } else {
            userIndicatorController.submitIndicator(.init(id: .init(),
                                                          type: .toast(progress: nil),
                                                          title: UntranslatedL10n.screenSetkaSkeyNotAvailable,
                                                          persistent: false))
        }
    }
}

extension SecureBackupKeyBackupState {
    var keyStorageToggleState: Bool {
        switch self {
        case .unknown, .enabling: false
        case .enabled, .disabling: true
        }
    }
}
