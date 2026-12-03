//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum SetkaChannelDiscoveryViewModelAction {
    case openRoom(roomID: String)
    case dismiss
}

enum SetkaChannelDiscoveryViewAction {
    case refresh
    case select(SetkaPublicChannel)
    case dismiss
}

struct SetkaChannelDiscoveryViewState: BindableState {
    var isLoading = false
    var channels: [SetkaPublicChannel] = []
    var filteredChannels: [SetkaPublicChannel] = []
    var errorMessage: String?
    var bindings = SetkaChannelDiscoveryViewStateBindings()
}

struct SetkaChannelDiscoveryViewStateBindings {
    var searchQuery = ""
}

typealias SetkaChannelDiscoveryViewModelType = StateStoreViewModelV2<SetkaChannelDiscoveryViewState, SetkaChannelDiscoveryViewAction>
