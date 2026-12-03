//
// Copyright 2025 Element Creations Ltd.
// Copyright 2024-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

/// One-to-one chats get the system phone UI. Setka direct chats are often not `m.direct`.
enum SetkaCallAudience {
    static func isDirectCall(isDM: Bool, isDirect: Bool, isSpace: Bool, joinedMembers: Int) -> Bool {
        if isSpace {
            return false
        }
        if isDM || isDirect {
            return true
        }
        return joinedMembers > 0 && joinedMembers <= 2
    }
}

/// True while a call screen is on screen, so decorative video and the home-screen sweep can stop.
enum SetkaCallRuntime {
    static let didChange = Notification.Name("setkaCallRuntime")
    @MainActor private(set) static var isActive = false

    @MainActor
    static func setActive(_ active: Bool) {
        guard isActive != active else { return }
        isActive = active
        NotificationCenter.default.post(name: didChange, object: nil)
    }
}

enum ElementCallServiceNotificationKey: String {
    case roomID
    case roomDisplayName
    /// When an incoming call is set to ring, there will be a `m.rtc.notification`event  (MSC4075).
    /// Keep the notification event id as it is needed to decline calls (MSC4310).
    case rtcNotifyEventID
    /// The Date at which the incoming call should stop ringing.
    case expirationDate
    case isVoiceCall
}

let ElementCallServiceNotificationDiscardDelta = 15.0
