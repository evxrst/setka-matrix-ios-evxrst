//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI

struct SettingsScreenCoordinatorParameters {
    let userSession: UserSessionProtocol
    let appSettings: AppSettings
    let isBugReportServiceEnabled: Bool
    let isInSecondaryWindow: Bool
}

final class SettingsScreenCoordinator: CoordinatorProtocol {
    private var viewModel: SettingsScreenViewModelProtocol
    
    private let setkaDependencies: SettingsScreenSetkaDependencies
    
    private let actionsSubject: PassthroughSubject<SettingsScreenCoordinatorAction, Never> = .init()
    var actions: AnyPublisher<SettingsScreenCoordinatorAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    private var cancellables = Set<AnyCancellable>()
    
    init(parameters: SettingsScreenCoordinatorParameters) {
        let clientProxy = parameters.userSession.clientProxy
        let setkaAPIService = SetkaAPIService(clientProxy: clientProxy)
        let mediaUploadingPreprocessor = MediaUploadingPreprocessor(appSettings: parameters.appSettings)

        setkaDependencies = SettingsScreenSetkaDependencies(clientProxy: clientProxy,
                                                            setkaAPIService: setkaAPIService,
                                                            mediaUploadingPreprocessor: mediaUploadingPreprocessor,
                                                            appSettings: parameters.appSettings)
        
        viewModel = SettingsScreenViewModel(userSession: parameters.userSession,
                                            appSettings: parameters.appSettings,
                                            isBugReportServiceEnabled: parameters.isBugReportServiceEnabled,
                                            isInSecondaryWindow: parameters.isInSecondaryWindow)
        
        setkaDependencies.onClearSDKCaches = { [weak self] in
            self?.actionsSubject.send(.clearCache)
        }
        
        setkaDependencies.contactsViewModel.actions
            .sink { [weak self] action in
                guard let self else { return }
                if case .openChat(let roomID) = action {
                    actionsSubject.send(.openSetkaRoom(roomID: roomID))
                }
            }
            .store(in: &cancellables)
        
        viewModel.actions
            .sink { [weak self] action in
                guard let self else { return }
                
                switch action {
                case .close:
                    actionsSubject.send(.dismiss)
                case .linkNewDevice:
                    actionsSubject.send(.linkNewDevice)
                case let .manageAccount(url):
                    actionsSubject.send(.manageAccount(url: url))
                case .analytics:
                    actionsSubject.send(.analytics)
                case .appLock:
                    actionsSubject.send(.appLock)
                case .reportBug:
                    actionsSubject.send(.bugReport)
                case .about:
                    actionsSubject.send(.about)
                case .blockedUsers:
                    actionsSubject.send(.blockedUsers)
                case .secureBackup:
                    actionsSubject.send(.secureBackup)
                case .notifications:
                    actionsSubject.send(.notifications)
                case .advancedSettings:
                    actionsSubject.send(.advancedSettings)
                case .labs:
                    actionsSubject.send(.labs)
                case .developerOptions:
                    actionsSubject.send(.developerOptions)
                case .logout:
                    actionsSubject.send(.logout)
                case .deactivateAccount:
                    actionsSubject.send(.deactivateAccount)
                case .openSetkaRoom(let roomID):
                    actionsSubject.send(.openSetkaRoom(roomID: roomID))
                }
            }
            .store(in: &cancellables)
    }
    
    func toPresentable() -> AnyView {
        AnyView(SettingsScreen(context: viewModel.context,
                               setkaDependencies: setkaDependencies))
    }
}

/// Holds Setka settings dependencies. Screen view models are created lazily so opening
/// Settings does not fire every Setka REST request at once.
@MainActor
final class SettingsScreenSetkaDependencies {
    let clientProxy: ClientProxyProtocol
    let setkaAPIService: SetkaAPIService
    let mediaUploadingPreprocessor: MediaUploadingPreprocessor
    let appSettings: AppSettings
    var onClearSDKCaches: (() -> Void)?

    private var _storageViewModel: SetkaStorageScreenViewModel?
    var storageViewModel: SetkaStorageScreenViewModel {
        if let _storageViewModel { return _storageViewModel }
        let viewModel = SetkaStorageScreenViewModel(clientProxy: clientProxy, appSettings: appSettings) { [weak self] in
            self?.onClearSDKCaches?()
        }
        _storageViewModel = viewModel
        return viewModel
    }

    private var _contactsViewModel: SetkaContactsScreenViewModel?
    var contactsViewModel: SetkaContactsScreenViewModel {
        if let _contactsViewModel { return _contactsViewModel }
        let viewModel = SetkaContactsScreenViewModel(setkaAPIService: setkaAPIService, clientProxy: clientProxy)
        _contactsViewModel = viewModel
        return viewModel
    }

    private var _profileViewModel: SetkaProfileScreenViewModel?
    var profileViewModel: SetkaProfileScreenViewModel {
        if let _profileViewModel { return _profileViewModel }
        let viewModel = SetkaProfileScreenViewModel(userID: clientProxy.userID,
                                                    isOwnUser: true,
                                                    setkaAPIService: setkaAPIService,
                                                    clientProxy: clientProxy,
                                                    mediaUploadingPreprocessor: mediaUploadingPreprocessor)
        _profileViewModel = viewModel
        return viewModel
    }

    private var _plusViewModel: SetkaPlusScreenViewModel?
    var plusViewModel: SetkaPlusScreenViewModel {
        if let _plusViewModel { return _plusViewModel }
        let viewModel = SetkaPlusScreenViewModel(setkaAPIService: setkaAPIService)
        _plusViewModel = viewModel
        return viewModel
    }

    private var _privacyViewModel: SetkaPrivacyScreenViewModel?
    var privacyViewModel: SetkaPrivacyScreenViewModel {
        if let _privacyViewModel { return _privacyViewModel }
        let viewModel = SetkaPrivacyScreenViewModel(setkaAPIService: setkaAPIService)
        _privacyViewModel = viewModel
        return viewModel
    }

    private var _threePIDViewModel: SetkaThreePIDSettingsScreenViewModel?
    var threePIDViewModel: SetkaThreePIDSettingsScreenViewModel {
        if let _threePIDViewModel { return _threePIDViewModel }
        let viewModel = SetkaThreePIDSettingsScreenViewModel(setkaAPIService: setkaAPIService)
        _threePIDViewModel = viewModel
        return viewModel
    }

    private var _stickerPacksViewModel: SetkaStickerPacksScreenViewModel?
    var stickerPacksViewModel: SetkaStickerPacksScreenViewModel {
        if let _stickerPacksViewModel { return _stickerPacksViewModel }
        let viewModel = SetkaStickerPacksScreenViewModel(setkaAPIService: setkaAPIService)
        _stickerPacksViewModel = viewModel
        return viewModel
    }

    private var _customizationViewModel: SetkaCustomizationScreenViewModel?
    var customizationViewModel: SetkaCustomizationScreenViewModel {
        if let _customizationViewModel { return _customizationViewModel }
        let viewModel = SetkaCustomizationScreenViewModel(store: .shared,
                                                          appSettings: appSettings,
                                                          setkaAPIService: setkaAPIService)
        _customizationViewModel = viewModel
        return viewModel
    }

    init(clientProxy: ClientProxyProtocol,
         setkaAPIService: SetkaAPIService,
         mediaUploadingPreprocessor: MediaUploadingPreprocessor,
         appSettings: AppSettings) {
        self.clientProxy = clientProxy
        self.setkaAPIService = setkaAPIService
        self.mediaUploadingPreprocessor = mediaUploadingPreprocessor
        self.appSettings = appSettings
    }
}

enum SettingsScreenCoordinatorAction {
    case dismiss
    case logout
    case secureBackup
    case analytics
    case appLock
    case bugReport
    case about
    case blockedUsers
    case linkNewDevice
    case manageAccount(url: URL)
    case notifications
    case advancedSettings
    case labs
    case developerOptions
    case deactivateAccount
    case openSetkaRoom(roomID: String)
    /// Clearing SDK stores needs the session torn down, so the app coordinator does it.
    case clearCache
}
