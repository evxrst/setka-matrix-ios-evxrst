//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import MatrixRustSDK

/// Resolves the other person in a 1:1 / direct room.
///
/// `membersPublisher` includes historical leave/ban/invite entries, so taking
/// `first { $0.userID != ownUserID }` can open the wrong profile.
enum DirectRoomRecipient {
    static func member(from members: [RoomMemberProxyProtocol],
                       ownUserID: String,
                       heroes: [RoomHero],
                       roomDisplayName: String?) -> RoomMemberProxyProtocol? {
        let others = members.filter { $0.userID != ownUserID }
        let joined = others.filter { $0.membership == .join }
        let heroIDs = heroes.map(\.userId).filter { $0 != ownUserID }

        if joined.count == 1 {
            return joined[0]
        }

        if let match = matchingDisplayName(joined, roomDisplayName: roomDisplayName)
            ?? matchingDisplayName(others, roomDisplayName: roomDisplayName) {
            return match
        }

        if let heroMember = firstMember(in: joined, matching: heroIDs) {
            return heroMember
        }

        let humans = joined.filter { member in
            !SetkaBotIdentity.isBotOrServiceUserID(member.userID) && !member.isServiceMember
        }
        if humans.count == 1 {
            return humans[0]
        }
        if let heroHuman = firstMember(in: humans, matching: heroIDs) {
            return heroHuman
        }

        return joined.first
            ?? others.first(where: { $0.membership == .invite })
            ?? firstMember(in: others, matching: heroIDs)
            ?? others.first
    }

    static func userID(from members: [RoomMemberProxyProtocol],
                       ownUserID: String,
                       heroes: [RoomHero],
                       roomDisplayName: String?) -> String? {
        if let member = member(from: members,
                               ownUserID: ownUserID,
                               heroes: heroes,
                               roomDisplayName: roomDisplayName) {
            return member.userID
        }

        if let match = heroes.first(where: { hero in
            hero.userId != ownUserID && namesMatch(hero.displayName, roomDisplayName)
        }) {
            return match.userId
        }

        return heroes.first { $0.userId != ownUserID }?.userId
    }

    private static func firstMember(in members: [RoomMemberProxyProtocol], matching userIDs: [String]) -> RoomMemberProxyProtocol? {
        for userID in userIDs {
            if let member = members.first(where: { $0.userID == userID }) {
                return member
            }
        }
        return nil
    }

    private static func matchingDisplayName(_ members: [RoomMemberProxyProtocol],
                                            roomDisplayName: String?) -> RoomMemberProxyProtocol? {
        members.first { namesMatch($0.displayName, roomDisplayName) || namesMatch(localpart(of: $0.userID), roomDisplayName) }
    }

    private static func namesMatch(_ lhs: String?, _ rhs: String?) -> Bool {
        guard let lhs = lhs?.trimmingCharacters(in: .whitespacesAndNewlines), !lhs.isEmpty,
              let rhs = rhs?.trimmingCharacters(in: .whitespacesAndNewlines), !rhs.isEmpty else {
            return false
        }
        return lhs.caseInsensitiveCompare(rhs) == .orderedSame
    }

    private static func localpart(of userID: String) -> String? {
        guard userID.hasPrefix("@") else { return nil }
        let withoutAt = userID.dropFirst()
        guard let colon = withoutAt.firstIndex(of: ":") else { return String(withoutAt) }
        return String(withoutAt[..<colon])
    }
}

extension JoinedRoomProxyProtocol {
    var directRecipient: RoomMemberProxyProtocol? {
        DirectRoomRecipient.member(from: membersPublisher.value,
                                   ownUserID: ownUserID,
                                   heroes: infoPublisher.value.heroes,
                                   roomDisplayName: infoPublisher.value.displayName)
    }

    var directRecipientUserID: String? {
        DirectRoomRecipient.userID(from: membersPublisher.value,
                                   ownUserID: ownUserID,
                                   heroes: infoPublisher.value.heroes,
                                   roomDisplayName: infoPublisher.value.displayName)
    }

    /// Official `@server` rooms are often created as normal rooms, not `m.direct`.
    var isDirectStyleChat: Bool {
        infoPublisher.value.isDirect
            || infoPublisher.value.isDM
            || SetkaBotIdentity.isServiceNotifications(directRecipientUserID ?? "")
    }
}
