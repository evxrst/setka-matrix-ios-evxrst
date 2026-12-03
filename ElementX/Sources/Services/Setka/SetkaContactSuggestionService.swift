//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

struct SetkaContactSuggestion: Equatable, Identifiable {
    let userID: String
    let roomID: String?
    let displayName: String
    let avatarURL: URL?
    let reason: String

    var id: String {
        userID
    }
}

/// Suggests users worth saving as Setka contacts — recent DMs, unread threads, and active chats.
enum SetkaContactSuggestionService {
    static func buildSuggestions(existingContactRoomIDs: Set<String>,
                                 existingUserIDs: Set<String> = [],
                                 existingDisplayNames: Set<String> = [],
                                 rooms: [RoomSummary],
                                 ownUserID: String,
                                 limit: Int = 12) -> [SetkaContactSuggestion] {
        var scored: [(SetkaContactSuggestion, Int)] = []

        for summary in rooms {
            guard summary.isDirect,
                  summary.joinRequestType == nil,
                  let userID = summary.heroes.first?.userID,
                  userID != ownUserID else {
                continue
            }

            if existingUserIDs.contains(userID) {
                continue
            }
            let roomKeys = SetkaContactHelper.roomIDLookupKeys(summary.id)
            if existingContactRoomIDs.contains(summary.id) || roomKeys.contains(where: existingContactRoomIDs.contains) {
                continue
            }

            var score = 0
            var reason = "Личный чат"

            if summary.hasUnreadMessages || summary.hasUnreadMentions {
                score += 12
                reason = "Непрочитанные сообщения"
            }

            if summary.isFavourite {
                score += 5
            }

            if let lastMessageDate = summary.lastMessageDate {
                let daysSince = Date().timeIntervalSince(lastMessageDate) / 86400
                if daysSince < 1 {
                    score += 10
                    reason = "Переписка сегодня"
                } else if daysSince < 7 {
                    score += 7
                    if reason == "Личный чат" {
                        reason = "Недавняя переписка"
                    }
                } else if daysSince < 30 {
                    score += 3
                }
            }

            let heroName = summary.heroes.first?.displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName = (heroName?.isEmpty == false ? heroName : nil) ?? summary.name
            if displayName.hasPrefix("!") || displayName.hasPrefix("@") {
                continue
            }
            if existingDisplayNames.contains(displayName.lowercased()) {
                continue
            }

            let suggestion = SetkaContactSuggestion(userID: userID,
                                                    roomID: summary.id,
                                                    displayName: displayName,
                                                    avatarURL: summary.avatarURL ?? summary.heroes.first?.avatarURL,
                                                    reason: reason)
            scored.append((suggestion, score))
        }

        return scored
            .sorted { lhs, rhs in
                if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
                return lhs.0.displayName.localizedCaseInsensitiveCompare(rhs.0.displayName) == .orderedAscending
            }
            .prefix(limit)
            .map(\.0)
    }
}
