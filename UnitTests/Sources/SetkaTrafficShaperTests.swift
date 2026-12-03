//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import Testing

struct SetkaTrafficShaperTests {
    @Test
    func firstBucketFitsWithinRateLimit() async {
        let shaper = SetkaTrafficShaper(rateBytesPerSecond: SetkaTrafficPolicy.rateBytesPerSecond,
                                        chunkSize: SetkaTrafficPolicy.chunkSize)
        let start = ContinuousClock.now
        await shaper.consume(SetkaTrafficPolicy.rateBytesPerSecond)
        let elapsed = start.duration(to: .now)
        #expect(elapsed < .seconds(1))
    }

    @Test
    func secondBucketIsRateLimited() async {
        let shaper = SetkaTrafficShaper(rateBytesPerSecond: SetkaTrafficPolicy.rateBytesPerSecond,
                                        chunkSize: SetkaTrafficPolicy.chunkSize)
        await shaper.consume(SetkaTrafficPolicy.rateBytesPerSecond)

        let start = ContinuousClock.now
        await shaper.consume(SetkaTrafficPolicy.rateBytesPerSecond)
        let elapsed = start.duration(to: .now)

        #expect(elapsed >= .milliseconds(800))
        #expect(elapsed <= .seconds(2))
    }

    @Test
    func chunkSizeMatchesPolicy() async {
        let shaper = SetkaTrafficShaper()
        #expect(await shaper.preferredChunkSize == SetkaTrafficPolicy.chunkSize)
    }
}
