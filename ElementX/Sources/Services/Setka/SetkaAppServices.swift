//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import Combine

/// App-wide Setka UI state (deep links, global sheets, Plus subscription cache).
@MainActor
final class SetkaAppServices: ObservableObject {
    static let shared = SetkaAppServices()

    @Published private(set) var sharedPackPreviewModel: SetkaSharedPackPreviewModel?
    @Published private(set) var plusSubscription: SetkaPlusSubscription?
    @Published private(set) var isPlusActive = false
    @Published private(set) var isRefreshingPlus = false
    @Published private(set) var serverRecoveryService: SetkaServerRecoveryService?
    @Published private(set) var plusPaymentCoordinator: SetkaPlusPaymentCoordinator?
    /// Non-nil while the Plus activation confetti overlay should play (🥳 from developer options).
    @Published private(set) var plusCelebrationID: UUID?
    private(set) var contactDisplayNamesByRoomID: [String: String] = [:]
    private(set) var analyticsService: SetkaAnalyticsService?

    private var pendingSharedPackToken: String?
    private(set) var setkaAPIService: SetkaAPIServiceProtocol?
    private var paymentCoordinatorCancellable: AnyCancellable?

    private init() { }

    func configure(clientProxy: ClientProxyProtocol,
                   mediaProvider: MediaProviderProtocol,
                   bootstrapLoginAfterRegistration: Bool = false) {
        let apiService = SetkaAPIService(clientProxy: clientProxy)
        setkaAPIService = apiService
        if sharedPackPreviewModel == nil {
            sharedPackPreviewModel = SetkaSharedPackPreviewModel(setkaAPIService: apiService)
        }
        let recoveryService = SetkaServerRecoveryService(setkaAPIService: apiService,
                                                         secureBackupController: clientProxy.secureBackupController,
                                                         userIDServerName: clientProxy.userIDServerName,
                                                         bootstrapFirstDeviceLogin: bootstrapLoginAfterRegistration)
        serverRecoveryService = recoveryService
        plusPaymentCoordinator = SetkaPlusPaymentCoordinator(setkaAPIService: apiService, userID: clientProxy.userID)
        paymentCoordinatorCancellable = plusPaymentCoordinator?.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
        analyticsService = SetkaAnalyticsService(clientProxy: clientProxy)
        consumePendingSharedPackTokenIfNeeded()
        Task {
            await refreshPlusSubscription()
            await recoveryService.syncWhenReady()
            await warmOwnProfileMedia(clientProxy: clientProxy, mediaProvider: mediaProvider)
        }
    }

    private func warmOwnProfileMedia(clientProxy: ClientProxyProtocol, mediaProvider: MediaProviderProtocol) async {
        let api = SetkaAPIService(clientProxy: clientProxy)
        if case .success(let profile) = await api.getSetkaProfile(for: clientProxy.userID, isOwnUser: true) {
            await SetkaMediaWarmupService.shared.updateOwnProfile(profile, mediaProvider: mediaProvider)
        }
    }

    func reset() {
        sharedPackPreviewModel = nil
        pendingSharedPackToken = nil
        setkaAPIService = nil
        serverRecoveryService = nil
        plusPaymentCoordinator = nil
        paymentCoordinatorCancellable = nil
        analyticsService = nil
        plusSubscription = nil
        isPlusActive = false
        isRefreshingPlus = false
        plusCelebrationID = nil
        contactDisplayNamesByRoomID = [:]
        SetkaMediaWarmupService.shared.resetSessionCache()
    }

    func setContactDisplayNames(_ names: [String: String]) {
        contactDisplayNamesByRoomID = names
    }

    func contactDisplayName(for roomID: String) -> String? {
        SetkaContactHelper.contactDisplayName(from: contactDisplayNamesByRoomID, roomID: roomID)
    }

    /// Plays the same 🥳 confetti as Developer Options after Plus purchase / voucher redeem.
    func celebratePlusActivation() {
        plusCelebrationID = UUID()
    }

    func clearPlusCelebration() {
        plusCelebrationID = nil
    }

    @discardableResult
    func refreshPlusSubscription() async -> SetkaPlusSubscription? {
        guard let setkaAPIService else { return plusSubscription }
        isRefreshingPlus = true
        defer { isRefreshingPlus = false }

        switch await setkaAPIService.getSubscription() {
        case .success(let subscription):
            plusSubscription = subscription
            isPlusActive = subscription?.isActive == true
            return subscription
        case .failure(let error):
            MXLog.error("Setka Plus subscription refresh failed: \(error.localizedDescription)")
            return plusSubscription
        }
    }

    func handlePlusPaymentReturn(_ paymentReturn: SetkaPlusPaymentReturn) {
        plusPaymentCoordinator?.onBrowserReturn(paymentID: paymentReturn.paymentID, outcome: paymentReturn.outcome)
    }

    func openSharedPack(token: String) {
        if let sharedPackPreviewModel {
            sharedPackPreviewModel.present(token: token)
        } else {
            pendingSharedPackToken = token
        }
    }

    private func consumePendingSharedPackTokenIfNeeded() {
        guard let token = pendingSharedPackToken else { return }
        pendingSharedPackToken = nil
        sharedPackPreviewModel?.present(token: token)
    }
}
