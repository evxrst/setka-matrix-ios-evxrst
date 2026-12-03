//
// Copyright 2025 Element Creations Ltd.
// Copyright 2024-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import Testing

final class RoomListFiltersStateTests {
    var appSettings: AppSettings
    var state: RoomListFiltersState
    
    init() {
        appSettings = AppSettings.volatile()
        state = RoomListFiltersState(appSettings: appSettings)
    }
    
    @Test
    func initialState() {
        #expect(state.isFiltering)
        #expect(state.activeFilters == [.people])
        #expect(state.availableFilters == RoomListFilter.availableFilters)
        #expect(state.selectedFilter == .people)
    }
    
    @Test
    func selectExclusiveFilters() {
        state.selectFilter(.rooms)
        #expect(state.activeFilters == [.rooms])
        #expect(state.selectedFilter == .rooms)
        
        state.selectFilter(.invites)
        #expect(state.activeFilters == [.invites])
        
        state.selectFilter(.unreads)
        #expect(state.activeFilters == [.unreads])
    }
    
    @Test
    func cannotClearLastFilter() {
        state.selectFilter(.people)
        state.deactivateFilter(.people)
        #expect(state.activeFilters == [.people])
        
        state.clearFilters()
        #expect(state.activeFilters == [.people])
    }
    
    @Test
    func swipeNavigation() {
        state.selectFilter(.people)
        state.selectNextFilter()
        #expect(state.selectedFilter == .rooms)
        
        state.selectNextFilter()
        #expect(state.selectedFilter == .invites)
        
        state.selectNextFilter()
        #expect(state.selectedFilter == .unreads)
        
        state.selectNextFilter()
        #expect(state.selectedFilter == .unreads)
        
        state.selectPreviousFilter()
        #expect(state.selectedFilter == .invites)
    }
}
