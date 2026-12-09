//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

struct SetkaPlusScreenView: View {
    @ObservedObject var context: SetkaPlusScreenViewModel.Context
    @ObservedObject private var setkaAppServices = SetkaAppServices.shared

    var body: some View {
        Group {
            if context.viewState.isLoading {
                SetkaLoadingView(message: "Загрузка…")
            } else {
                content
            }
        }
        .navigationTitle("Сетка Плюс")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                SetkaPlusWordmark(style: .navigation)
            }
        }
        .setkaLoadingOverlay(context.viewState.busyPlanID != nil, message: "Оформление…")
        .overlay {
            if let celebrationID = setkaAppServices.plusCelebrationID {
                EffectsView(effect: .confetti)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .id(celebrationID)
            }
        }
    }

    private var content: some View {
        List {
            if let paymentCoordinator = setkaAppServices.plusPaymentCoordinator,
               paymentCoordinator.flowState != .idle {
                Section {
                    SetkaPlusPaymentFlowBanner(coordinator: paymentCoordinator) {
                        context.send(viewAction: .dismissPaymentResult)
                    }
                }
            }

            subscriptionSection
            if SetkaPlusPurchaseVisibility.showsOffers {
                plansSection
            }

            if context.viewState.checkoutConfig.vouchersEnabled {
                Section {
                    SetkaPlusVoucherCard(voucherCode: $context.voucherCode,
                                         isEnabled: true,
                                         isBusy: context.viewState.isRedeemingVoucher,
                                         footerText: context.viewState.checkoutConfig.voucherFooterText,
                                         onRedeem: { context.send(viewAction: .redeemVoucher) },
                                         onBuyPromo: {
                                             NotificationCenter.default.post(name: .setkaOpenPlusShop, object: nil)
                                         })
                } header: {
                    Text(UntranslatedL10n.screenSetkaPlusVoucherSection)
                        .compoundListSectionHeader()
                }
            }

            if SetkaPlusPurchaseVisibility.showsOffers, !context.viewState.checkoutConfig.checkoutEnabled {
                Section {
                    Text(UntranslatedL10n.screenSetkaPlusCheckoutDisabled)
                        .font(.compound.bodyMD)
                        .foregroundColor(.compound.textSecondary)
                }
            }

            if let error = context.viewState.error {
                Section {
                    Text(error)
                        .font(.compound.bodyMD)
                        .foregroundColor(.compound.textCriticalPrimary)
                }
            }
        }
        .compoundList()
        .refreshable {
            context.send(viewAction: .refresh)
        }
    }

    private var subscriptionSection: some View {
        Section("Подписка") {
            if let subscription = context.viewState.subscription, subscription.isActive {
                HStack(spacing: 8) {
                    Text("Статус")
                    Spacer()
                    Text(subscription.status)
                        .foregroundColor(.compound.textSuccessPrimary)
                }
                if let planName = subscription.planName {
                    HStack(spacing: 8) {
                        Text("Тариф")
                        Spacer()
                        Text(planName)
                    }
                }
                if let expiresAtText = formattedSubscriptionDate(subscription.expiresAt) {
                    HStack(spacing: 8) {
                        Text("Действует до")
                        Spacer()
                        Text(expiresAtText)
                            .foregroundColor(.compound.textSecondary)
                    }
                }
            } else {
                Text("Нет активной подписки")
                    .foregroundColor(.compound.textSecondary)
            }
        }
    }

    private var plansSection: some View {
        Section("Доступные тарифы") {
            if context.viewState.plans.isEmpty {
                Text("Нет доступных тарифов")
                    .foregroundColor(.compound.textSecondary)
            } else {
                ForEach(context.viewState.plans) { plan in
                    planRow(plan)
                }
            }
        }
    }

    private func planRow(_ plan: SetkaPlusPlan) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(plan.name)
                    .font(.compound.bodyLGSemibold)
                Spacer()
                Text("\(Int(plan.priceRub)) ₽")
                    .font(.compound.bodyLGSemibold)
                    .foregroundColor(.compound.textActionAccent)
            }

            Text("\(plan.durationDays) дн.")
                .font(.compound.bodyMD)
                .foregroundColor(.compound.textSecondary)

            if !plan.features.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(plan.features, id: \.self) { feature in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.compound.textSuccessPrimary)
                                .font(.caption)
                            Text(feature)
                                .font(.compound.bodySM)
                        }
                    }
                }
            }

            if let subscription = context.viewState.subscription, subscription.isActive {
                if isCurrentPlan(plan, subscription: subscription) {
                    Text("Текущий тариф")
                        .font(.compound.bodySM)
                        .foregroundColor(.compound.textSuccessPrimary)
                } else {
                    Text("Активна другая подписка")
                        .font(.compound.bodySM)
                        .foregroundColor(.compound.textSecondary)
                }
            } else if context.viewState.checkoutConfig.checkoutEnabled {
                Button {
                    context.send(viewAction: .buyPlan(planID: plan.id))
                } label: {
                    if context.viewState.busyPlanID == plan.id {
                        ProgressView()
                            .tint(.compound.iconAccentPrimary)
                            .frame(maxWidth: .infinity)
                    } else {
                        Text("Купить")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.compound(.primary))
                .disabled(context.viewState.busyPlanID != nil)
            }
        }
        .padding(.vertical, 4)
    }

    private func formattedSubscriptionDate(_ timestamp: Int64) -> String? {
        guard timestamp > 0 else { return nil }
        let seconds = timestamp > 9_999_999_999 ? TimeInterval(timestamp) / 1000 : TimeInterval(timestamp)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: Date(timeIntervalSince1970: seconds))
    }

    private func isCurrentPlan(_ plan: SetkaPlusPlan, subscription: SetkaPlusSubscription) -> Bool {
        let normalizedPlanName = plan.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normalizedSubscriptionPlanName = subscription.planName?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        if let normalizedSubscriptionPlanName,
           !normalizedSubscriptionPlanName.isEmpty,
           normalizedSubscriptionPlanName == normalizedPlanName {
            return true
        }

        if let subscriptionDurationDays = subscription.durationDays,
           let subscriptionAmountRub = subscription.amountRub,
           subscriptionDurationDays == plan.durationDays,
           abs(subscriptionAmountRub - plan.priceRub) < 0.001 {
            return true
        }

        return false
    }
}
