//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum SetkaPlusPurchaseVisibility {
    /// Online checkout is paused. Plus is activated with promo codes only.
    static let showsOffers = false
}

enum SetkaPlusScreenViewModelAction {
    case dismiss
}

extension Notification.Name {
    /// Opens a direct chat with the Setka Plus promo-code bot.
    static let setkaOpenPlusShop = Notification.Name("setkaOpenPlusShop")
}

enum SetkaPlusShopBot {
    /// BotCreator localpart `setkaplus` → `@setkaplus_bot`.
    static let userID = "@setkaplus_bot:matrix.setka-matrix.ru"
}

enum SetkaPlusScreenViewAction {
    case refresh
    case buyPlan(planID: String)
    case redeemVoucher
    case dismissPaymentResult
    case dismiss
}

struct SetkaPlusScreenViewState: BindableState {
    var isLoading = true
    var subscription: SetkaPlusSubscription?
    var plans: [SetkaPlusPlan] = []
    var checkoutConfig = SetkaPlusCheckoutConfig()
    var busyPlanID: String?
    var isRedeemingVoucher = false
    var error: String?

    var bindings: SetkaPlusScreenViewStateBindings
}

struct SetkaPlusScreenViewStateBindings {
    var alertInfo: AlertInfo<SetkaPlusScreenAlertType>?
    var voucherCode = ""
}

enum SetkaPlusScreenAlertType: Hashable {
    case error
}
