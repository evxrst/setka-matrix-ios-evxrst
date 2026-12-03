//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum SetkaLoginVerificationViewModelAction {
    case finished
    case useEmojiVerification
    case useRecoveryKey
}

enum SetkaLoginVerificationViewAction {
    case useEmojiVerification
    case useRecoveryKey
    case retry
    case clearError
}

struct SetkaLoginVerificationViewState: BindableState {
    var isLoading = true
    var ip = ""
    var region = ""
    var statusLoadError = false
    var shouldSkip = false
}

typealias SetkaLoginVerificationViewModelType = StateStoreViewModelV2<SetkaLoginVerificationViewState, SetkaLoginVerificationViewAction>
