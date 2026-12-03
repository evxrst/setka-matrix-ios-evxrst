//
// Copyright 2025 Element Creations Ltd.
// Copyright 2024-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

struct RoomListFiltersEmptyStateView: View {
    let state: RoomListFiltersState
    
    private var emptyStateTitle: String {
        guard let filter = state.activeFilters.first else {
            return L10n.screenRoomlistFilterMixedEmptyStateTitle
        }
        switch filter {
        case .unreads:
            return L10n.screenRoomlistFilterUnreadsEmptyStateTitle
        case .people:
            return L10n.screenRoomlistFilterPeopleEmptyStateTitle
        case .rooms:
            return L10n.screenRoomlistFilterRoomsEmptyStateTitle
        case .channels:
            return UntranslatedL10n.screenRoomlistFilterChannelsEmptyStateTitle
        case .invites:
            return L10n.screenRoomlistFilterInvitesEmptyStateTitle
        }
    }
    
    private var emptyStateSubtitle: String {
        L10n.screenRoomlistFilterMixedEmptyStateSubtitle
    }
    
    var body: some View {
        VStack(spacing: 24) {
            Text(emptyStateTitle)
                .multilineTextAlignment(.center)
                .font(.compound.headingSMSemibold)
                .foregroundColor(.compound.textPrimary)
            
            Text(emptyStateSubtitle)
                .multilineTextAlignment(.center)
                .font(.compound.bodyMD)
                .foregroundColor(.compound.textSecondary)
        }
        .padding(.horizontal, 60)
    }
}

struct RoomListFiltersEmptyStateView_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        VStack(spacing: 24) {
            ForEach(RoomListFilter.allCases) { filter in
                RoomListFiltersEmptyStateView(state: .init(activeFilters: [filter],
                                                           appSettings: .volatile()))
            }
        }
        .padding(.bottom)
        .previewLayout(.sizeThatFits)
    }
}
