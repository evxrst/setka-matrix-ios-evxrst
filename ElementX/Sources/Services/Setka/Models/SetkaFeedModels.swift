//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum SetkaFeedMode: String {
    case recommended
    case subscriptions
}

enum SetkaFeedTab: Int, CaseIterable, Identifiable {
    case recommended
    case subscriptions
    case channels

    var id: Int {
        rawValue
    }

    var mode: SetkaFeedMode? {
        switch self {
        case .recommended: .recommended
        case .subscriptions: .subscriptions
        case .channels: nil
        }
    }
}

struct SetkaFeedCategory: Codable, Equatable, Identifiable, Hashable {
    let id: String
    let label: String
}

struct SetkaFeedCategoriesResponse: Decodable {
    let categories: [SetkaFeedCategory]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        categories = try container.decodeIfPresent([SetkaFeedCategory].self, forKey: .categories) ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case categories
    }
}

struct SetkaFeedLikeResult: Equatable {
    let liked: Bool
    let likeCount: Int
}

struct SetkaFeedLikeResponse: Decodable {
    let liked: Bool
    let likeCount: Int

    enum CodingKeys: String, CodingKey {
        case liked
        case likeCount = "like_count"
    }

    func toDomain() -> SetkaFeedLikeResult {
        .init(liked: liked, likeCount: likeCount)
    }
}

struct SetkaFeedViewResponse: Decodable {
    let viewCount: Int

    enum CodingKeys: String, CodingKey {
        case viewCount = "view_count"
    }
}

struct SetkaFeedPost: Equatable, Identifiable, Codable {
    var id: String {
        eventID
    }

    let eventID: String
    let roomID: String
    let sender: String
    let createdAt: Int64
    let msgtype: String
    let body: String
    let mediaMXC: String?
    var commentCount: Int
    var viewCount: Int
    var likeCount: Int
    var liked: Bool
    var subscribed: Bool
    var isMember: Bool
    let channelName: String?
    let channelAvatar: String?
    let categoryLabel: String?

    var isVisibleInFeed: Bool {
        if !body.isEmpty { return true }
        if mediaMXC != nil, Self.mediaMsgtypes.contains(msgtype) { return true }
        return false
    }

    var isVideoNote: Bool {
        guard mediaMXC != nil else { return false }
        guard msgtype == "m.video" || msgtype == "m.file" else { return false }
        return SetkaTimelineHelper.isVideoNote(filename: body)
    }

    var commentsButtonLabel: String {
        "\(commentCount)"
    }

    /// Friendly body for UI (never expose `video-note-….mp4` to the user).
    var displayBody: String {
        SetkaTimelineHelper.displayBodyIfVideoNoteFilename(body)
    }

    /// Matrix media filename passed to the SDK when decrypting/downloading (e.g. `video-note-….mp4`).
    var mediaFilename: String? {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if isVideoNote { return trimmed }
        if trimmed.hasPrefix("mxc://") { return nil }
        let lowercased = trimmed.lowercased()
        if lowercased.hasSuffix(".mp4") || lowercased.hasSuffix(".mov") || lowercased.hasSuffix(".m4v") {
            return trimmed
        }
        return nil
    }

    private static let mediaMsgtypes: Set = ["m.image", "m.video", "m.audio", "m.file", "m.sticker"]
}

struct SetkaFeedPage: Equatable {
    var posts: [SetkaFeedPost]
    var nextBatch: String?
}

struct SetkaFeedPageResponse: Decodable {
    let posts: [SetkaFeedPostWire]
    let nextBatch: String?

    enum CodingKeys: String, CodingKey {
        case posts
        case nextBatch = "next_batch"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        posts = try container.decodeIfPresent([SetkaFeedPostWire].self, forKey: .posts) ?? []
        nextBatch = try container.decodeIfPresent(String.self, forKey: .nextBatch)
    }

    func toDomain() -> SetkaFeedPage {
        SetkaFeedPage(posts: posts.compactMap { $0.toDomain() }.filter(\.isVisibleInFeed),
                      nextBatch: nextBatch?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty)
    }
}

struct SetkaFeedPostWire: Decodable {
    let eventID: String?
    let roomID: String?
    let sender: String?
    let createdAt: Int64?
    let msgtype: String?
    let body: String?
    let mediaMXC: String?
    let commentCount: Int?
    let viewCount: Int?
    let likeCount: Int?
    let liked: Bool?
    let subscribed: Bool?
    let roomName: String?
    let roomAvatarURL: String?
    let categoryLabel: String?

    enum CodingKeys: String, CodingKey {
        case sender, body, liked, subscribed, comments, stats
        case eventID = "event_id"
        case roomID = "room_id"
        case createdAt = "created_at"
        case msgtype
        case mediaMXC = "media_mxc"
        case commentCount = "comment_count"
        case commentsCount = "comments_count"
        case replyCount = "reply_count"
        case threadCount = "thread_count"
        case viewCount = "view_count"
        case likeCount = "like_count"
        case roomName = "room_name"
        case roomAvatarURL = "room_avatar_url"
        case categoryLabel = "category_label"
        case unsigned
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        eventID = try container.decodeIfPresent(String.self, forKey: .eventID)
        roomID = try container.decodeIfPresent(String.self, forKey: .roomID)
        sender = try container.decodeIfPresent(String.self, forKey: .sender)
        createdAt = Self.decodeInt64(from: container, key: .createdAt)
        msgtype = try container.decodeIfPresent(String.self, forKey: .msgtype)
        body = try container.decodeIfPresent(String.self, forKey: .body)
        mediaMXC = try container.decodeIfPresent(String.self, forKey: .mediaMXC)
        liked = try container.decodeIfPresent(Bool.self, forKey: .liked)
        subscribed = try container.decodeIfPresent(Bool.self, forKey: .subscribed)
        roomName = try container.decodeIfPresent(String.self, forKey: .roomName)
        roomAvatarURL = try container.decodeIfPresent(String.self, forKey: .roomAvatarURL)
        categoryLabel = try container.decodeIfPresent(String.self, forKey: .categoryLabel)
        viewCount = Self.decodeInt(from: container, key: .viewCount)
        likeCount = Self.decodeInt(from: container, key: .likeCount)
        commentCount = Self.decodeCommentCount(from: container)
    }

    static func threadCount(fromEventJSON data: Data) -> Int? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return threadCount(fromEventObject: object)
    }

    func toDomain() -> SetkaFeedPost? {
        let eventID = eventID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let roomID = roomID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !eventID.isEmpty, !roomID.isEmpty else { return nil }

        let parsed = Self.parseFields(msgtype: msgtype?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                                      body: body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                                      mediaMXC: mediaMXC?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty)

        return SetkaFeedPost(eventID: eventID,
                             roomID: roomID,
                             sender: sender ?? "",
                             createdAt: createdAt ?? 0,
                             msgtype: parsed.msgtype,
                             body: parsed.body,
                             mediaMXC: parsed.mediaMXC,
                             commentCount: commentCount ?? 0,
                             viewCount: viewCount ?? 0,
                             likeCount: likeCount ?? 0,
                             liked: liked ?? false,
                             subscribed: subscribed ?? false,
                             isMember: false,
                             channelName: roomName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
                             channelAvatar: roomAvatarURL?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
                             categoryLabel: categoryLabel?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty)
    }

    private static let knownMsgtypes: Set = [
        "m.text", "m.image", "m.video", "m.audio", "m.file", "m.notice", "m.emote", "m.sticker"
    ]

    private static func decodeCommentCount(from container: KeyedDecodingContainer<CodingKeys>) -> Int? {
        let keys: [CodingKeys] = [.commentCount, .commentsCount, .comments, .replyCount, .threadCount]
        var values: [Int] = []
        for key in keys {
            if let value = decodeInt(from: container, key: key) {
                values.append(value)
            }
        }
        if let stats = try? container.nestedContainer(keyedBy: CodingKeys.self, forKey: .stats) {
            for key in keys {
                if let value = decodeInt(from: stats, key: key) {
                    values.append(value)
                }
            }
        }
        if let unsignedCount = decodeUnsignedThreadCount(from: container) {
            values.append(unsignedCount)
        }
        return values.max()
    }

    private static func decodeUnsignedThreadCount(from container: KeyedDecodingContainer<CodingKeys>) -> Int? {
        struct DynamicKey: CodingKey {
            var stringValue: String
            init?(stringValue: String) { self.stringValue = stringValue }
            var intValue: Int? { nil }
            init?(intValue: Int) { nil }
        }

        guard let unsigned = try? container.nestedContainer(keyedBy: DynamicKey.self, forKey: .unsigned) else {
            return nil
        }
        let relationsKey = DynamicKey(stringValue: "m.relations")
        let threadKey = DynamicKey(stringValue: "m.thread")
        let countKey = DynamicKey(stringValue: "count")
        guard let relationsKey,
              let threadKey,
              let countKey,
              let relations = try? unsigned.nestedContainer(keyedBy: DynamicKey.self, forKey: relationsKey),
              let thread = try? relations.nestedContainer(keyedBy: DynamicKey.self, forKey: threadKey) else {
            return nil
        }
        if let value = try? thread.decode(Int.self, forKey: countKey) {
            return value
        }
        if let value = try? thread.decode(String.self, forKey: countKey) {
            return Int(value.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return nil
    }

    static func threadCount(fromEventObject object: [String: Any]) -> Int? {
        let unsigned = (object["unsigned"] as? [String: Any]) ?? [:]
        let relations = (unsigned["m.relations"] as? [String: Any]) ?? [:]
        if let thread = relations["m.thread"] as? [String: Any] {
            if let count = thread["count"] as? Int {
                return count
            }
            if let count = thread["count"] as? Double {
                return Int(count)
            }
            if let count = thread["count"] as? String {
                return Int(count.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
        return nil
    }

    private static func decodeInt(from container: KeyedDecodingContainer<CodingKeys>, key: CodingKeys) -> Int? {
        if let value = try? container.decode(Int.self, forKey: key) {
            return value
        }
        if let value = try? container.decode(Double.self, forKey: key) {
            return Int(value)
        }
        if let value = try? container.decode(String.self, forKey: key) {
            return Int(value.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return nil
    }

    private static func decodeInt64(from container: KeyedDecodingContainer<CodingKeys>, key: CodingKeys) -> Int64? {
        if let value = try? container.decode(Int64.self, forKey: key) {
            return value
        }
        if let value = try? container.decode(Int.self, forKey: key) {
            return Int64(value)
        }
        if let value = try? container.decode(String.self, forKey: key) {
            return Int64(value.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return nil
    }

    private static func parseFields(msgtype: String, body: String, mediaMXC: String?) -> (msgtype: String, body: String, mediaMXC: String?) {
        var msgtype = msgtype
        var body = body
        var mediaMXC = mediaMXC

        if !knownMsgtypes.contains(msgtype) {
            if msgtype.hasPrefix("mxc://") {
                mediaMXC = msgtype
                msgtype = "m.image"
            } else if body.hasPrefix("mxc://"), !msgtype.isEmpty {
                mediaMXC = body
                body = msgtype
                msgtype = "m.text"
            } else if !msgtype.isEmpty {
                body = msgtype
                msgtype = "m.text"
            }
        }

        if mediaMXC == nil, body.hasPrefix("mxc://") {
            mediaMXC = body
            body = ""
            if msgtype == "m.text" || msgtype.isEmpty {
                msgtype = "m.image"
            }
        }

        if msgtype == "m.sticker", mediaMXC == nil, body.hasPrefix("mxc://") {
            mediaMXC = body
            body = ""
        }

        if msgtype == "m.file", SetkaTimelineHelper.isVideoFile(filename: body, mimeType: nil), mediaMXC != nil {
            msgtype = "m.video"
        }

        if msgtype.isEmpty {
            msgtype = "m.text"
        }

        return (msgtype, body, mediaMXC)
    }
}

struct SetkaChannelPublishBody: Encodable {
    let categoryID: String?

    enum CodingKeys: String, CodingKey {
        case categoryID = "category_id"
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let categoryID, !categoryID.isEmpty {
            try container.encode(categoryID, forKey: .categoryID)
        }
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
