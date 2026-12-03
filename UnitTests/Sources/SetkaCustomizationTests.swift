//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import Foundation
import Testing

struct SetkaCustomizationTests {
    @Test
    func parseColorSupportsRRGGBB() {
        let color = SetkaCustomization.parseColor("#FF8040")
        #expect(color != nil)
    }

    @Test
    func parseColorSupportsAARRGGBB() {
        let color = SetkaCustomization.parseColor("#80FF8040")
        #expect(color != nil)
    }

    @Test
    func parseColorRejectsInvalidInput() {
        #expect(SetkaCustomization.parseColor("not-a-color") == nil)
        #expect(SetkaCustomization.parseColor("#GGGGGG") == nil)
    }

    @Test
    func themeFileUsesAndroidCompatibleKeys() throws {
        let json = """
        {
          "version": 6,
          "themeMode": "dark",
          "accentColorHex": "#336699",
          "uiScale": 1.1,
          "messageScale": 1.2,
          "bubbleRadiusDp": 16,
          "bubbleWidthPercent": 80,
          "timelineOverlayOpacityPercent": 30,
          "composerBackgroundOpacityPercent": 85,
          "wallpaperBlurDp": 4,
          "showEncryptionStatus": true,
          "incomingBubbleColorHex": "#112233",
          "outgoingBubbleColorHex": "#445566",
          "defaultRoomWallpaperStyle": "auto",
          "enableChatAnimations": false,
          "enableBlurEffects": true,
          "callAudioBackgroundStyle": "gradient",
          "callPreferEarpieceByDefault": true,
          "callProximitySensorEnabled": true,
          "initialTimelineItemCount": 20
        }
        """
        let data = try #require(json.data(using: .utf8))
        let themeFile = try JSONDecoder().decode(SetkaThemeFile.self, from: data)

        #expect(themeFile.version == 6)
        #expect(themeFile.themeMode == "dark")
        #expect(themeFile.accentColorHex == "#336699")
        #expect(themeFile.bubbleRadiusDp == 16)
        #expect(themeFile.timelineOverlayOpacityPercent == 30)
        #expect(themeFile.initialTimelineItemCount == 20)

        let customization = themeFile.applied(to: .default)
        #expect(customization.themeMode == "dark")
        #expect(customization.accentColorHex == "#336699")
        #expect(customization.bubbleRadius == 16)
        #expect(customization.timelineOverlayOpacity == 0.3)
        #expect(customization.initialTimelineItemCount == 20)
        #expect(customization.enableChatAnimations == false)
    }

    @Test
    func themeFileRoundTripPreservesValues() throws {
        var customization = SetkaCustomization.default
        customization.themeMode = "light"
        customization.accentColorHex = "#AABBCC"
        customization.incomingBubbleColorHex = "#111111"
        customization.outgoingBubbleGradientToColorHex = "#222222"
        customization.defaultRoomWallpaperStyle = SetkaRoomWallpaperStyles.dark
        customization.callAudioBackgroundStyle = SetkaCallAudioBackgroundStyles.wallpaper

        let encoded = try JSONEncoder().encode(SetkaThemeFile(customization: customization))
        let decoded = try JSONDecoder().decode(SetkaThemeFile.self, from: encoded)
        let restored = decoded.applied(to: .default)

        #expect(restored.themeMode == customization.themeMode)
        #expect(restored.accentColorHex == customization.accentColorHex)
        #expect(restored.incomingBubbleColorHex == customization.incomingBubbleColorHex)
        #expect(restored.outgoingBubbleGradientToColorHex == customization.outgoingBubbleGradientToColorHex)
        #expect(restored.defaultRoomWallpaperStyle == customization.defaultRoomWallpaperStyle)
        #expect(restored.callAudioBackgroundStyle == customization.callAudioBackgroundStyle)
    }

    @Test
    func roomWallpaperStyleHelpersMatchAndroid() {
        let customURI = "file:///tmp/wallpaper.png"
        let style = SetkaRoomWallpaperStyles.customStyle(uri: customURI)
        #expect(SetkaRoomWallpaperStyles.customURI(style) == customURI)

        let colorStyle = SetkaRoomWallpaperStyles.colorStyle(hex: "#AABBCC")
        #expect(SetkaRoomWallpaperStyles.customColor(colorStyle) == "#AABBCC")
    }

    @Test
    func customizationStorePersistsRoomWallpapers() throws {
        let defaults = try #require(UserDefaults(suiteName: "io.setka.tests.\(UUID().uuidString)"))
        let store = SetkaCustomizationStore(userDefaults: defaults)

        store.setWallpaperStyle(SetkaRoomWallpaperStyles.light, for: "!room:example.com")
        #expect(store.wallpaperStyle(for: "!room:example.com") == SetkaRoomWallpaperStyles.light)

        store.setWallpaperStyle(nil, for: "!room:example.com")
        #expect(store.roomWallpapers["!room:example.com"] == nil)
    }

    @Test
    func customEmojiTokenAndFormattingMatchAndroid() {
        let sticker = SetkaSticker(id: "1",
                                   name: "Cool Emoji",
                                   mxcUrl: "mxc://example.com/abc",
                                   mimeType: "image/png",
                                   width: 32,
                                   height: 32,
                                   size: 100)
        let pack = SetkaStickerPack(id: "pack", name: "Pack", kind: .emoji, stickers: [sticker], createdAt: nil, updatedAt: nil)
        let token = SetkaEmojiHelper.inlineEmojiToken(for: sticker)
        #expect(token == ":Cool_Emoji:")

        let formatted = SetkaEmojiHelper.applyCustomEmojiFormatting(body: "Hello \(token)!", htmlBody: nil, packs: [pack])
        #expect(formatted.htmlBody?.contains("data-mx-emoticon") == true)
        #expect(formatted.htmlBody?.contains("mxc://example.com/abc") == true)
        #expect(SetkaEmojiHelper.containsCustomEmoji(body: "Hi \(token)", packs: [pack]))
        #expect(SetkaEmojiHelper.messageMightContainCustomEmojiTokens(body: "Hello \(token)!"))
        #expect(!SetkaEmojiHelper.messageMightContainCustomEmojiTokens(body: "Hello world"))
    }

    @Test
    func timelineHelperDetectsCustomEmojiHtml() {
        let html = #"<img data-mx-emoticon src="mxc://example.com/x" alt=":test:" width="24" height="24" />"#
        #expect(SetkaTimelineHelper.hasCustomEmojiHtml(html))
        #expect(SetkaTimelineHelper.extractEmojiToken(from: html) == [":test:"])
    }

    @Test
    func contactHelperNormalizesRussianPhones() {
        #expect(SetkaContactHelper.normalizePhone("8 (999) 123-45-67") == "+79991234567")
        #expect(SetkaContactHelper.normalizePhone("+79991234567") == "+79991234567")
        #expect(SetkaContactHelper.isE164PhoneQuery("+79991234567"))
        #expect(SetkaContactHelper.isEmailQuery("user@example.com"))
        #expect(SetkaContactHelper.lookupMedium(for: "user@example.com") == "email")
        #expect(SetkaContactHelper.lookupMedium(for: "+79991234567") == "msisdn")
    }

    @Test
    func phonebookLookupAddressesRespectLimits() {
        let contacts = (0..<400).map { index in
            SetkaPhonebookContact(id: "\(index)", name: "Contact \(index)",
                                  addresses: ["+7900\(index)", "user\(index)@example.com"])
        }
        let addresses = SetkaPhonebookService.lookupAddresses(for: contacts)
        #expect(addresses.count == SetkaPhonebookService.maxLookups)
        #expect(addresses.allSatisfy { $0.hasPrefix("+") })
    }

    @Test
    func phonebookLookupAddressesCheckEveryContactFirst() {
        let contacts = [SetkaPhonebookContact(id: "a", name: "A", addresses: ["+71", "a@example.com"]),
                        SetkaPhonebookContact(id: "b", name: "B", addresses: ["+72", "+71"])]
        #expect(SetkaPhonebookService.lookupAddresses(for: contacts) == ["+71", "+72", "a@example.com"])
    }

    @Test
    func callWebCustomizerBuildsInjectionScript() {
        var customization = SetkaCustomization.default
        customization.accentColorHex = "#336699"
        customization.callAudioBackgroundStyle = SetkaCallAudioBackgroundStyles.wallpaper
        let script = SetkaCallWebCustomizer.injectionScript(customization: customization,
                                                            wallpaperStyle: SetkaRoomWallpaperStyles.light,
                                                            colorScheme: .light)
        #expect(script.contains("--setka-call-accent"))
        #expect(script.contains("lobby_joinCall"))
        #expect(SetkaCallWebCustomizer.liveKitConfigScript.contains(SetkaServer.liveKitJWTServiceURL.absoluteString))
        #expect(SetkaCallWebCustomizer.liveKitConfigScript.contains("config.json"))
    }

    @Test
    func updateManifestPrefersRemoteVersionName() {
        let manifest = SetkaUpdateManifest(versionCode: 10,
                                           versionName: "2.0.0",
                                           apk: nil,
                                           apkUrl: nil,
                                           appStoreUrl: nil,
                                           title: nil,
                                           message: nil,
                                           changelog: nil,
                                           mandatory: nil,
                                           important: nil,
                                           sha256: nil)
        #expect(manifest.shouldOfferUpdate(installedVersionCode: 999, installedVersionName: "1.9.9"))
        #expect(!manifest.shouldOfferUpdate(installedVersionCode: 1, installedVersionName: "2.0.0"))
    }

    @Test
    func updateManifestFallsBackToVersionCode() {
        let manifest = SetkaUpdateManifest(versionCode: 42,
                                           versionName: "1.0.0",
                                           apk: nil,
                                           apkUrl: nil,
                                           appStoreUrl: nil,
                                           title: nil,
                                           message: nil,
                                           changelog: nil,
                                           mandatory: nil,
                                           important: nil,
                                           sha256: nil)
        #expect(manifest.shouldOfferUpdate(installedVersionCode: 41, installedVersionName: "1.0.0"))
        #expect(!manifest.shouldOfferUpdate(installedVersionCode: 42, installedVersionName: "1.0.0"))
    }

    @Test
    func isVideoNoteDetectsFilenamePrefix() {
        #expect(SetkaTimelineHelper.isVideoNote(filename: "video-note-123.mp4"))
        #expect(!SetkaTimelineHelper.isVideoNote(filename: "regular-video.mp4"))
    }

    @Test
    func sharedPackLinkParserRequiresPrefix() {
        #expect(SetkaSharedPackLinkParser.parse(text: "hello") == nil)
    }

    @Test
    func sharedPackDeepLinkParsesFragment() throws {
        let url = try #require(URL(string: "https://web.setka-matrix.ru/#/setka-pack/v1.abc.def"))
        #expect(SetkaSharedPackLinkParser.parseToken(from: url) == nil) // invalid payload
    }

    @Test @MainActor
    func findInstalledSharedPackMatchesByMxcSet() {
        let sticker = SetkaSticker(id: "1", name: "s", mxcUrl: "mxc://a/1", mimeType: nil, width: nil, height: nil, size: nil)
        let remote = SetkaStickerPack(id: "remote", name: "Pack", kind: .sticker, stickers: [sticker], createdAt: nil, updatedAt: nil)
        let local = SetkaStickerPack(id: "local", name: "Pack", kind: .sticker, stickers: [sticker], createdAt: nil, updatedAt: nil)
        let match = SetkaSharedPackPreviewModel.findInstalledSharedPackID(pack: remote, in: [local])
        #expect(match == "local")
    }

    @Test
    func matrixPathSegmentUsesUnencodedMatrixIDs() {
        let segment = SetkaContactHelper.matrixPathSegment("@evxrst:matrix.setka-matrix.ru")
        #expect(segment == "@evxrst:matrix.setka-matrix.ru")
    }

    @Test
    func encodeMatrixPathSegmentMatchesAndroidStyle() {
        let encoded = SetkaContactHelper.encodeMatrixPathSegment("@evxrst:matrix.setka-matrix.ru")
        #expect(encoded == "%40evxrst%3Amatrix.setka-matrix.ru")
    }

    @Test
    func setkaPlusSubscriptionDecodesPartialPayload() throws {
        let json = """
        {"tier":"setka_plus","status":"inactive","is_active":false}
        """
        let subscription = try #require(SetkaPlusSubscription.decode(from: Data(json.utf8)))
        #expect(subscription.tier == "setka_plus")
        #expect(subscription.status == "inactive")
        #expect(subscription.isActive == false)
    }

    @Test
    func setkaPlusSubscriptionDecodesWrappedPayload() throws {
        let json = """
        {"subscription":{"tier":"setka_plus","status":"active","is_active":true}}
        """
        let subscription = try #require(SetkaPlusSubscription.decode(from: Data(json.utf8)))
        #expect(subscription.isActive == true)
        #expect(subscription.status == "active")
    }

    @Test
    func apiBaseURLPrefersUserIDServerName() {
        let base = SetkaServer.apiBaseURL(userIDServerName: "matrix.setka-matrix.ru",
                                          sessionHomeserver: "https://setka-matrix.ru")
        #expect(base == "https://matrix.setka-matrix.ru")
    }

    @Test
    func apiBaseURLRewritesLegacyLoginHost() {
        let base = SetkaServer.apiBaseURL(userIDServerName: nil,
                                          sessionHomeserver: "https://setka-matrix.ru")
        #expect(base == "https://matrix.setka-matrix.ru")
    }

    @Test
    func apiBaseURLKeepsMatrixSessionHost() {
        let base = SetkaServer.apiBaseURL(userIDServerName: nil,
                                          sessionHomeserver: "https://matrix.setka-matrix.ru/")
        #expect(base == "https://matrix.setka-matrix.ru")
    }

    @Test
    func pushGatewayUsesMatrixHostWhereSygnalListens() {
        #expect(SetkaServer.pushGatewayURL.absoluteString == "https://matrix.setka-matrix.ru")
        #expect(SetkaServer.pushGatewayURL == SetkaServer.homeserverURL)
    }

    @Test
    func matrixPathSegmentPrefersUnencodedMatrixIDs() {
        let segment = SetkaContactHelper.matrixPathSegment("@evxrst:matrix.setka-matrix.ru")
        #expect(segment == "@evxrst:matrix.setka-matrix.ru")
    }

    @Test
    func encodeMatrixPathSegmentMatchesAndroid() {
        let encoded = SetkaContactHelper.encodeMatrixPathSegment("@evxrst:matrix.setka-matrix.ru")
        #expect(encoded == "%40evxrst%3Amatrix.setka-matrix.ru")
    }

    @Test
    func wallpaperDefaultsMatchAndroidPaths() {
        #expect(SetkaWallpaperDefaults.lightWallpaperURL?.absoluteString
            == "https://web.setka-matrix.ru/themes/element/img/backgrounds/light_bg.png")
        #expect(SetkaWallpaperDefaults.darkWallpaperURL?.absoluteString
            == "https://web.setka-matrix.ru/themes/element/img/backgrounds/dark_bg.png")
    }
}
