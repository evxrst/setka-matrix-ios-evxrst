//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

struct SetkaEmojiHelper {
    private static let tokenSanitizer = /[^A-Za-z0-9_]+/
    private static let tokenCollapse = /_+/

    static func inlineEmojiToken(for sticker: SetkaSticker) -> String {
        let normalizedName = sticker.name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "_")
            .replacing(tokenSanitizer, with: "_")
            .replacing(tokenCollapse, with: "_")
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        let safeName = normalizedName.isEmpty ? "emoji" : normalizedName
        return ":\(safeName):"
    }

    static func inlineEmojiHTML(for sticker: SetkaSticker, token: String) -> String {
        let width = max(sticker.width ?? 50, 20)
        let height = max(sticker.height ?? 50, 20)
        let escapedName = sticker.name
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
        let escapedMxc = sticker.mxcUrl
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
        let escapedToken = token
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")

        return "<img data-mx-emoticon src=\"\(escapedMxc)\" alt=\"\(escapedToken)\" title=\"\(escapedName)\" width=\"\(width)\" height=\"\(height)\" />"
    }

    static func applyCustomEmojiFormatting(
        body: String,
        htmlBody: String?,
        packs: [SetkaStickerPack]
    ) -> (body: String, htmlBody: String?) {
        if htmlBody?.contains("data-mx-emoticon") == true {
            return (body, htmlBody)
        }

        var seen = Set<String>()
        var customEmojiEntries: [(String, SetkaSticker)] = []
        for pack in packs where pack.kind == .emoji {
            for sticker in pack.stickers {
                let token = inlineEmojiToken(for: sticker)
                if seen.insert(token).inserted {
                    customEmojiEntries.append((token, sticker))
                }
            }
        }
        customEmojiEntries.sort { $0.0.count > $1.0.count }

        guard !customEmojiEntries.isEmpty else { return (body, htmlBody) }

        let matchingEntries = customEmojiEntries.filter { token, _ in
            body.contains(token) || htmlBody?.contains(token) == true
        }
        guard !matchingEntries.isEmpty else { return (body, htmlBody) }

        var formattedHtml = htmlBody ?? body
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n", with: "<br>")

        for (token, sticker) in matchingEntries {
            let html = inlineEmojiHTML(for: sticker, token: token)
            formattedHtml = formattedHtml.replacingOccurrences(of: token, with: html)
        }

        return (body, formattedHtml)
    }

    static func containsCustomEmoji(body: String, packs: [SetkaStickerPack]) -> Bool {
        guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        var seen = Set<String>()
        for pack in packs where pack.kind == .emoji {
            for sticker in pack.stickers {
                seen.insert(inlineEmojiToken(for: sticker))
            }
        }
        return seen.contains { body.contains($0) }
    }

    /// Fast local check — avoids Setka API calls on every message send.
    static func messageMightContainCustomEmojiTokens(body: String) -> Bool {
        body.range(of: #":[A-Za-z0-9_]+:"#, options: .regularExpression) != nil
    }

    static func customEmojiFallbackBody(from htmlBody: String?) -> String? {
        guard let htmlBody, htmlBody.contains("data-mx-emoticon") else { return nil }
        let pattern = #"<img[^>]*data-mx-emoticon[^>]*alt="([^"]+)"[^>]*>"#
        guard let regex = try? Regex(pattern) else { return nil }
        let tokens = htmlBody.matches(of: regex)
            .compactMap { $0.output[1].substring }
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return tokens.isEmpty ? nil : tokens.joined(separator: " ")
    }
}
