//
// Copyright 2025 Element Creations Ltd.
// Copyright 2024-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine

enum ElementCallServiceAction {
    case receivedIncomingCallRequest
    case startCall(roomID: String, isVoiceCall: Bool)
    case endCall(roomID: String)
    case setAudioEnabled(_ enabled: Bool, roomID: String)
}

// sourcery: AutoMockable
protocol ElementCallServiceProtocol {
    var actions: AnyPublisher<ElementCallServiceAction, Never> { get }
    
    var ongoingCallRoomIDPublisher: CurrentValuePublisher<String?, Never> { get }
    
    /// Room ID currently ringing via CallKit, if any.
    var incomingCallRoomIDPublisher: CurrentValuePublisher<String?, Never> { get }
    
    func setClientProxy(_ clientProxy: ClientProxyProtocol)
    
    func setupCallSession(roomID: String, roomDisplayName: String) async
    
    func tearDownCallSession()
    
    func setAudioEnabled(_ enabled: Bool, roomID: String)

    /// Shows the system incoming-call UI for a one-to-one chat. Returns false when another call is already on screen.
    func reportIncomingDirectCall(roomID: String, roomDisplayName: String, isVoiceCall: Bool) -> Bool
}
