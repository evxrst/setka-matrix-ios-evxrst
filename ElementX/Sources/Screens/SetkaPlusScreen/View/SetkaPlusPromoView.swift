//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

struct SetkaPlusPromoView: View {
    let clientProxy: ClientProxyProtocol
    @ObservedObject private var setkaAppServices = SetkaAppServices.shared
    @State private var isLoading = true
    @State private var subscription: SetkaPlusSubscription?
    @State private var plans: [SetkaPlusPlan] = []
    @State private var checkoutConfig = SetkaPlusCheckoutConfig()
    @State private var voucherCode = ""
    @State private var isRedeemingVoucher = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ElementNavigationStack {
            List {
                if let paymentCoordinator = setkaAppServices.plusPaymentCoordinator,
                   paymentCoordinator.flowState != .idle {
                    SetkaPlusPaymentFlowBanner(coordinator: paymentCoordinator) {
                        paymentCoordinator.dismissResult()
                    }
                }

                Section {
                    promoCard
                }

                Section("Подписка") {
                    if isLoading {
                        SetkaLoadingView(message: "Загрузка…", style: .compact)
                    } else {
                        HStack {
                            Text("Статус")
                            Spacer()
                            Text(subscription?.status ?? "Неактивна")
                                .foregroundColor(subscription?.isActive == true ? .green : .secondary)
                        }

                        if let planName = subscription?.planName {
                            HStack {
                                Text("Тариф")
                                Spacer()
                                Text(planName)
                            }
                        }
                    }
                }

                if SetkaPlusPurchaseVisibility.showsOffers, !plans.isEmpty {
                    Section("Доступные тарифы") {
                        ForEach(plans) { plan in
                            planRow(plan)
                        }
                    }
                }

                if checkoutConfig.vouchersEnabled {
                    Section {
                        SetkaPlusVoucherCard(voucherCode: $voucherCode,
                                             isEnabled: true,
                                             isBusy: isRedeemingVoucher,
                                             footerText: checkoutConfig.voucherFooterText,
                                             onRedeem: { Task { await redeemVoucher() } },
                                             onBuyPromo: openPlusShop)
                    } header: {
                        Text(UntranslatedL10n.screenSetkaPlusVoucherSection)
                    }
                }

                if let error {
                    Section {
                        Text(error)
                            .foregroundColor(.red)
                    }
                }
            }
            .navigationTitle("Сетка Плюс")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    SetkaPlusWordmark(style: .navigation)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Закрыть") {
                        dismiss()
                    }
                }
            }
            .task {
                await loadData()
            }
            .overlay {
                if let celebrationID = setkaAppServices.plusCelebrationID {
                    EffectsView(effect: .confetti)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .id(celebrationID)
                }
            }
        }
    }

    private var promoCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SetkaPlusWordmark(style: .promo)

            Text("Расширенные возможности для общения")
                .font(.subheadline)
                .foregroundColor(.secondary)

            VStack(alignment: .leading, spacing: 6) {
                Label("Кастомные стикеры и эмодзи", systemImage: "face.smiling")
                Label("Расширенные настройки профиля", systemImage: "person.circle")
                Label("Приоритетная поддержка", systemImage: "headphones")
            }
            .font(.caption)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [.blue.opacity(0.1), .purple.opacity(0.1)],
                                   startPoint: .topLeading,
                                   endPoint: .bottomTrailing))
        .cornerRadius(12)
    }

    private func planRow(_ plan: SetkaPlusPlan) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(plan.name)
                    .font(.headline)
                Spacer()
                Text("\(Int(plan.priceRub)) ₽")
                    .font(.headline)
                    .foregroundColor(.blue)
            }

            Text("\(plan.durationDays) дней")
                .font(.subheadline)
                .foregroundColor(.secondary)

            if checkoutConfig.checkoutEnabled {
                Button("Купить") {
                    Task { await buyPlan(plan) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(subscription?.isActive == true)
            }
        }
        .padding(.vertical, 4)
    }

    private func loadData() async {
        let service = SetkaAPIService(clientProxy: clientProxy)
        async let catalogResult = service.getPlansCatalog()

        subscription = await SetkaAppServices.shared.refreshPlusSubscription()
        if case .success(let catalog) = await catalogResult {
            plans = catalog.plans
            checkoutConfig = catalog.checkoutConfig
        }

        isLoading = false
    }

    private func buyPlan(_ plan: SetkaPlusPlan) async {
        let service = SetkaAPIService(clientProxy: clientProxy)
        let result = await service.createPayment(plan: plan)
        switch result {
        case .success(let payment):
            SetkaAppServices.shared.analyticsService?.trackEvent(SetkaAnalyticsEvents.plusCheckoutStarted,
                                                                 properties: ["payment_id": payment.paymentId, "plan_id": plan.id])
            SetkaAppServices.shared.plusPaymentCoordinator?.openCheckout(paymentID: payment.paymentId, checkoutURL: payment.checkoutUrl)
            await loadData()
        case .failure(let err):
            error = SetkaPlusErrorFormatting.isCheckoutDisabled(err)
                ? UntranslatedL10n.screenSetkaPlusCheckoutDisabled
                : err.localizedDescription
        }
    }

    private func openPlusShop() {
        dismiss()
        NotificationCenter.default.post(name: .setkaOpenPlusShop, object: nil)
    }

    private func redeemVoucher() async {
        let service = SetkaAPIService(clientProxy: clientProxy)
        isRedeemingVoucher = true
        defer { isRedeemingVoucher = false }

        switch await service.redeemVoucher(code: voucherCode) {
        case .success:
            voucherCode = ""
            await SetkaAppServices.shared.refreshPlusSubscription()
            SetkaAppServices.shared.analyticsService?.trackEvent(SetkaAnalyticsEvents.plusSubscriptionActivated,
                                                                 properties: ["source": "voucher"])
            SetkaAppServices.shared.celebratePlusActivation()
            await loadData()
        case .failure(let err):
            error = SetkaPlusErrorFormatting.voucherRedeemMessage(for: err)
        }
    }
}
