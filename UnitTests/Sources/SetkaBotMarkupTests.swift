//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import Foundation
import Testing

struct SetkaBotMarkupTests {
    @Test
    func parsesInlineKeyboardFromEventJSON() {
        let json = """
        {
          "content": {
            "body": "Привет",
            "msgtype": "m.text",
            "reply_markup": {
              "inline_keyboard": [
                [{"text": "Пинг", "callback_data": "/ping"}],
                [{"text": "Сайт", "url": "https://setka-matrix.ru"}]
              ]
            }
          }
        }
        """
        let debugInfo = TimelineItemDebugInfo(model: "text", originalJSON: json, latestEditJSON: nil)
        let keyboard = SetkaBotMarkup.parseInlineKeyboard(debugInfo: debugInfo)

        #expect(keyboard?.rows.count == 2)
        #expect(keyboard?.rows.first?.first?.callbackData == "/ping")
        #expect(keyboard?.rows.last?.first?.url?.absoluteString == "https://setka-matrix.ru")
    }

    @Test
    func decodesBotCommandsFromWrappedResult() throws {
        let json = try #require("""
        {
          "ok": true,
          "result": [
            {"command": "help", "description": "Справка"},
            {"command": "/ping", "description": "Пинг"}
          ]
        }
        """.data(using: .utf8))

        let response = try JSONDecoder().decode(SetkaBotCommandsResponse.self, from: json)
        let commands = response.domainCommands(botUserID: "@fenik_bot:matrix.org", botDisplayName: "Fenik")

        #expect(commands.map(\.command) == ["help", "ping"])
        #expect(commands.first?.slashCommand == "/help")
    }

    @Test
    func detectsBotUserIDs() {
        #expect(SetkaBotIdentity.isBotUserID("@fenik_bot:matrix.setka-matrix.ru"))
        #expect(SetkaBotIdentity.isBotUserID("@helperbot:matrix.setka-matrix.ru"))
        #expect(!SetkaBotIdentity.isBotUserID("@alice:matrix.setka-matrix.ru"))
        #expect(!SetkaBotIdentity.isBotUserID("@server:matrix.setka-matrix.ru"))
        #expect(SetkaBotIdentity.isServiceNotifications("@server:matrix.setka-matrix.ru"))
        #expect(SetkaBotIdentity.directoryLabel(for: "@server:matrix.setka-matrix.ru") == UntranslatedL10n.screenRoomDmServiceNotifications)
        #expect(SetkaBotIdentity.directoryLabel(for: "@fenik_bot:matrix.org") == UntranslatedL10n.screenRoomDmBotStatus)
        #expect(SetkaBotIdentity.isBotOrServiceUserID("@server:matrix.setka-matrix.ru"))
    }

    @Test
    func parsesSlashTokensAndCommandLinks() throws {
        let text = "Развлечения: /ship /pisyun /8ball"
        #expect(SetkaBotCommandLink.slashTokens(in: text) == ["ship", "pisyun", "8ball"])
        let url = SetkaBotCommandLink.url(for: "help")
        #expect(url?.scheme == "setkabot")
        #expect(try SetkaBotCommandLink.slashCommand(from: #require(url)) == "/help")
    }
}

struct SetkaFeedPostWireTests {
    @Test
    func decodesCommentCountFromAlternateKeys() throws {
        let json = try #require("""
        {
          "event_id": "$1",
          "room_id": "!room:example.com",
          "comments_count": "12",
          "body": "hello",
          "msgtype": "m.text"
        }
        """.data(using: .utf8))

        let post = try JSONDecoder().decode(SetkaFeedPostWire.self, from: json).toDomain()
        #expect(post?.commentCount == 12)
        #expect(post?.commentsButtonLabel == "12")
    }

    @Test
    func decodesCommentCountFromThreadUnsigned() throws {
        let json = try #require("""
        {
          "event_id": "$1",
          "room_id": "!room:example.com",
          "body": "hello",
          "msgtype": "m.text",
          "unsigned": {
            "m.relations": {
              "m.thread": { "count": 1 }
            }
          }
        }
        """.data(using: .utf8))

        let post = try JSONDecoder().decode(SetkaFeedPostWire.self, from: json).toDomain()
        #expect(post?.commentCount == 1)
        #expect(post?.commentsButtonLabel == "1")
    }

    @Test
    func commentsButtonLabelIsAlwaysACount() throws {
        let json = try #require("""
        {
          "event_id": "$1",
          "room_id": "!room:example.com",
          "body": "hello",
          "msgtype": "m.text"
        }
        """.data(using: .utf8))

        let post = try JSONDecoder().decode(SetkaFeedPostWire.self, from: json).toDomain()
        #expect(post?.commentsButtonLabel == "0")
    }
}
