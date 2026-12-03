//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import MatrixRustSDK
import Testing

@MainActor
struct DirectRoomRecipientTests {
    @Test
    func ignoresHistoricalMembersWhenResolvingDMPartner() {
        let leftover = RoomMemberProxyMock(with: .init(userID: "@h9skoq:setka-matrix.ru",
                                                       displayName: "Ghost",
                                                       membership: .leave))
        let partner = RoomMemberProxyMock(with: .init(userID: "@kozlik:setka-matrix.ru",
                                                      displayName: "kozlik",
                                                      membership: .join))
        let members: [RoomMemberProxyProtocol] = [leftover, RoomMemberProxyMock.mockMe, partner]
        let heroes = [RoomHero(userId: partner.userID, displayName: partner.displayName, avatarUrl: nil)]

        let resolved = DirectRoomRecipient.member(from: members,
                                                  ownUserID: RoomMemberProxyMock.mockMe.userID,
                                                  heroes: heroes,
                                                  roomDisplayName: "kozlik")

        #expect(resolved?.userID == partner.userID)
    }

    @Test
    func prefersHeroWhenSeveralPeopleAreJoined() {
        let other = RoomMemberProxyMock.mockAlice
        let partner = RoomMemberProxyMock.mockDan
        let members: [RoomMemberProxyProtocol] = [other, RoomMemberProxyMock.mockMe, partner]
        let heroes = [RoomHero(userId: partner.userID, displayName: partner.displayName, avatarUrl: nil)]

        let resolved = DirectRoomRecipient.member(from: members,
                                                  ownUserID: RoomMemberProxyMock.mockMe.userID,
                                                  heroes: heroes,
                                                  roomDisplayName: partner.displayName)

        #expect(resolved?.userID == partner.userID)
    }

    @Test
    func fallsBackToHeroUserIDBeforeMembersLoad() {
        let heroes = [RoomHero(userId: "@kozlik:setka-matrix.ru", displayName: "kozlik", avatarUrl: nil)]
        let userID = DirectRoomRecipient.userID(from: [],
                                                ownUserID: RoomMemberProxyMock.mockMe.userID,
                                                heroes: heroes,
                                                roomDisplayName: "kozlik")
        #expect(userID == "@kozlik:setka-matrix.ru")
    }

    @Test
    func treatsOfficialServerAccountAsDirectPartner() {
        let server = RoomMemberProxyMock(with: .init(userID: "@server:matrix.setka-matrix.ru",
                                                     displayName: "Сетка",
                                                     membership: .join))
        let members: [RoomMemberProxyProtocol] = [RoomMemberProxyMock.mockMe, server]
        let resolved = DirectRoomRecipient.member(from: members,
                                                  ownUserID: RoomMemberProxyMock.mockMe.userID,
                                                  heroes: [],
                                                  roomDisplayName: "Сетка")
        #expect(resolved?.userID == server.userID)
        #expect(SetkaBotIdentity.directoryLabel(for: resolved?.userID ?? "") == UntranslatedL10n.screenRoomDmServiceNotifications)
    }
}
