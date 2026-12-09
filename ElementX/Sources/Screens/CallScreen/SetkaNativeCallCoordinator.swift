//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI

enum SetkaNativeCallCoordinatorAction {
    case dismiss
}

final class SetkaNativeCallCoordinator: CoordinatorProtocol {
    private let session: SetkaNativeCallSession
    private let roomAvatar: RoomAvatar
    private let mediaProvider: MediaProviderProtocol?
    private let actionsSubject = PassthroughSubject<SetkaNativeCallCoordinatorAction, Never>()
    private var cancellables = Set<AnyCancellable>()

    var actions: AnyPublisher<SetkaNativeCallCoordinatorAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }

    init(clientProxy: ClientProxyProtocol,
         roomProxy: JoinedRoomProxyProtocol,
         voiceOnly: Bool,
         mediaProvider: MediaProviderProtocol?) {
        session = SetkaNativeCallSession(clientProxy: clientProxy, roomProxy: roomProxy, voiceOnly: voiceOnly)
        roomAvatar = roomProxy.infoPublisher.value.avatar
        self.mediaProvider = mediaProvider
    }

    func stop() {
        session.leave()
    }

    /// Room changes must collapse the call, not hang up.
    func minimize() {
        session.isMinimized = true
    }

    func expand() {
        session.isMinimized = false
    }

    func toPresentable() -> AnyView {
        AnyView(SetkaNativeCallView(session: session,
                                    roomAvatar: roomAvatar,
                                    mediaProvider: mediaProvider) { [weak self] in
                self?.actionsSubject.send(.dismiss)
            })
    }
}
