//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import UIKit

enum SetkaBotIdentity {
    static let serviceNotificationsUserID = "@server:matrix.setka-matrix.ru"

    static func isBot(_ member: RoomMemberProxyProtocol) -> Bool {
        member.membership == .join && (member.isServiceMember || isBotUserID(member.userID))
    }

    static func isBotUserID(_ userID: String) -> Bool {
        guard !isServiceNotifications(userID),
              userID.hasPrefix("@"),
              let colon = userID.firstIndex(of: ":") else {
            return false
        }
        let localpart = userID[userID.index(after: userID.startIndex)..<colon].lowercased()
        return localpart.hasSuffix("_bot") || localpart.hasSuffix("bot") || localpart == "bot"
    }

    static func isServiceNotifications(_ userID: String) -> Bool {
        let lowercased = userID.lowercased()
        if lowercased == serviceNotificationsUserID.lowercased() {
            return true
        }
        guard lowercased.hasPrefix("@"), let colon = lowercased.firstIndex(of: ":") else {
            return false
        }
        let localpart = lowercased[lowercased.index(after: lowercased.startIndex)..<colon]
        return localpart == "server"
    }

    static func isBotOrServiceUserID(_ userID: String) -> Bool {
        isServiceNotifications(userID) || isBotUserID(userID)
    }

    static func directoryLabel(for userID: String) -> String? {
        if isServiceNotifications(userID) {
            return UntranslatedL10n.screenRoomDmServiceNotifications
        }
        if isBotUserID(userID) {
            return UntranslatedL10n.screenRoomDmBotStatus
        }
        return nil
    }

    static func serviceNotificationsUserID<S: Sequence>(among userIDs: S) -> String? where S.Element == String {
        userIDs.first { isServiceNotifications($0) }
    }
}

enum SetkaBotCommandLink {
    static let scheme = "setkabot"

    static func url(for command: String) -> URL? {
        let token = command.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !token.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = scheme
        components.host = "command"
        components.path = "/\(token)"
        return components.url
    }

    static func slashCommand(from url: URL) -> String? {
        guard url.scheme == scheme else { return nil }
        let token = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !token.isEmpty else { return nil }
        return "/\(token)"
    }

    static func linkify(_ attributedString: AttributedString, slugs: Set<String>) -> AttributedString {
        guard !slugs.isEmpty else { return attributedString }
        let nsAttributed: NSMutableAttributedString
        if let converted = try? NSMutableAttributedString(attributedString, including: \.elementX) {
            nsAttributed = converted
        } else {
            nsAttributed = NSMutableAttributedString(attributedString)
        }
        let string = nsAttributed.string as NSString
        let range = NSRange(location: 0, length: string.length)
        guard let regex = try? NSRegularExpression(pattern: #"(?<![A-Za-z0-9])/([A-Za-z0-9_]{1,32})(?![A-Za-z0-9_])"#) else {
            return attributedString
        }

        let matches = regex.matches(in: string as String, range: range)
        for match in matches.reversed() {
            guard match.numberOfRanges > 1 else { continue }
            let tokenRange = match.range(at: 1)
            let command = string.substring(with: tokenRange)
            guard slugs.contains(command.lowercased()) else { continue }
            if nsAttributed.attribute(.link, at: match.range.location, effectiveRange: nil) != nil {
                continue
            }
            if nsAttributed.attribute(.CodeBlock, at: match.range.location, effectiveRange: nil) != nil
                || nsAttributed.attribute(.InlineCode, at: match.range.location, effectiveRange: nil) != nil {
                continue
            }
            guard let url = url(for: command) else { continue }
            nsAttributed.addAttribute(.link, value: url, range: match.range)
            nsAttributed.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: match.range)
        }

        return (try? AttributedString(nsAttributed, including: \.elementX)) ?? AttributedString(nsAttributed)
    }

    static func slashTokens(in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"(?<![A-Za-z0-9])/([A-Za-z0-9_]{1,32})(?![A-Za-z0-9_])"#) else {
            return []
        }
        let nsText = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        var seen = Set<String>()
        var tokens: [String] = []
        for match in matches where match.numberOfRanges > 1 {
            let token = nsText.substring(with: match.range(at: 1)).lowercased()
            if seen.insert(token).inserted {
                tokens.append(token)
            }
        }
        return tokens
    }
}

struct SetkaBotCommand: Equatable, Hashable {
    let botUserID: String
    let botDisplayName: String?
    let command: String
    let description: String?
    let botAvatarURL: URL?

    init(botUserID: String,
         botDisplayName: String?,
         command: String,
         description: String?,
         botAvatarURL: URL? = nil) {
        self.botUserID = botUserID
        self.botDisplayName = botDisplayName
        self.command = command
        self.description = description
        self.botAvatarURL = botAvatarURL
    }

    var slashCommand: String {
        "/\(command)"
    }
}

struct SetkaBotInlineButton: Hashable, Identifiable {
    let text: String
    let callbackData: String?
    let url: URL?

    var id: String {
        "\(text)|\(callbackData ?? "")|\(url?.absoluteString ?? "")"
    }

    var payload: String? {
        callbackData
    }
}

struct SetkaBotInlineKeyboard: Hashable {
    let rows: [[SetkaBotInlineButton]]

    var isEmpty: Bool {
        rows.allSatisfy(\.isEmpty)
    }
}

enum SetkaBotMarkup {
    static func parseInlineKeyboard(debugInfo: TimelineItemDebugInfo) -> SetkaBotInlineKeyboard? {
        let jsonString = debugInfo.latestEditJSON ?? debugInfo.originalJSON
        guard let jsonString,
              jsonString.contains("reply_markup") || jsonString.contains("inline_keyboard") || jsonString.contains("io.setka.reply_markup"),
              let data = jsonString.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let content = (root["content"] as? [String: Any]) ?? root
        let markup = content["reply_markup"] as? [String: Any]
            ?? content["m.reply_markup"] as? [String: Any]
            ?? content["io.setka.reply_markup"] as? [String: Any]
        guard let markup else { return nil }

        let rawRows = markup["inline_keyboard"] as? [[Any]] ?? markup["keyboard"] as? [[Any]]
        guard let rawRows else { return nil }

        let rows: [[SetkaBotInlineButton]] = rawRows.compactMap { rawRow in
            let buttons = rawRow.compactMap { parseButton($0) }
            return buttons.isEmpty ? nil : buttons
        }
        let keyboard = SetkaBotInlineKeyboard(rows: rows)
        return keyboard.isEmpty ? nil : keyboard
    }

    private static func parseButton(_ raw: Any) -> SetkaBotInlineButton? {
        guard let dictionary = raw as? [String: Any] else { return nil }
        let text = (dictionary["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty else { return nil }

        let callback = (dictionary["callback_data"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let urlString = (dictionary["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = urlString.flatMap(URL.init(string:))
        let callbackData = callback?.isEmpty == false ? callback : nil
        guard callbackData != nil || url != nil else { return nil }

        return SetkaBotInlineButton(text: text, callbackData: callbackData, url: url)
    }
}

struct SetkaBotCommandsResponse: Decodable {
    let commands: [SetkaBotCommandWire]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let commands = try container.decodeIfPresent([SetkaBotCommandWire].self, forKey: .commands) {
            self.commands = commands
            return
        }
        if let commands = try container.decodeIfPresent([SetkaBotCommandWire].self, forKey: .result) {
            self.commands = commands
            return
        }
        if let result = try container.decodeIfPresent(ResultObject.self, forKey: .result) {
            commands = result.commands ?? result.list ?? []
            return
        }
        commands = []
    }

    func domainCommands(botUserID: String, botDisplayName: String?) -> [SetkaBotCommand] {
        commands.compactMap { $0.toDomain(botUserID: botUserID, botDisplayName: botDisplayName) }
    }

    private struct ResultObject: Decodable {
        let commands: [SetkaBotCommandWire]?
        let list: [SetkaBotCommandWire]?
    }

    private enum CodingKeys: String, CodingKey {
        case commands
        case result
    }
}

struct SetkaBotCommandWire: Decodable {
    let command: String?
    let description: String?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        command = try container.decodeIfPresent(String.self, forKey: .command)
            ?? container.decodeIfPresent(String.self, forKey: .cmd)
            ?? container.decodeIfPresent(String.self, forKey: .name)
        description = try container.decodeIfPresent(String.self, forKey: .description)
    }

    func toDomain(botUserID: String, botDisplayName: String?) -> SetkaBotCommand? {
        guard let raw = command?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let normalized = raw.hasPrefix("/") ? String(raw.dropFirst()) : raw
        guard !normalized.isEmpty else { return nil }
        let trimmedDescription = description?.trimmingCharacters(in: .whitespacesAndNewlines)
        return SetkaBotCommand(botUserID: botUserID,
                               botDisplayName: botDisplayName,
                               command: normalized,
                               description: trimmedDescription?.isEmpty == false ? trimmedDescription : nil,
                               botAvatarURL: nil)
    }

    private enum CodingKeys: String, CodingKey {
        case command
        case description
        case cmd
        case name
    }
}
