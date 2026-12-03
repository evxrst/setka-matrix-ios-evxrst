//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation
import MatrixRustSDK

/// Subscribes to Matrix typing notifications for currently visible room-list rooms.
@MainActor
final class RoomListTypingTracker {
    /// Room ID → display names of members who are typing.
    private let subject = CurrentValueSubject<[String: [String]], Never>([:])
    var publisher: CurrentValuePublisher<[String: [String]], Never> {
        subject.asCurrentValuePublisher()
    }
    
    private var handles: [String: TaskHandle] = [:]
    private var typingMembers: [String: [String]] = [:]
    
    func setVisibleRooms(_ rooms: [(id: String, room: Room)]) {
        let visibleIDs = Set(rooms.map(\.id))
        
        for (roomID, handle) in handles where !visibleIDs.contains(roomID) {
            handle.cancel()
            handles.removeValue(forKey: roomID)
            typingMembers.removeValue(forKey: roomID)
        }
        
        for entry in rooms where handles[entry.id] == nil {
            let roomID = entry.id
            let room = entry.room
            handles[roomID] = room.subscribeToTypingNotifications(listener: SDKListener { [weak self] typingUserIDs in
                Task { @MainActor in
                    guard let self else { return }
                    let names = await Self.resolveDisplayNames(userIDs: typingUserIDs, room: room)
                    if self.typingMembers[roomID] != names {
                        if names.isEmpty {
                            self.typingMembers.removeValue(forKey: roomID)
                        } else {
                            self.typingMembers[roomID] = names
                        }
                        self.subject.send(self.typingMembers)
                    }
                }
            })
        }
        
        subject.send(typingMembers)
    }
    
    func stop() {
        for handle in handles.values {
            handle.cancel()
        }
        handles.removeAll()
        typingMembers.removeAll()
        subject.send([:])
    }
    
    private static func resolveDisplayNames(userIDs: [String], room: Room) async -> [String] {
        var names: [String] = []
        names.reserveCapacity(userIDs.count)
        
        for userID in userIDs {
            if let member = try? await room.member(userId: userID),
               let displayName = member.displayName,
               !displayName.isEmpty {
                names.append(displayName)
            } else {
                names.append(localPart(of: userID))
            }
        }
        
        return names
    }
    
    private static func localPart(of userID: String) -> String {
        guard userID.hasPrefix("@") else { return userID }
        let withoutAt = userID.dropFirst()
        if let colon = withoutAt.firstIndex(of: ":") {
            return String(withoutAt[..<colon])
        }
        return String(withoutAt)
    }
}
