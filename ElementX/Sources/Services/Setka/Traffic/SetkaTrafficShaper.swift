//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

/// Token-bucket traffic shaper that paces outbound relayed bytes in small chunks.
actor SetkaTrafficShaper {
    private let rateBytesPerSecond: Double
    private let chunkSize: Int
    private var availableTokens: Double
    private var lastRefill: ContinuousClock.Instant

    init(rateBytesPerSecond: Int = SetkaTrafficPolicy.rateBytesPerSecond,
         chunkSize: Int = SetkaTrafficPolicy.chunkSize) {
        self.rateBytesPerSecond = Double(rateBytesPerSecond)
        self.chunkSize = chunkSize
        availableTokens = Double(rateBytesPerSecond)
        lastRefill = .now
    }

    var preferredChunkSize: Int {
        chunkSize
    }

    func consume(_ byteCount: Int) async {
        guard byteCount > 0 else { return }

        var remaining = byteCount
        while remaining > 0 {
            refillTokens()

            if availableTokens >= 1 {
                let granted = min(remaining, Int(availableTokens))
                availableTokens -= Double(granted)
                remaining -= granted
            } else {
                let bytesUntilToken = max(1.0, 1.0 - availableTokens)
                let waitSeconds = bytesUntilToken / rateBytesPerSecond
                let waitNanoseconds = UInt64(waitSeconds * 1_000_000_000)
                try? await Task.sleep(nanoseconds: max(waitNanoseconds, 1_000_000))
            }
        }
    }

    private func refillTokens() {
        let now = ContinuousClock.now
        let elapsed = lastRefill.duration(to: now)
        let seconds = Double(elapsed.components.seconds) +
            Double(elapsed.components.attoseconds) / 1_000_000_000_000_000_000
        guard seconds > 0 else { return }

        availableTokens = min(rateBytesPerSecond, availableTokens + seconds * rateBytesPerSecond)
        lastRefill = now
    }
}
