//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import MatrixRustSDK

struct SetkaClientBuilderHook: ClientBuilderHookProtocol {
    func configure(_ builder: ClientBuilder) -> ClientBuilder {
        guard SetkaTrafficProxyService.isActive else { return builder }

        var configured = builder
            .requestConfig(config: .init(retryLimit: 3,
                                         timeout: SetkaTrafficPolicy.requestTimeoutMilliseconds,
                                         maxConcurrentRequests: SetkaTrafficPolicy.maxConcurrentSDKRequests,
                                         maxRetryTime: nil))

        if let proxyURL = SetkaTrafficProxyService.proxyURLString {
            configured = configured.proxy(url: proxyURL)
        }

        return configured
    }
}
