//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

struct SetkaProfile: Codable, Equatable {
    var bio: String?
    var color: String?
    var badgeEmojiMxc: String?
    var statusEmojiMxc: String?
    var backgroundMxc: String?
    var email: String?
    var phone: String?
    var presenceState: String?

    init(bio: String? = nil,
         color: String? = nil,
         badgeEmojiMxc: String? = nil,
         statusEmojiMxc: String? = nil,
         backgroundMxc: String? = nil,
         email: String? = nil,
         phone: String? = nil,
         presenceState: String? = nil) {
        self.bio = bio
        self.color = color
        self.badgeEmojiMxc = badgeEmojiMxc
        self.statusEmojiMxc = statusEmojiMxc
        self.backgroundMxc = backgroundMxc
        self.email = email
        self.phone = phone
        self.presenceState = presenceState
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: DynamicCodingKey.self)
        bio = container.decodeFlexibleString(for: ["bio"])
        color = container.decodeFlexibleString(for: ["color"])
        badgeEmojiMxc = container.decodeFlexibleString(for: ["badge_emoji_mxc", "badgeEmojiMxc"])
        statusEmojiMxc = container.decodeFlexibleString(for: ["status_emoji_mxc", "statusEmojiMxc"])
        backgroundMxc = container.decodeFlexibleString(for: ["background_mxc",
                                                             "backgroundMxc",
                                                             "animated_background_mxc",
                                                             "banner_mxc",
                                                             "background"])
        email = container.decodeFlexibleString(for: ["email"])
        phone = container.decodeFlexibleString(for: ["phone"])
        presenceState = container.decodeFlexibleString(for: ["presence_state", "presenceState"])
    }

    enum CodingKeys: String, CodingKey {
        case bio, color, email, phone
        case badgeEmojiMxc = "badge_emoji_mxc"
        case statusEmojiMxc = "status_emoji_mxc"
        case backgroundMxc = "background_mxc"
        case presenceState = "presence_state"
    }
}

extension SetkaProfile {
    var hasProfileDecorations: Bool {
        let fields = [bio, color, badgeEmojiMxc, statusEmojiMxc, backgroundMxc, email, phone, presenceState]
        return fields.contains { value in
            guard let value else { return false }
            return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    /// Drops blank strings so UI treats missing extras as nil.
    func normalized() -> SetkaProfile {
        SetkaProfile(bio: blankToNil(bio),
                     color: blankToNil(color),
                     badgeEmojiMxc: blankToNil(badgeEmojiMxc),
                     statusEmojiMxc: blankToNil(statusEmojiMxc),
                     backgroundMxc: blankToNil(backgroundMxc),
                     email: blankToNil(email),
                     phone: blankToNil(phone),
                     presenceState: blankToNil(presenceState))
    }

    private func blankToNil(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

struct SetkaProfileUpdate: Codable {
    var bio: String?
    var color: String?
    var badgeEmojiMxc: String?
    var statusEmojiMxc: String?
    var backgroundMxc: String?

    enum CodingKeys: String, CodingKey {
        case bio, color
        case badgeEmojiMxc = "badge_emoji_mxc"
        case statusEmojiMxc = "status_emoji_mxc"
        case backgroundMxc = "background_mxc"
    }
}

/// Response for `GET /_matrix/client/v3/setka/users/{id}/profile`.
struct SetkaStructuredProfileResponse: Codable {
    var userID: String?
    var profile: SetkaProfile

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case profile
    }
}

private struct DynamicCodingKey: CodingKey {
    var stringValue: String
    var intValue: Int?

    init?(stringValue: String) {
        self.stringValue = stringValue
        intValue = nil
    }

    init?(intValue: Int) {
        stringValue = String(intValue)
        self.intValue = intValue
    }
}

private extension KeyedDecodingContainer where Key == DynamicCodingKey {
    func decodeFlexibleString(for names: [String]) -> String? {
        for name in names {
            guard let key = DynamicCodingKey(stringValue: name) else { continue }
            if let value = try? decodeIfPresent(String.self, forKey: key)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !value.isEmpty {
                return value
            }
        }
        return nil
    }
}
