//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

struct SetkaPlusCheckoutConfig: Equatable {
    let paymentMode: String
    let checkoutEnabled: Bool
    let vouchersEnabled: Bool
    let voucherFooterText: String

    init(paymentMode: String = "acquiring_and_vouchers",
         checkoutEnabled: Bool = true,
         vouchersEnabled: Bool = true,
         voucherFooterText: String = "") {
        self.paymentMode = paymentMode
        self.checkoutEnabled = checkoutEnabled
        self.vouchersEnabled = vouchersEnabled
        self.voucherFooterText = voucherFooterText
    }
}

struct SetkaPlusCatalog: Equatable {
    let plans: [SetkaPlusPlan]
    let checkoutConfig: SetkaPlusCheckoutConfig
}

struct SetkaPlusVoucherRedemption: Equatable {
    let voucherCode: String
    let subscription: SetkaPlusSubscription
}

enum SetkaPlusPaymentStatus: String, Equatable {
    case pending
    case paid
    case failed
    case canceled

    static func fromRaw(_ value: String?) -> SetkaPlusPaymentStatus? {
        switch value?.lowercased() {
        case "pending", "created", "waiting":
            return .pending
        case "paid", "success", "completed":
            return .paid
        case "failed", "error":
            return .failed
        case "canceled", "cancelled":
            return .canceled
        default:
            return nil
        }
    }
}

struct SetkaPlusPayment: Equatable {
    let paymentId: String
    let status: SetkaPlusPaymentStatus
    let planId: String?
    let subscriptionActive: Bool
    let message: String?
}

enum SetkaPlusPaymentFlowState: Equatable {
    case idle
    case confirming(paymentID: String)
    case confirmed(paymentID: String)
    case failed(paymentID: String, message: String?)
}

enum SetkaPlusPaymentReturnOutcome: Equatable, Hashable {
    case success
    case fail
    case unknown
}

struct SetkaPlusPaymentReturn: Equatable, Hashable {
    let userID: String
    let paymentID: String
    let outcome: SetkaPlusPaymentReturnOutcome
}

enum SetkaPlusPaymentFlowMessage {
    static func message(for state: SetkaPlusPaymentFlowState) -> String? {
        switch state {
        case .idle:
            return nil
        case .confirming:
            return UntranslatedL10n.screenSetkaPlusPaymentConfirming
        case .confirmed:
            return UntranslatedL10n.screenSetkaPlusPaymentConfirmed
        case .failed(_, let message):
            return message ?? UntranslatedL10n.screenSetkaPlusPaymentFailed
        }
    }

    static func isSuccess(_ state: SetkaPlusPaymentFlowState) -> Bool {
        if case .confirmed = state { return true }
        return false
    }

    static func isError(_ state: SetkaPlusPaymentFlowState) -> Bool {
        if case .failed = state { return true }
        return false
    }
}

struct SetkaPlansCatalogResponse: Decodable {
    let plans: [SetkaPlusPlan]
    let paymentMode: String?
    let checkoutEnabled: Bool?
    let vouchersEnabled: Bool?
    let voucherFooterText: String?

    enum CodingKeys: String, CodingKey {
        case plans
        case paymentMode = "payment_mode"
        case checkoutEnabled = "checkout_enabled"
        case vouchersEnabled = "vouchers_enabled"
        case voucherFooterText = "voucher_footer_text"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        plans = try container.decodeIfPresent([SetkaPlusPlan].self, forKey: .plans) ?? []
        paymentMode = try container.decodeIfPresent(String.self, forKey: .paymentMode)
        checkoutEnabled = try container.decodeIfPresent(Bool.self, forKey: .checkoutEnabled)
        vouchersEnabled = try container.decodeIfPresent(Bool.self, forKey: .vouchersEnabled)
        voucherFooterText = try container.decodeIfPresent(String.self, forKey: .voucherFooterText)
    }

    func toCatalog() -> SetkaPlusCatalog {
        let paymentModeValue = paymentMode ?? "acquiring_and_vouchers"
        return SetkaPlusCatalog(plans: plans
            .filter { !$0.id.isEmpty && !$0.name.isEmpty && $0.priceRub > 0 && $0.durationDays > 0 }
            .sorted { ($0.sortOrder, $0.priceRub) < ($1.sortOrder, $1.priceRub) },
            checkoutConfig: SetkaPlusCheckoutConfig(paymentMode: paymentModeValue,
                                                    checkoutEnabled: checkoutEnabled ?? (paymentModeValue != "vouchers_only"),
                                                    vouchersEnabled: vouchersEnabled ?? true,
                                                    voucherFooterText: voucherFooterText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""))
    }
}

struct SetkaPlusCheckoutConfigResponse: Decodable {
    let paymentMode: String
    let checkoutEnabled: Bool
    let vouchersEnabled: Bool
    let voucherFooterText: String

    enum CodingKeys: String, CodingKey {
        case paymentMode = "payment_mode"
        case checkoutEnabled = "checkout_enabled"
        case vouchersEnabled = "vouchers_enabled"
        case voucherFooterText = "voucher_footer_text"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        paymentMode = try container.decodeIfPresent(String.self, forKey: .paymentMode) ?? "acquiring_and_vouchers"
        checkoutEnabled = try container.decodeIfPresent(Bool.self, forKey: .checkoutEnabled) ?? true
        vouchersEnabled = try container.decodeIfPresent(Bool.self, forKey: .vouchersEnabled) ?? true
        voucherFooterText = try container.decodeIfPresent(String.self, forKey: .voucherFooterText) ?? ""
    }

    func toDomain() -> SetkaPlusCheckoutConfig {
        SetkaPlusCheckoutConfig(paymentMode: paymentMode,
                                checkoutEnabled: checkoutEnabled,
                                vouchersEnabled: vouchersEnabled,
                                voucherFooterText: voucherFooterText.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

struct SetkaPlusVoucherRedeemResponse: Decodable {
    let voucherCode: String
    let subscription: SetkaPlusSubscription

    enum CodingKeys: String, CodingKey {
        case voucherCode = "voucher_code"
        case subscription
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        voucherCode = try container.decodeIfPresent(String.self, forKey: .voucherCode) ?? ""
        subscription = try container.decode(SetkaPlusSubscription.self, forKey: .subscription)
    }

    func toDomain() -> SetkaPlusVoucherRedemption {
        SetkaPlusVoucherRedemption(voucherCode: voucherCode, subscription: subscription)
    }
}

struct SetkaPlusPaymentStatusResponse: Decodable {
    let paymentId: String
    let status: String
    let planId: String?
    let subscriptionActive: Bool
    let message: String?

    enum CodingKeys: String, CodingKey {
        case paymentId = "payment_id"
        case status
        case planId = "plan_id"
        case subscriptionActive = "subscription_active"
        case message
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        paymentId = try container.decodeIfPresent(String.self, forKey: .paymentId) ?? ""
        status = try container.decodeIfPresent(String.self, forKey: .status) ?? "pending"
        planId = try container.decodeIfPresent(String.self, forKey: .planId)
        subscriptionActive = try container.decodeIfPresent(Bool.self, forKey: .subscriptionActive) ?? false
        message = try container.decodeIfPresent(String.self, forKey: .message)
    }

    func toDomain(fallbackPaymentID: String) -> SetkaPlusPayment {
        let resolvedID = paymentId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? fallbackPaymentID : paymentId
        let resolvedStatus = SetkaPlusPaymentStatus.fromRaw(status) ?? .pending
        return SetkaPlusPayment(paymentId: resolvedID,
                                status: resolvedStatus,
                                planId: planId?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
                                subscriptionActive: subscriptionActive,
                                message: message?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty)
    }
}

enum SetkaPlusErrorFormatting {
    static func isCheckoutDisabled(_ error: SetkaAPIError) -> Bool {
        guard case .httpError(let code, let details) = error, code == 403 else { return false }
        let combined = details.lowercased()
        return combined.contains("voucher") ||
            combined.contains("checkout") ||
            combined.contains("промокод") ||
            (combined.contains("оплат") && combined.contains("недоступ"))
    }

    static func voucherRedeemMessage(for error: SetkaAPIError) -> String {
        let raw = error.localizedDescription.lowercased()
        if raw.contains("not found") || raw.contains("не найден") {
            return UntranslatedL10n.screenSetkaPlusVoucherNotFound
        }
        if raw.contains("expired") || raw.contains("истёк") || raw.contains("истек") {
            return UntranslatedL10n.screenSetkaPlusVoucherExpired
        }
        if raw.contains("limit reached") || raw.contains("максимальное число") {
            return UntranslatedL10n.screenSetkaPlusVoucherLimitReached
        }
        if raw.contains("already redeemed") || raw.contains("уже активировали") {
            return UntranslatedL10n.screenSetkaPlusVoucherAlreadyRedeemed
        }
        if raw.contains("inactive") || raw.contains("недействител") || raw.contains("invalid voucher") {
            return UntranslatedL10n.screenSetkaPlusVoucherInvalid
        }
        return error.localizedDescription
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
