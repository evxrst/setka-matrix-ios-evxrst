//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine

protocol SetkaPlusScreenViewModelProtocol {
    var actions: AnyPublisher<SetkaPlusScreenViewModelAction, Never> { get }
    var context: SetkaPlusScreenViewModel.Context { get }
}
