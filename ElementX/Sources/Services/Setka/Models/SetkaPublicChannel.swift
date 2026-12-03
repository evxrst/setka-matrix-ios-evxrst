//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

struct SetkaPublicChannel: Codable, Equatable, Identifiable {
    var id: String { roomID }
    let roomID: String
    let name: String?
    let canonicalAlias: String?
    let topic: String?
    let avatarURL: String?
    let numJoinedMembers: Int?

    enum CodingKeys: String, CodingKey {
        case name, topic
        case roomID = "room_id"
        case canonicalAlias = "canonical_alias"
        case avatarURL = "avatar_url"
        case numJoinedMembers = "num_joined_members"
    }
}

struct SetkaPublicChannelsPage: Codable, Equatable {
    let channels: [SetkaPublicChannel]
    let nextBatch: String?

    enum CodingKeys: String, CodingKey {
        case channels
        case nextBatch = "next_batch"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        channels = try container.decodeIfPresent([SetkaPublicChannel].self, forKey: .channels) ?? []
        nextBatch = try container.decodeIfPresent(String.self, forKey: .nextBatch)
    }
}
