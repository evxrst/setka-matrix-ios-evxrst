//
// Copyright 2025 Element Creations Ltd.
// Copyright 2024-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation
import MatrixRustSDK
import OrderedCollections

enum RoomListFilter: Int, CaseIterable, Identifiable {
    var id: Int {
        rawValue
    }
    
    /// Display order: Users → Groups → Feed → Invites → New.
    case people
    case rooms
    case channels
    case invites
    case unreads
    
    static var availableFilters: [RoomListFilter] {
        [.people, .rooms, .invites, .unreads]
    }
    
    var localizedName: String {
        switch self {
        case .people:
            return L10n.screenRoomlistFilterPeople
        case .rooms:
            return UntranslatedL10n.screenRoomlistFilterGroups
        case .channels:
            return UntranslatedL10n.screenHomeTabChannels
        case .unreads:
            return L10n.screenRoomlistFilterUnreads
        case .invites:
            return L10n.screenRoomlistFilterInvites
        }
    }
    
    var incompatibleFilters: [RoomListFilter] {
        // Exclusive tabs — any other filter is incompatible.
        RoomListFilter.availableFilters.filter { $0 != self }
    }
    
    var rustFilter: RoomListEntriesDynamicFilterKind {
        switch self {
        case .people:
            // Setka DMs are often not `m.direct`. «Все» is this list, so invites stay in it too.
            return .any(filters: [.joined, .invite])
        case .rooms:
            return .all(filters: [.category(expect: .group), .joined])
        case .channels:
            return .all(filters: [.category(expect: .group), .joined])
        case .unreads:
            return .all(filters: [.unread, .joined])
        case .invites:
            return .invite
        }
    }
    
    func next(in filters: [RoomListFilter] = availableFilters) -> RoomListFilter? {
        guard let index = filters.firstIndex(of: self), index + 1 < filters.count else { return nil }
        return filters[index + 1]
    }
    
    func previous(in filters: [RoomListFilter] = availableFilters) -> RoomListFilter? {
        guard let index = filters.firstIndex(of: self), index > 0 else { return nil }
        return filters[index - 1]
    }
}

struct RoomListFiltersState {
    private(set) var activeFilters: OrderedSet<RoomListFilter>
    private let appSettings: AppSettings
    
    init(activeFilters: OrderedSet<RoomListFilter> = [.people], appSettings: AppSettings) {
        var resolved = activeFilters.isEmpty ? [.people] : Array(activeFilters)
        resolved.removeAll { $0 == .channels }
        if resolved.isEmpty {
            resolved = [.people]
        }
        self.activeFilters = .init(resolved)
        self.appSettings = appSettings
    }
    
    var showsLowPriorityFilter: Bool {
        false
    }
    
    var selectedFilter: RoomListFilter {
        activeFilters.first ?? .people
    }
    
    var availableFilters: [RoomListFilter] {
        RoomListFilter.availableFilters
    }
    
    var isFiltering: Bool {
        !activeFilters.isEmpty
    }
    
    mutating func selectFilter(_ filter: RoomListFilter) {
        activeFilters = [filter]
    }
    
    mutating func activateFilter(_ filter: RoomListFilter) {
        activeFilters = [filter]
    }
    
    mutating func deactivateFilter(_ filter: RoomListFilter) {
        // Always keep one filter selected.
        if activeFilters.contains(filter), activeFilters.count == 1 {
            return
        }
        activeFilters.remove(filter)
        if activeFilters.isEmpty {
            activeFilters = [.people]
        }
    }
    
    mutating func clearFilters() {
        activeFilters = [.people]
    }
    
    func isFilterActive(_ filter: RoomListFilter) -> Bool {
        activeFilters.contains(filter)
    }
    
    mutating func selectNextFilter() {
        if let next = selectedFilter.next() {
            selectFilter(next)
        }
    }
    
    mutating func selectPreviousFilter() {
        if let previous = selectedFilter.previous() {
            selectFilter(previous)
        }
    }
}

extension AppSettings {
    private static let freePinLimitPerFilter = 3
    
    func pinnedRoomIDs(for filter: RoomListFilter) -> [String] {
        setkaPinnedRoomIDsByFilter[String(filter.rawValue)] ?? []
    }
    
    func isRoomPinned(_ roomID: String, in filter: RoomListFilter) -> Bool {
        pinnedRoomIDs(for: filter).contains(roomID)
    }
    
    /// Pins locally. Newest pin is inserted at the front. Returns `false` when the free limit is hit.
    @discardableResult
    func pinRoom(_ roomID: String, in filter: RoomListFilter, isPlusActive: Bool) -> Bool {
        var map = setkaPinnedRoomIDsByFilter
        var ids = map[String(filter.rawValue)] ?? []
        ids.removeAll { $0 == roomID }
        if !isPlusActive, ids.count >= Self.freePinLimitPerFilter {
            return false
        }
        ids.insert(roomID, at: 0)
        map[String(filter.rawValue)] = ids
        setkaPinnedRoomIDsByFilter = map
        return true
    }
    
    func unpinRoom(_ roomID: String, in filter: RoomListFilter) {
        var map = setkaPinnedRoomIDsByFilter
        var ids = map[String(filter.rawValue)] ?? []
        ids.removeAll { $0 == roomID }
        map[String(filter.rawValue)] = ids
        setkaPinnedRoomIDsByFilter = map
    }
}
