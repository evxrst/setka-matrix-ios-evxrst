//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation

@MainActor
final class SetkaPlusScreenViewModel: StateStoreViewModel<SetkaPlusScreenViewState, SetkaPlusScreenViewAction>, SetkaPlusScreenViewModelProtocol {
    private let setkaAPIService: SetkaAPIServiceProtocol
    private let paymentCoordinator: SetkaPlusPaymentCoordinator?

    private let actionsSubject = PassthroughSubject<SetkaPlusScreenViewModelAction, Never>()
    var actions: AnyPublisher<SetkaPlusScreenViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }

    init(setkaAPIService: SetkaAPIServiceProtocol,
         paymentCoordinator: SetkaPlusPaymentCoordinator? = nil) {
        self.setkaAPIService = setkaAPIService
        self.paymentCoordinator = paymentCoordinator ?? SetkaAppServices.shared.plusPaymentCoordinator

        super.init(initialViewState: SetkaPlusScreenViewState(bindings: .init()))
        Task { await loadData() }
    }

    override func process(viewAction: SetkaPlusScreenViewAction) {
        switch viewAction {
        case .refresh:
            Task { await loadData() }
        case .buyPlan(let planID):
            Task { await buyPlan(planID: planID) }
        case .redeemVoucher:
            Task { await redeemVoucher() }
        case .dismissPaymentResult:
            paymentCoordinator?.dismissResult()
        case .dismiss:
            actionsSubject.send(.dismiss)
        }
    }

    private func loadData() async {
        state.isLoading = true
        state.error = nil

        async let catalogResult = setkaAPIService.getPlansCatalog()
        let subscription = await SetkaAppServices.shared.refreshPlusSubscription()

        switch await catalogResult {
        case .success(let catalog):
            state.subscription = subscription
            state.plans = catalog.plans
            state.checkoutConfig = catalog.checkoutConfig
        case .failure(let error):
            state.subscription = subscription
            state.error = error.localizedDescription
        }

        state.isLoading = false
    }

    @MainActor
    private func buyPlan(planID: String) async {
        guard state.subscription?.isActive != true else {
            state.error = UntranslatedL10n.screenSetkaPlusAlreadyActive
            return
        }
        guard state.checkoutConfig.checkoutEnabled else {
            state.error = UntranslatedL10n.screenSetkaPlusCheckoutDisabled
            return
        }
        guard let plan = state.plans.first(where: { $0.id == planID }) else {
            state.error = UntranslatedL10n.screenSetkaPlusPlanNotFound
            return
        }

        state.busyPlanID = planID
        state.error = nil

        let result = await setkaAPIService.createPayment(plan: plan)
        switch result {
        case .success(let payment):
            SetkaAppServices.shared.analyticsService?.trackEvent(SetkaAnalyticsEvents.plusCheckoutStarted,
                                                                 properties: ["payment_id": payment.paymentId, "plan_id": plan.id])
            paymentCoordinator?.openCheckout(paymentID: payment.paymentId, checkoutURL: payment.checkoutUrl)
            await loadData()
        case .failure(let error):
            state.error = SetkaPlusErrorFormatting.isCheckoutDisabled(error)
                ? UntranslatedL10n.screenSetkaPlusCheckoutDisabled
                : error.localizedDescription
        }

        state.busyPlanID = nil
    }

    @MainActor
    private func redeemVoucher() async {
        let code = state.bindings.voucherCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else { return }

        state.isRedeemingVoucher = true
        state.error = nil

        switch await setkaAPIService.redeemVoucher(code: code) {
        case .success:
            state.bindings.voucherCode = ""
            await SetkaAppServices.shared.refreshPlusSubscription()
            SetkaAppServices.shared.analyticsService?.trackEvent(SetkaAnalyticsEvents.plusSubscriptionActivated,
                                                                 properties: ["source": "voucher"])
            SetkaAppServices.shared.celebratePlusActivation()
            await loadData()
        case .failure(let error):
            state.error = SetkaPlusErrorFormatting.voucherRedeemMessage(for: error)
        }

        state.isRedeemingVoucher = false
    }
}
