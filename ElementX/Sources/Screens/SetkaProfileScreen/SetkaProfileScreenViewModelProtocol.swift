//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine

protocol SetkaProfileScreenViewModelProtocol {
    var actions: AnyPublisher<SetkaProfileScreenViewModelAction, Never> { get }
    var context: SetkaProfileScreenViewModel.Context { get }
}
