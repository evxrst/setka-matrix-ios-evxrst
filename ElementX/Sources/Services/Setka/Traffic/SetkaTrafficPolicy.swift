//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum SetkaTrafficPolicy {
    /// 128 kbit/s expressed as bytes per second.
    static let rateBytesPerSecond = 16000
    static let chunkSize = 4096
    static let requestTimeoutMilliseconds: UInt64 = 60000
    static let maxConcurrentSDKRequests: UInt64 = 1
}

struct SetkaTrafficMetrics {
    var bytesRelayed: UInt64 = 0
    var connectCount: UInt64 = 0
}
