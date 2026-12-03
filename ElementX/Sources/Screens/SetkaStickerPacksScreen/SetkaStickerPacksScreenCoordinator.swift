//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI

enum SetkaStickerPacksScreenCoordinatorAction {
    case stickerSent
    case dismiss
}

final class SetkaStickerPacksScreenCoordinator: CoordinatorProtocol {
    private let clientProxy: ClientProxyProtocol
    private let roomID: String?
    private let mediaProvider: MediaProviderProtocol?
    private let userIndicatorController: UserIndicatorControllerProtocol
    private let viewModel: SetkaStickerPacksScreenViewModel
    
    private let actionsSubject = PassthroughSubject<SetkaStickerPacksScreenCoordinatorAction, Never>()
    var actions: AnyPublisher<SetkaStickerPacksScreenCoordinatorAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    init(clientProxy: ClientProxyProtocol,
         roomID: String? = nil,
         mediaProvider: MediaProviderProtocol? = nil,
         userIndicatorController: UserIndicatorControllerProtocol) {
        self.clientProxy = clientProxy
        self.roomID = roomID
        self.mediaProvider = mediaProvider
        self.userIndicatorController = userIndicatorController
        self.viewModel = SetkaStickerPacksScreenViewModel(setkaAPIService: SetkaAPIService(clientProxy: clientProxy))
    }
    
    func toPresentable() -> AnyView {
        AnyView(SetkaStickerPacksScreenView(context: viewModel.context, roomID: roomID, mediaProvider: mediaProvider))
    }
    
    func start() {
        viewModel.actions
            .sink { [weak self] action in
                switch action {
                case .dismiss:
                    self?.actionsSubject.send(.dismiss)
                case .stickerSent:
                    self?.actionsSubject.send(.stickerSent)
                }
            }
            .store(in: &cancellables)
    }
    
    private var cancellables = Set<AnyCancellable>()
}
