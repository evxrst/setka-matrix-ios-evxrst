//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum SetkaPlusPaymentReturnParser {
    static func parse(from url: URL) -> SetkaPlusPaymentReturn? {
        if let httpsReturn = parseHTTPSReturn(url) {
            return httpsReturn
        }
        return parseCustomSchemeReturn(url)
    }

    private static func parseHTTPSReturn(_ url: URL) -> SetkaPlusPaymentReturn? {
        guard url.scheme?.lowercased() == "https" else { return nil }
        guard SetkaServer.isSetkaPaymentReturnHost(url.host ?? "") else { return nil }

        let segments = url.path.split(separator: "/").map(String.init)
        guard segments.count >= 4 else { return nil }
        guard segments[0] == "setka", segments[2] == "return" else { return nil }
        guard segments[1] == "payanyway" || segments[1] == "robokassa" else { return nil }

        let outcome = outcome(from: segments[3])
        guard let paymentID = queryValue(named: "payment_id", in: url)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !paymentID.isEmpty else { return nil }
        guard let userID = queryValue(named: "user_id", in: url)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !userID.isEmpty else { return nil }

        return SetkaPlusPaymentReturn(userID: userID, paymentID: paymentID, outcome: outcome)
    }

    private static func parseCustomSchemeReturn(_ url: URL) -> SetkaPlusPaymentReturn? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let pathSegments = url.path.split(separator: "/").map(String.init)
        guard pathSegments.count >= 3 else { return nil }
        guard pathSegments[1] == "setka-plus", pathSegments[2] == "payment" else { return nil }

        let userID = pathSegments[0].removingPercentEncoding ?? pathSegments[0]
        guard !userID.isEmpty else { return nil }

        let outcome = outcome(from: pathSegments.element(at: 3) ?? "")
        guard let paymentID = queryValue(named: "payment_id", in: url)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !paymentID.isEmpty else { return nil }

        _ = components
        return SetkaPlusPaymentReturn(userID: userID, paymentID: paymentID, outcome: outcome)
    }

    private static func outcome(from raw: String) -> SetkaPlusPaymentReturnOutcome {
        switch raw.lowercased() {
        case "success":
            return .success
        case "fail", "failed":
            return .fail
        default:
            return .unknown
        }
    }

    private static func queryValue(named name: String, in url: URL) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?
            .first(where: { $0.name == name })?
            .value
    }
}

private extension Array {
    func element(at index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
