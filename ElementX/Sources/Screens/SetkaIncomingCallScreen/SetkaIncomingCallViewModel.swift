//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine

typealias SetkaIncomingCallViewModelType = StateStoreViewModelV2<SetkaIncomingCallViewState, SetkaIncomingCallViewAction>

class SetkaIncomingCallViewModel: SetkaIncomingCallViewModelType, SetkaIncomingCallViewModelProtocol {
    private let actionsSubject: PassthroughSubject<SetkaIncomingCallViewModelAction, Never> = .init()
    
    var actionsPublisher: AnyPublisher<SetkaIncomingCallViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    init(roomID: String,
         roomName: String,
         avatar: RoomAvatar,
         isVoiceCall: Bool,
         mediaProvider: MediaProviderProtocol?) {
        super.init(initialViewState: SetkaIncomingCallViewState(roomID: roomID,
                                                                roomName: roomName,
                                                                avatar: avatar,
                                                                isVoiceCall: isVoiceCall),
                   mediaProvider: mediaProvider)
    }
    
    override func process(viewAction: SetkaIncomingCallViewAction) {
        switch viewAction {
        case .accept:
            actionsSubject.send(.accept(roomID: state.roomID, isVoiceCall: state.isVoiceCall))
        case .decline:
            actionsSubject.send(.decline(roomID: state.roomID))
        }
    }
}
