//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

struct SetkaLiteConfig: Equatable {
    var maxEventsPerPage = 15
    var maxRoomsPerPage = 30
    var maxEventPagesPerRoom = 3
    var timelineRefreshPages = 5
    var maxKbps = 128
    var pageDelayMs = 150

    enum CodingKeys: String, CodingKey {
        case maxEventsPerPage = "max_events_per_page"
        case maxRoomsPerPage = "max_rooms_per_page"
        case maxEventPagesPerRoom = "max_event_pages_per_room"
        case timelineRefreshPages = "timeline_refresh_pages"
        case maxKbps = "max_kbps"
        case pageDelayMs = "page_delay_ms"
    }
}

extension SetkaLiteConfig: Decodable {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        maxEventsPerPage = try container.decodeIfPresent(Int.self, forKey: .maxEventsPerPage) ?? 15
        maxRoomsPerPage = try container.decodeIfPresent(Int.self, forKey: .maxRoomsPerPage) ?? 30
        maxEventPagesPerRoom = try container.decodeIfPresent(Int.self, forKey: .maxEventPagesPerRoom) ?? 3
        timelineRefreshPages = try container.decodeIfPresent(Int.self, forKey: .timelineRefreshPages) ?? 5
        maxKbps = try container.decodeIfPresent(Int.self, forKey: .maxKbps) ?? 128
        pageDelayMs = try container.decodeIfPresent(Int.self, forKey: .pageDelayMs) ?? 150
    }
}

struct SetkaLiteRoomsPage: Decodable {
    let rooms: [SetkaLiteRoomSummary]
    let hasMore: Bool
    let nextSince: String?

    enum CodingKeys: String, CodingKey {
        case rooms
        case hasMore = "has_more"
        case nextSince = "next_since"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        rooms = try container.decodeIfPresent([SetkaLiteRoomSummary].self, forKey: .rooms) ?? []
        hasMore = try container.decodeIfPresent(Bool.self, forKey: .hasMore) ?? false
        nextSince = try container.decodeIfPresent(String.self, forKey: .nextSince)
    }
}

struct SetkaLiteRoomSummary: Decodable, Equatable {
    let roomID: String
    let name: String?

    enum CodingKeys: String, CodingKey {
        case name
        case roomID = "room_id"
    }
}

struct SetkaLiteEventsPage: Decodable {
    let events: [[String: AnyCodable]]
    let prevToken: String?
    let hasMore: Bool

    enum CodingKeys: String, CodingKey {
        case events
        case prevToken = "prev_token"
        case hasMore = "has_more"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        events = try container.decodeIfPresent([[String: AnyCodable]].self, forKey: .events) ?? []
        prevToken = try container.decodeIfPresent(String.self, forKey: .prevToken)
        hasMore = try container.decodeIfPresent(Bool.self, forKey: .hasMore) ?? false
    }
}

/// Minimal type-erased JSON value for caching lite events.
enum AnyCodable: Codable, Equatable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case object([String: AnyCodable])
    case array([AnyCodable])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .int(value)
        } else if let value = try? container.decode(Double.self) {
            self = .double(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([String: AnyCodable].self) {
            self = .object(value)
        } else if let value = try? container.decode([AnyCodable].self) {
            self = .array(value)
        } else {
            self = .null
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .double(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }
}

enum SetkaLiteSyncPhase: Equatable {
    case idle
    case checking
    case rooms
    case events
    case crypto
    case done
    case failed(String)

    var isActive: Bool {
        switch self {
        case .checking, .rooms, .events, .crypto:
            true
        case .idle, .done, .failed:
            false
        }
    }
}

struct SetkaLiteProbeResult: Equatable {
    var rttMs: Double
    var throughputKbps: Double

    var suggestsLite: Bool {
        throughputKbps < 128 || rttMs > 800
    }
}
