//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI

final class SetkaSettingsHubCoordinator: CoordinatorProtocol {
    private let clientProxy: ClientProxyProtocol
    private let mediaProvider: MediaProviderProtocol?
    private let appSettings: AppSettings
    private let contactsViewModel: SetkaContactsScreenViewModel
    private var cancellables = Set<AnyCancellable>()

    var onOpenRoom: ((String) -> Void)?

    init(clientProxy: ClientProxyProtocol,
         appSettings: AppSettings,
         mediaProvider: MediaProviderProtocol? = nil) {
        self.clientProxy = clientProxy
        self.appSettings = appSettings
        self.mediaProvider = mediaProvider
        contactsViewModel = SetkaContactsScreenViewModel(setkaAPIService: SetkaAPIService(clientProxy: clientProxy),
                                                         clientProxy: clientProxy)

        contactsViewModel.actions
            .sink { [weak self] action in
                if case .openChat(let roomID) = action {
                    self?.onOpenRoom?(roomID)
                }
            }
            .store(in: &cancellables)
    }

    func toPresentable() -> AnyView {
        AnyView(SetkaSettingsHubView(clientProxy: clientProxy,
                                     contactsViewModel: contactsViewModel,
                                     appSettings: appSettings,
                                     mediaProvider: mediaProvider))
    }
}
