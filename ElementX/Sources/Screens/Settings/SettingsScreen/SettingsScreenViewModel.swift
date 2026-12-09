//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI

typealias SettingsScreenViewModelType = StateStoreViewModelV2<SettingsScreenViewState, SettingsScreenViewAction>

class SettingsScreenViewModel: SettingsScreenViewModelType, SettingsScreenViewModelProtocol {
    private let appSettings: AppSettings
    private let clientProxy: ClientProxyProtocol
    
    private var actionsSubject: PassthroughSubject<SettingsScreenViewModelAction, Never> = .init()
    
    var actions: AnyPublisher<SettingsScreenViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    init(userSession: UserSessionProtocol, appSettings: AppSettings, isBugReportServiceEnabled: Bool, isInSecondaryWindow: Bool) {
        self.appSettings = appSettings
        clientProxy = userSession.clientProxy
        
        super.init(initialViewState: .init(deviceID: userSession.clientProxy.deviceID,
                                           userID: userSession.clientProxy.userID,
                                           showLinkNewDeviceButton: appSettings.linkNewDeviceEnabled,
                                           showAccountDeactivation: userSession.clientProxy.canDeactivateAccount,
                                           showDeveloperOptions: appSettings.developerOptionsEnabled && SetkaAppServices.shared.isPlusActive,
                                           showLabs: SetkaAppServices.shared.isPlusActive,
                                           showAnalyticsSettings: appSettings.canPromptForAnalytics,
                                           isBugReportServiceEnabled: isBugReportServiceEnabled,
                                           navigationBarVisibility: isInSecondaryWindow ? .hidden : .automatic,
                                           bindings: .init(setkaMicroPacketModeEnabled: appSettings.setkaMicroPacketModeEnabled)),
                   mediaProvider: userSession.mediaProvider)
        state.quickReaction = appSettings.setkaQuickReaction
        
        appSettings.$setkaMicroPacketModeEnabled
            .receive(on: DispatchQueue.main)
            .weakAssign(to: \.state.bindings.setkaMicroPacketModeEnabled, on: self)
            .store(in: &cancellables)
        
        Publishers.CombineLatest(appSettings.$developerOptionsEnabled, SetkaAppServices.shared.$isPlusActive)
            .map { enabled, isPlusActive in enabled && isPlusActive }
            .weakAssign(to: \.state.showDeveloperOptions, on: self)
            .store(in: &cancellables)
        
        SetkaAppServices.shared.$isPlusActive
            .receive(on: DispatchQueue.main)
            .weakAssign(to: \.state.showLabs, on: self)
            .store(in: &cancellables)
        
        appSettings.$linkNewDeviceEnabled
            .weakAssign(to: \.state.showLinkNewDeviceButton, on: self)
            .store(in: &cancellables)
        
        userSession.clientProxy.userAvatarURLPublisher
            .receive(on: DispatchQueue.main)
            .weakAssign(to: \.state.userAvatarURL, on: self)
            .store(in: &cancellables)
        
        userSession.clientProxy.userDisplayNamePublisher
            .receive(on: DispatchQueue.main)
            .weakAssign(to: \.state.userDisplayName, on: self)
            .store(in: &cancellables)
        
        if let cached = SetkaMediaWarmupService.shared.cachedOwnProfile {
            applySetkaProfile(cached)
        }
        
        Task {
            let api = SetkaAPIService(clientProxy: userSession.clientProxy)
            if case .success(let profile) = await api.getSetkaProfile(for: userSession.clientProxy.userID, isOwnUser: true) {
                let normalized = profile.normalized()
                applySetkaProfile(normalized)
                SetkaMediaWarmupService.shared.updateOwnProfile(normalized, mediaProvider: userSession.mediaProvider)
            }
        }
        
        let isSetkaSession = SetkaServer.isSetkaHomeserver(userSession.clientProxy.userIDServerName)
        userSession.sessionSecurityStatePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] securityState in
                guard let self else { return }
                
                switch (securityState.verificationState, securityState.recoveryState) {
                case (.verified, .disabled):
                    state.showSecuritySectionBadge = true
                    state.securitySectionMode = .secureBackup
                case (.verified, .incomplete):
                    state.showSecuritySectionBadge = true
                    state.securitySectionMode = .secureBackup
                case (.unknown, _) where isSetkaSession:
                    state.showSecuritySectionBadge = false
                    state.securitySectionMode = .secureBackup
                case (.unknown, _):
                    state.showSecuritySectionBadge = false
                    state.securitySectionMode = .none
                default:
                    state.showSecuritySectionBadge = false
                    state.securitySectionMode = .secureBackup
                }
            }
            .store(in: &cancellables)
        
        userSession.clientProxy.ignoredUsersPublisher
            .receive(on: DispatchQueue.main)
            .map {
                guard let blockedUsers = $0 else {
                    return false
                }
                
                return !blockedUsers.isEmpty
            }
            .weakAssign(to: \.state.showBlockedUsers, on: self)
            .store(in: &cancellables)
        
        Task {
            await userSession.clientProxy.loadUserAvatarURL()
            await userSession.clientProxy.loadUserDisplayName()
            await state.accountProfileURL = userSession.clientProxy.accountURL(action: .profile)
        }
    }
    
    override func process(viewAction: SettingsScreenViewAction) {
        switch viewAction {
        case .close:
            actionsSubject.send(.close)
        case .linkNewDevice:
            actionsSubject.send(.linkNewDevice)
        case let .manageAccount(url):
            actionsSubject.send(.manageAccount(url: url))
        case .analytics:
            actionsSubject.send(.analytics)
        case .appLock:
            actionsSubject.send(.appLock)
        case .reportBug:
            actionsSubject.send(.reportBug)
        case .about:
            actionsSubject.send(.about)
        case .blockedUsers:
            actionsSubject.send(.blockedUsers)
        case .logout:
            actionsSubject.send(.logout)
        case .secureBackup:
            actionsSubject.send(.secureBackup)
        case .notifications:
            actionsSubject.send(.notifications)
        case .advancedSettings:
            actionsSubject.send(.advancedSettings)
        case .labs:
            actionsSubject.send(.labs)
        case .enableDeveloperOptions:
            appSettings.developerOptionsEnabled.toggle()
        case .developerOptions:
            actionsSubject.send(.developerOptions)
        case .deactivateAccount:
            actionsSubject.send(.deactivateAccount)
        case .setkaMicroPacketModeChanged(let enabled):
            guard appSettings.setkaMicroPacketModeEnabled != enabled else { return }
            appSettings.setkaMicroPacketModeEnabled = enabled
            SetkaTrafficProxyService.applyUserPreference(enabled: enabled)
            state.bindings.isPresentingMicroPacketRestartAlert = true
        case .setQuickReaction(let value):
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            appSettings.setkaQuickReaction = trimmed
            state.quickReaction = trimmed
        case .loadQuickReactionPacks:
            Task { await loadQuickReactionPacks() }
        }
    }

    private func loadQuickReactionPacks() async {
        let service = SetkaAPIService(clientProxy: clientProxy)
        guard case .success(let packs) = await service.getStickerPacks() else { return }
        state.quickReactionEmojiPacks = packs.filter { $0.kind == .emoji && !$0.stickers.isEmpty }
    }
    
    private func applySetkaProfile(_ profile: SetkaProfile) {
        state.statusEmojiMxc = profile.badgeEmojiMxc
        state.profileColorHex = profile.color
        state.profileBackgroundMxc = profile.backgroundMxc
    }
}
