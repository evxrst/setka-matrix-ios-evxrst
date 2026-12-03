//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine

@MainActor
protocol SetkaIncomingCallViewModelProtocol {
    var actionsPublisher: AnyPublisher<SetkaIncomingCallViewModelAction, Never> { get }
    var context: SetkaIncomingCallViewModel.Context { get }
}
