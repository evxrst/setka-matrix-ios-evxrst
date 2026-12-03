//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation

@MainActor
protocol SetkaChannelDiscoveryScreenViewModelProtocol {
    var actions: AnyPublisher<SetkaChannelDiscoveryViewModelAction, Never> { get }
    var context: SetkaChannelDiscoveryViewModelType.Context { get }
}

final class SetkaChannelDiscoveryScreenViewModel: SetkaChannelDiscoveryViewModelType, SetkaChannelDiscoveryScreenViewModelProtocol {
    private let setkaAPIService: SetkaAPIServiceProtocol
    private let clientProxy: ClientProxyProtocol
    private let userIndicatorController: UserIndicatorControllerProtocol

    private let actionsSubject = PassthroughSubject<SetkaChannelDiscoveryViewModelAction, Never>()
    var actions: AnyPublisher<SetkaChannelDiscoveryViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }

    init(setkaAPIService: SetkaAPIServiceProtocol,
         clientProxy: ClientProxyProtocol,
         userIndicatorController: UserIndicatorControllerProtocol) {
        self.setkaAPIService = setkaAPIService
        self.clientProxy = clientProxy
        self.userIndicatorController = userIndicatorController
        super.init(initialViewState: SetkaChannelDiscoveryViewState())
        SetkaAppServices.shared.analyticsService?.trackEvent(SetkaAnalyticsEvents.channelDiscoveryViewed)
        Task { await loadChannels() }
    }

    override func process(viewAction: SetkaChannelDiscoveryViewAction) {
        switch viewAction {
        case .refresh:
            Task { await loadChannels() }
        case .select(let channel):
            Task { await openChannel(channel) }
        case .dismiss:
            actionsSubject.send(.dismiss)
        }
    }

    private func loadChannels() async {
        state.isLoading = true
        state.errorMessage = nil
        defer { state.isLoading = false }

        switch await setkaAPIService.getPublicChannels(limit: 80, since: nil) {
        case .success(let page):
            state.channels = page.channels
            state.filteredChannels = page.channels
        case .failure(let error):
            state.errorMessage = error.localizedDescription
        }
    }

    private func openChannel(_ channel: SetkaPublicChannel) async {
        let id = UntranslatedL10n.screenHomeChannelsDiscover
        userIndicatorController.submitIndicator(.init(id: id, type: .modal, title: L10n.commonLoading, persistent: true))
        defer { userIndicatorController.retractIndicatorWithId(id) }

        if clientProxy.roomSummaryForIdentifier(channel.roomID) != nil {
            actionsSubject.send(.openRoom(roomID: channel.roomID))
            return
        }

        switch await clientProxy.joinRoom(channel.roomID, via: []) {
        case .success:
            actionsSubject.send(.openRoom(roomID: channel.roomID))
        case .failure(let error):
            state.errorMessage = error.localizedDescription
        }
    }
}
