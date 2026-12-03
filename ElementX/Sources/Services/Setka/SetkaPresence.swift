//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum SetkaPresence {
    /// Parses Matrix `/presence/.../status` JSON (or a pre-mapped label) into a short Russian status.
    static func text(fromRaw raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        
        if let fromJSON = text(fromJSONPayload: raw) {
            return fromJSON
        }
        return text(fromState: raw)
    }
    
    /// True when the user should show as online (privacy must not hide an active online session).
    static func isOnline(fromRaw raw: String?) -> Bool {
        text(fromRaw: raw) == "В сети"
    }
    
    static func text(fromState state: String) -> String? {
        switch state.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "online", "в сети":
            return "В сети"
        case "recently", "был(-а) недавно":
            return "Был(-а) недавно"
        case "this_week", "был(-а) на этой неделе":
            return "Был(-а) на этой неделе"
        case "long_ago", "long ago", "был(-а) давно":
            return "Был(-а) давно"
        default:
            return nil
        }
    }
    
    private static func text(fromJSONPayload raw: String) -> String? {
        guard let data = raw.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        
        let presence = (json["presence"] as? String)?.lowercased() ?? ""
        let currentlyActive = json["currently_active"] as? Bool ?? false
        let lastActiveAgo = json["last_active_ago"] as? Int ?? -1
        
        // Online status is always authoritative when the user is currently active.
        if presence == "online" || currentlyActive {
            return "В сети"
        }
        
        if lastActiveAgo >= 0 && lastActiveAgo <= (21 * 24 * 60 * 60 * 1000) {
            return "Был(-а) недавно"
        }
        
        return "Был(-а) давно"
    }
}
