//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

struct SetkaIncomingCallViewState: BindableState {
    let roomID: String
    let roomName: String
    let avatar: RoomAvatar
    let isVoiceCall: Bool
}

enum SetkaIncomingCallViewAction {
    case accept
    case decline
}

enum SetkaIncomingCallViewModelAction {
    case accept(roomID: String, isVoiceCall: Bool)
    case decline(roomID: String)
}
