//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import MatrixRustSDK

/// Setka «Канал» — broadcast room with threaded comments (Android `SetkaChannelConfig`).
enum SetkaChannelConfig {
    static let topicMarker = SetkaServer.channelTopicMarker
    /// Intended Matrix room type for new channels (not yet sent on create; topic is the live marker).
    static let roomType = "org.setka.channel"
    /// Matches Synapse / Element roles that may post to the channel main feed.
    static let moderatorPowerLevel = 50

    static func isChannelTopic(_ topic: String?) -> Bool {
        guard let topic, !topic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        return topic.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .hasPrefix(topicMarker.lowercased())
    }

    static func isSetkaChannelRoom(topic: String?, homeserver: String?) -> Bool {
        SetkaServer.isSetkaHomeserver(homeserver) && isChannelTopic(topic)
    }

    /// Builds `m.room.topic` so ``isChannelTopic`` is true.
    static func makeTopic(description: String?, tag: String? = nil) -> String {
        formatChannelTopic(userDescription: description, tag: tag)
    }

    static func formatChannelTopic(userDescription: String?, tag: String? = nil) -> String {
        let normalizedTag = normalizeChannelTag(tag)
        let trimmed = userDescription?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var result = topicMarker
        if let normalizedTag {
            result += " #\(normalizedTag)"
        }
        if !trimmed.isEmpty {
            result += " \(trimmed)"
        }
        return result
    }

    static func normalizeChannelTag(_ raw: String?) -> String? {
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "").trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else { return nil }
        let pattern = "^[a-z0-9_]{3,32}$"
        guard trimmed.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil else { return nil }
        return trimmed.lowercased()
    }

    static func parseChannelTag(_ topic: String?) -> String? {
        guard let topic, isChannelTopic(topic) else { return nil }
        var remainder = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = remainder.range(of: topicMarker, options: [.caseInsensitive, .anchored]) {
            remainder.removeSubrange(range)
        }
        remainder = remainder.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !remainder.isEmpty else { return nil }
        let firstToken = remainder.split(separator: " ", maxSplits: 1).first.map(String.init) ?? remainder
        guard firstToken.hasPrefix("#") else { return nil }
        return normalizeChannelTag(firstToken)
    }

    static func formatChannelTagDisplay(_ tag: String?) -> String? {
        guard let normalized = normalizeChannelTag(tag) else { return nil }
        return "#\(normalized)"
    }

    /// User-visible description without the internal marker prefix.
    static func displayTopic(_ topic: String?) -> String? {
        guard let topic, !topic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let trimmed = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isChannelTopic(trimmed) else { return trimmed }
        var description = trimmed
        if let range = description.range(of: topicMarker, options: [.caseInsensitive, .anchored]) {
            description.removeSubrange(range)
        }
        description = description.trimmingCharacters(in: .whitespacesAndNewlines)
        if let tag = parseChannelTag(trimmed), description.hasPrefix("#\(tag)") {
            description = String(description.dropFirst(tag.count + 1)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return description.isEmpty ? nil : description
    }

    static func isDiscoverableJoinRule(_ joinRule: JoinRule?) -> Bool {
        switch joinRule {
        case .public, .knock, .knockRestricted:
            return true
        default:
            return false
        }
    }

    static func canPostToChannelMainFeed(isOwner: Bool, isAdmin: Bool, isModerator: Bool) -> Bool {
        isOwner || isAdmin || isModerator
    }

    /// Threads stay open for subscribers even when `events_default` is 50.
    static func subscribersCanComment(eventsDefault: Int?) -> Bool {
        true
    }

    /// Legacy iOS creates used `events_default = 50`, which blocks subscriber comments unless
    /// Synapse's thread auth patch is installed. Lower to 0 when an admin opens the channel.
    static let legacyBlockingEventsDefault: Int64 = 50
    static let subscriberFriendlyEventsDefault: Int64 = 0

    /// Lowers legacy `events_default = 50` so subscribers can comment in threads.
    /// Main-feed posting remains gated client-side (PL ≥ 50).
    @MainActor
    static func migrateLegacyEventsDefaultIfNeeded(roomProxy: JoinedRoomProxyProtocol,
                                                   powerLevels: RoomPowerLevelsProxyProtocol) async {
        guard isChannelTopic(roomProxy.infoPublisher.value.topic) else { return }
        guard powerLevels.canOwnUserEditRolesAndPermissions() else { return }
        guard powerLevels.values.eventsDefault >= legacyBlockingEventsDefault else { return }

        var changes = RoomPowerLevelChanges()
        changes.eventsDefault = subscriberFriendlyEventsDefault
        switch await roomProxy.applyPowerLevelChanges(changes) {
        case .success:
            MXLog.info("Setka channel: lowered events_default so subscribers can comment")
        case .failure(let error):
            MXLog.error("Setka channel: failed to lower events_default: \(error)")
        }
    }

    static let defaultFeedCategories: [SetkaFeedCategory] = [
        .init(id: "humor", label: "#Юмор"),
        .init(id: "creativity", label: "#Творчество"),
        .init(id: "news", label: "#Новости"),
        .init(id: "tech", label: "#IT"),
        .init(id: "music", label: "#Музыка"),
        .init(id: "education", label: "#Образование"),
        .init(id: "lifestyle", label: "#Lifestyle"),
        .init(id: "games", label: "#Игры")
    ]

    /// Android `SetkaChannelCallPolicy` — calls in channels require moderator+ PL.
    static func canUseChannelCall(isSetkaChannel: Bool, permissionsCanCall: Bool, ownPowerLevel: Int) -> Bool {
        guard permissionsCanCall else { return false }
        guard isSetkaChannel else { return true }
        return ownPowerLevel >= moderatorPowerLevel
    }
}
