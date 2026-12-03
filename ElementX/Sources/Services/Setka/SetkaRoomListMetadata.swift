//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

struct SetkaRoomListMetadata: Equatable {
    var isOnline = false
    var badgeEmojiMxc: String?
    var statusEmojiMxc: String?
    /// Accent / solid profile color (hex).
    var colorHex: String?
    /// Profile wallpaper (photo / gif) MXC URL.
    var backgroundMxc: String?
    /// Local contact name from Setka contacts — overrides Matrix display name in the room list.
    var contactDisplayName: String?

    /// Discord-style list-row wallpaper when the peer has a custom profile backdrop.
    var hasListWallpaper: Bool {
        let hasColor = colorHex?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        let hasBackground = backgroundMxc?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        return hasColor || hasBackground
    }
}
