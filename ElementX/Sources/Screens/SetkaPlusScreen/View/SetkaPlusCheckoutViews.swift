//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

struct SetkaPlusPaymentFlowBanner: View {
    @ObservedObject var coordinator: SetkaPlusPaymentCoordinator
    let onDismiss: () -> Void

    var body: some View {
        if let message = SetkaPlusPaymentFlowMessage.message(for: coordinator.flowState) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: SetkaPlusPaymentFlowMessage.isSuccess(coordinator.flowState) ? "checkmark.circle.fill" : "clock.fill")
                    .foregroundStyle(SetkaPlusPaymentFlowMessage.isSuccess(coordinator.flowState) ? .green : .orange)

                VStack(alignment: .leading, spacing: 4) {
                    Text(message)
                        .font(.compound.bodySM)
                        .foregroundStyle(.compound.textPrimary)
                }

                Spacer(minLength: 0)

                if SetkaPlusPaymentFlowMessage.isSuccess(coordinator.flowState) || SetkaPlusPaymentFlowMessage.isError(coordinator.flowState) {
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .foregroundStyle(.compound.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
            .background(.compound.bgSubtleSecondary)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }
}

struct SetkaPlusVoucherCard: View {
    @Binding var voucherCode: String
    let isEnabled: Bool
    let isBusy: Bool
    let footerText: String
    let onRedeem: () -> Void
    var onBuyPromo: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(UntranslatedL10n.screenSetkaPlusVoucherTitle)
                .font(.compound.bodyLGSemibold)

            TextField(UntranslatedL10n.screenSetkaPlusVoucherPlaceholder, text: $voucherCode)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            if !footerText.isEmpty {
                Text(footerText)
                    .font(.compound.bodySM)
                    .foregroundStyle(.compound.textSecondary)
            }

            Button(action: onRedeem) {
                if isBusy {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else {
                    Text(UntranslatedL10n.screenSetkaPlusVoucherRedeem)
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.compound(.secondary))
            .disabled(!isEnabled || isBusy || voucherCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            if let onBuyPromo {
                Button(action: onBuyPromo) {
                    Text(UntranslatedL10n.screenSetkaPlusVoucherBuy)
                        .font(.compound.bodySM)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.compound.textSecondary)
                .disabled(isBusy)
            }
        }
        .padding(.vertical, 4)
    }
}
