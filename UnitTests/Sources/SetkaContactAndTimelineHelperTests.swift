//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import Foundation
import Testing

struct SetkaTimelineHelperTests {
    @Test
    func videoFileDetection() {
        #expect(SetkaTimelineHelper.isVideoFile(filename: "clip.mp4", mimeType: nil))
        #expect(SetkaTimelineHelper.isVideoFile(filename: "clip.MOV", mimeType: nil))
        #expect(SetkaTimelineHelper.isVideoFile(filename: "video-note-123.mp4", mimeType: nil))
        #expect(SetkaTimelineHelper.isVideoFile(filename: "doc.pdf", mimeType: "video/mp4"))
        #expect(SetkaTimelineHelper.isVideoFile(filename: "doc.pdf", mimeType: nil) == false)
        #expect(SetkaTimelineHelper.isVideoFile(filename: nil, mimeType: "application/pdf") == false)
    }
}

struct SetkaContactDecodingTests {
    @Test
    func decodesSavedDisplayNameFromSnakeAndCamelCase() throws {
        let snake = """
        {"rooms":{"!abc:example.com":{"display_name":"Мама","email":"a@b.c"}}}
        """.data(using: .utf8)!
        let camel = """
        {"rooms":{"!abc:example.com":{"displayName":"Папа"}}}
        """.data(using: .utf8)!

        let snakeContacts = try JSONDecoder().decode(SetkaContactListResponse.self, from: snake)
        let camelContacts = try JSONDecoder().decode(SetkaContactListResponse.self, from: camel)

        #expect(snakeContacts.rooms["!abc:example.com"]?.displayName == "Мама")
        #expect(camelContacts.rooms["!abc:example.com"]?.displayName == "Папа")
    }

    @Test
    func percentDecodesRoomIDs() throws {
        let data = """
        {"rooms":{"!abc%3Aexample.com":{"display_name":"Саша"}}}
        """.data(using: .utf8)!
        let contacts = try JSONDecoder().decode(SetkaContactListResponse.self, from: data)
        #expect(contacts.rooms["!abc:example.com"]?.displayName == "Саша")
    }

    @Test
    func looksUpSavedNameAcrossEncodedRoomIDs() {
        let map = ["!abc:example.com": "Мама"]
        #expect(SetkaContactHelper.contactDisplayName(from: map, roomID: "!abc:example.com") == "Мама")
        #expect(SetkaContactHelper.contactDisplayName(from: map, roomID: "!abc%3Aexample.com") == "Мама")
    }
}

struct SetkaProfileAndMediaTests {
    @Test
    func decodesAnimatedBannerKeys() throws {
        let data = """
        {"animated_background_mxc":"mxc://setka/banner","bio":"Я тут админ"}
        """.data(using: .utf8)!
        let profile = try JSONDecoder().decode(SetkaProfile.self, from: data)
        #expect(profile.backgroundMxc == "mxc://setka/banner")
        #expect(profile.bio == "Я тут админ")
    }

    @Test
    func detectsAnimatedImageBytes() {
        let gif89 = Data([0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x00])
        #expect(gif89.isGIF)
        #expect(gif89.isAnimatedImage)
        #expect(Data([0x00, 0x01, 0x02]).isAnimatedImage == false)
    }
}
