//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import UIKit

@MainActor
final class SetkaPlusPaymentCoordinator: ObservableObject {
    @Published private(set) var flowState: SetkaPlusPaymentFlowState = .idle

    private let setkaAPIService: SetkaAPIServiceProtocol
    private let userID: String
    private var pollTask: Task<Void, Never>?
    private var activePaymentID: String?

    private static let pollIntervalNanoseconds: UInt64 = 3_000_000_000
    private static let pollTimeoutNanoseconds: UInt64 = 600_000_000_000

    init(setkaAPIService: SetkaAPIServiceProtocol, userID: String) {
        self.setkaAPIService = setkaAPIService
        self.userID = userID
    }

    func openCheckout(paymentID: String, checkoutURL: String?) {
        let trimmedID = paymentID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty else { return }

        guard let url = normalizedCheckoutURL(checkoutURL) else {
            flowState = .failed(paymentID: trimmedID, message: UntranslatedL10n.screenSetkaPlusPaymentInvalidUrl)
            MXLog.error("Setka Plus openCheckout rejected paymentId=\(trimmedID) rawUrl=\(checkoutURL ?? "nil")")
            return
        }

        MXLog.info("Setka Plus openCheckout paymentId=\(trimmedID)")
        UIApplication.shared.open(url)
        beginPayment(trimmedID)
    }

    func beginPayment(_ paymentID: String) {
        let trimmedID = paymentID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty else { return }
        activePaymentID = trimmedID
        flowState = .confirming(paymentID: trimmedID)
        startPolling(paymentID: trimmedID, accelerated: false)
    }

    func onBrowserReturn(paymentID: String, outcome: SetkaPlusPaymentReturnOutcome) {
        let trimmedID = paymentID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty else { return }
        activePaymentID = trimmedID

        switch outcome {
        case .success:
            if !SetkaPlusPaymentFlowMessage.isSuccess(flowState) {
                flowState = .confirming(paymentID: trimmedID)
            }
        case .fail:
            if case .confirming = flowState {
                flowState = .failed(paymentID: trimmedID, message: UntranslatedL10n.screenSetkaPlusPaymentCancelled)
                stopPolling()
            }
        case .unknown:
            break
        }

        startPolling(paymentID: trimmedID, accelerated: true)
    }

    func dismissResult() {
        stopPolling()
        activePaymentID = nil
        flowState = .idle
    }

    private func startPolling(paymentID: String, accelerated: Bool) {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            guard let self else { return }
            if accelerated {
                if await checkPaymentStatus(paymentID: paymentID) { return }
            }

            let deadline = DispatchTime.now().uptimeNanoseconds + Self.pollTimeoutNanoseconds
            while !Task.isCancelled, DispatchTime.now().uptimeNanoseconds < deadline {
                if await checkPaymentStatus(paymentID: paymentID) { return }
                try? await Task.sleep(nanoseconds: Self.pollIntervalNanoseconds)
            }

            if case .confirming = flowState, activePaymentID == paymentID {
                flowState = .failed(paymentID: paymentID, message: UntranslatedL10n.screenSetkaPlusPaymentTimeout)
            }
        }
    }

    @discardableResult
    private func checkPaymentStatus(paymentID: String) async -> Bool {
        switch await setkaAPIService.getPaymentStatus(paymentID: paymentID) {
        case .success(let payment):
            switch payment.status {
            case .paid:
                if payment.subscriptionActive {
                    flowState = .confirmed(paymentID: paymentID)
                    SetkaAppServices.shared.analyticsService?.trackEvent(SetkaAnalyticsEvents.plusSubscriptionActivated,
                                                                         properties: ["payment_id": paymentID])
                    await SetkaAppServices.shared.refreshPlusSubscription()
                    SetkaAppServices.shared.celebratePlusActivation()
                    stopPolling()
                    return true
                }
                return false
            case .failed, .canceled:
                flowState = .failed(paymentID: paymentID, message: payment.message ?? UntranslatedL10n.screenSetkaPlusPaymentFailed)
                stopPolling()
                return true
            case .pending:
                return false
            }
        case .failure(let error):
            MXLog.error("Setka Plus payment status check failed: \(error)")
            return false
        }
    }

    private func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    private func normalizedCheckoutURL(_ raw: String?) -> URL? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed) else { return nil }
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        return url
    }
}
