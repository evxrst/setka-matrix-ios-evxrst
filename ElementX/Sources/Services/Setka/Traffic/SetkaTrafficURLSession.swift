//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum SetkaTrafficURLSession {
    static func makeConfiguration(_ base: URLSessionConfiguration = .default) -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.default
        configuration.waitsForConnectivity = base.waitsForConnectivity
        configuration.timeoutIntervalForRequest = base.timeoutIntervalForRequest
        configuration.timeoutIntervalForResource = base.timeoutIntervalForResource
        configuration.httpMaximumConnectionsPerHost = base.httpMaximumConnectionsPerHost
        configuration.requestCachePolicy = base.requestCachePolicy

        if let proxyDictionary = SetkaTrafficProxyService.connectionProxyDictionary {
            configuration.connectionProxyDictionary = proxyDictionary
        }

        return configuration
    }

    static func makeSession(configuration: URLSessionConfiguration? = nil) -> URLSession {
        if let configuration {
            return URLSession(configuration: makeConfiguration(configuration))
        }
        return URLSession(configuration: makeConfiguration())
    }
}
