//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum SetkaTypingStatus {
    /// Header subtitle under the room name. `nil` when nobody is typing.
    static func headerText(members: [String], isDM: Bool) -> String? {
        guard !members.isEmpty else { return nil }
        if isDM {
            return "печатает…"
        }
        return namedTypingText(members: members)
    }
    
    /// Home chat-list preview when someone is typing in that room. `nil` when nobody is typing.
    static func roomListPreview(members: [String], isDM: Bool) -> String? {
        guard !members.isEmpty else { return nil }
        if isDM {
            return "печатает…"
        }
        return namedTypingText(members: members)
    }
    
    private static func namedTypingText(members: [String]) -> String {
        switch members.count {
        case 1:
            return "\(members[0]) печатает…"
        case 2:
            return "\(members[0]) и \(members[1]) печатают…"
        default:
            return "\(members[0]) и ещё \(members.count - 1) печатают…"
        }
    }
}
