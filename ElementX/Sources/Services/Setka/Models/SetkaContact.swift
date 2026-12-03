//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

struct SetkaContact: Equatable, Hashable, Identifiable {
    let roomID: String
    let displayName: String?
    let email: String?
    let phone: String?

    var id: String {
        roomID
    }
}

struct SetkaContactListResponse: Codable {
    let rooms: [String: SetkaContactValue]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try container.decodeIfPresent([String: SetkaContactValue].self, forKey: .rooms) ?? [:]
        rooms = raw.reduce(into: [:]) { result, entry in
            let roomID = entry.key.removingPercentEncoding ?? entry.key
            result[roomID] = entry.value
        }
    }

    private enum CodingKeys: String, CodingKey {
        case rooms
    }
}

struct SetkaContactValue: Codable {
    let displayName: String?
    let email: String?
    let phone: String?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: DynamicCodingKey.self)
        displayName = container.decodeFlexibleString(for: ["display_name", "displayName", "name"])
        email = container.decodeFlexibleString(for: ["email"])
        phone = container.decodeFlexibleString(for: ["phone"])
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(displayName, forKey: .displayName)
        try container.encodeIfPresent(email, forKey: .email)
        try container.encodeIfPresent(phone, forKey: .phone)
    }

    enum CodingKeys: String, CodingKey {
        case displayName = "display_name"
        case email, phone
    }
}

struct SetkaContactBody: Codable {
    let displayName: String?
    let email: String?
    let phone: String?

    enum CodingKeys: String, CodingKey {
        case displayName = "display_name"
        case email, phone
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
