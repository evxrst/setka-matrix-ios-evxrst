//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum SetkaThreePIDSettingsScreenViewModelAction {
    case dismiss
}

enum SetkaThreePIDSettingsScreenViewAction {
    case refresh
    case addEmail(String)
    case addPhone(String)
    case submitVerification
    case cancelVerification
    case deleteThreePid(SetkaThreePid)
    case dismiss
}

/// Holds the in-progress 3PID binding session between requesting a token and completing
/// the bind (which requires UIA password confirmation).
struct SetkaPendingThreePidVerification: Equatable {
    let medium: SetkaThreePidMedium
    let address: String
    let sid: String
    let clientSecret: String
}

extension Notification.Name {
    static let setkaPromptThreePID = Notification.Name("io.setka.promptThreePID")
}

struct SetkaThreePIDSettingsScreenViewState: BindableState {
    var isLoading = true
    var isVerifying = false
    var allowsSkip = false
    var threePids: [SetkaThreePid] = []
    var suggestedEmail: String?
    var pendingVerification: SetkaPendingThreePidVerification?
    var error: String?
    var successMessage: String?

    var bindings: SetkaThreePIDSettingsScreenViewStateBindings
}

struct SetkaThreePIDSettingsScreenViewStateBindings {
    var alertInfo: AlertInfo<SetkaThreePIDSettingsScreenAlertType>?
    var showAddEmailSheet = false
    var showAddPhoneSheet = false
    var showVerifySheet = false
    var newEmail = ""
    var newPhone = ""
    var verificationCode = ""
    var password = ""
}

enum SetkaThreePIDSettingsScreenAlertType: Hashable {
    case error
    case deleteConfirm(SetkaThreePid)
}
