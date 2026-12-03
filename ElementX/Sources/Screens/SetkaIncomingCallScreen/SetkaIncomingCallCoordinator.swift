//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI

struct SetkaIncomingCallCoordinatorParameters {
    let roomID: String
    let roomName: String
    let avatar: RoomAvatar
    let isVoiceCall: Bool
    let mediaProvider: MediaProviderProtocol
}

enum SetkaIncomingCallCoordinatorAction {
    case accept(roomID: String, isVoiceCall: Bool)
    case decline(roomID: String)
}

final class SetkaIncomingCallCoordinator: CoordinatorProtocol {
    private let viewModel: SetkaIncomingCallViewModelProtocol
    private let actionsSubject: PassthroughSubject<SetkaIncomingCallCoordinatorAction, Never> = .init()
    private var cancellables = Set<AnyCancellable>()
    
    var actionsPublisher: AnyPublisher<SetkaIncomingCallCoordinatorAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    init(parameters: SetkaIncomingCallCoordinatorParameters) {
        viewModel = SetkaIncomingCallViewModel(roomID: parameters.roomID,
                                               roomName: parameters.roomName,
                                               avatar: parameters.avatar,
                                               isVoiceCall: parameters.isVoiceCall,
                                               mediaProvider: parameters.mediaProvider)
    }
    
    func start() {
        viewModel.actionsPublisher
            .sink { [weak self] action in
                switch action {
                case .accept(let roomID, let isVoiceCall):
                    self?.actionsSubject.send(.accept(roomID: roomID, isVoiceCall: isVoiceCall))
                case .decline(let roomID):
                    self?.actionsSubject.send(.decline(roomID: roomID))
                }
            }
            .store(in: &cancellables)
    }
    
    func toPresentable() -> AnyView {
        AnyView(SetkaIncomingCallScreen(context: viewModel.context))
    }
}
