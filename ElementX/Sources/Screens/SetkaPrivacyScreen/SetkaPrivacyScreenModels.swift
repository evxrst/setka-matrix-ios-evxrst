//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum SetkaPrivacyScreenViewModelAction {
    case dismiss
}

enum SetkaPrivacyScreenViewAction {
    case refresh
    case toggleDiscoverableEmail
    case toggleDiscoverableMsisdn
    case setEmailVisibility(SetkaVisibility)
    case setPhoneVisibility(SetkaVisibility)
    case setLastSeenVisibility(SetkaVisibility)
    case setCallVisibility(SetkaVisibility)
    case dismiss
}

struct SetkaPrivacyScreenViewState: BindableState {
    var isLoading = true
    var privacy: SetkaPrivacy?
    var error: String?

    var bindings: SetkaPrivacyScreenViewStateBindings
}

struct SetkaPrivacyScreenViewStateBindings {
    var alertInfo: AlertInfo<SetkaPrivacyScreenAlertType>?
}

enum SetkaPrivacyScreenAlertType: Hashable {
    case error
}
