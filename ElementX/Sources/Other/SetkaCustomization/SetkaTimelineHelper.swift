//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum SetkaTimelineHelper {
    /// User-facing label for Setka video notes (circles) — notifications, feed, room list, etc.
    static var videoNoteDisplayName: String {
        UntranslatedL10n.commonVideoMessage
    }

    /// Detects if a video message is actually a Setka video note from its filename.
    static func isVideoNote(filename: String?) -> Bool {
        filename?.localizedCaseInsensitiveContains("video-note") == true
    }

    /// Music sent as `m.file` (mp3, m4a, …) should play in the compact player.
    static func isAudioFile(filename: String?, mimeType: String?) -> Bool {
        if let mimeType, mimeType.lowercased().hasPrefix("audio/") {
            return true
        }
        guard let filename else { return false }
        let lowercased = filename.lowercased()
        let extensions = [".mp3", ".m4a", ".aac", ".wav", ".flac", ".ogg", ".opus", ".aiff", ".aif", ".caf", ".wma"]
        return extensions.contains { lowercased.hasSuffix($0) }
    }

    /// Files sent as `m.file` that are actually videos (cover + player, not a document tile).
    static func isVideoFile(filename: String?, mimeType: String?) -> Bool {
        if let mimeType, mimeType.lowercased().hasPrefix("video/") {
            return true
        }
        guard let filename else { return false }
        if isVideoNote(filename: filename) {
            return true
        }
        let lowercased = filename.lowercased()
        let extensions = [".mp4", ".mov", ".m4v", ".webm", ".mkv", ".3gp", ".avi"]
        return extensions.contains { lowercased.hasSuffix($0) }
    }

    /// Prefer a real caption when present; otherwise show «Видео-сообщение» for video notes.
    static func displayName(filename: String?, caption: String?) -> String {
        if let caption, !caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !isVideoNote(filename: caption) {
            return caption
        }
        if isVideoNote(filename: filename) {
            return videoNoteDisplayName
        }
        return caption ?? filename ?? videoNoteDisplayName
    }

    /// Replaces a bare `video-note-….mp4` body with the friendly label.
    static func displayBodyIfVideoNoteFilename(_ body: String) -> String {
        isVideoNote(filename: body) ? videoNoteDisplayName : body
    }
    
    /// Detects if a video message is actually a Setka video note.
    /// Uses the same heuristics as the Android client:
    /// 1. Filename starts with "video-note"
    /// 2. Raw JSON contains "io.setka.video_note" or "io.element.video_note"
    static func isVideoNote(filename: String?, debugInfo: TimelineItemDebugInfo) -> Bool {
        if isVideoNote(filename: filename) {
            return true
        }
        let json = debugInfo.latestEditJSON ?? debugInfo.originalJSON ?? ""
        return json.localizedCaseInsensitiveContains("io.setka.video_note") ||
            json.localizedCaseInsensitiveContains("io.element.video_note")
    }
    
    /// Recovers custom emoji formatted body from raw event JSON.
    /// When the rich editor doesn't produce proper custom emoji HTML,
    /// this extracts it from the raw content.
    static func recoverCustomEmojiFormattedBody(debugInfo: TimelineItemDebugInfo) -> String? {
        let rawJson = debugInfo.latestEditJSON ?? debugInfo.originalJSON
        guard let rawJson else { return nil }
        
        guard let jsonData = rawJson.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let content = json["content"] as? [String: Any] else {
            return nil
        }
        
        let formattedBody = content["formatted_body"] as? String ?? ""
        let trimmed = formattedBody.trimmingCharacters(in: .whitespacesAndNewlines)
        
        guard !trimmed.isEmpty, trimmed.localizedCaseInsensitiveContains("data-mx-emoticon") else {
            return nil
        }
        
        return trimmed
    }
    
    /// Checks if a formatted body already contains Setka custom emoji HTML.
    static func hasCustomEmojiHtml(_ formattedBody: String?) -> Bool {
        formattedBody?.localizedCaseInsensitiveContains("data-mx-emoticon") == true
    }
    
    /// Parses a Telegram-style forwarded message source from raw event JSON.
    static func parseForwardedSource(debugInfo: TimelineItemDebugInfo) -> SetkaForwardedMessageSource? {
        let jsonString = debugInfo.latestEditJSON ?? debugInfo.originalJSON
        guard let jsonString,
              let data = jsonString.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = root["content"] as? [String: Any] else {
            return nil
        }

        if let forwarded = content["m.forwarded"] as? [String: Any] {
            return parseForwardedDictionary(forwarded)
        }
        if let forwarded = content["forwarded"] as? [String: Any] {
            return parseForwardedDictionary(forwarded)
        }
        if let forwarded = content["io.setka.forwarded"] as? [String: Any] {
            return parseForwardedDictionary(forwarded)
        }
        if let name = content["forwarded_from_display_name"] as? String ?? content["forwarded_from_name"] as? String {
            let avatarString = content["forwarded_from_avatar_url"] as? String
            return SetkaForwardedMessageSource(displayName: name,
                                               avatarURL: avatarString.flatMap(URL.init(string:)))
        }
        return nil
    }

    private static func parseForwardedDictionary(_ dictionary: [String: Any]) -> SetkaForwardedMessageSource? {
        let name = dictionary["displayname"] as? String
            ?? dictionary["display_name"] as? String
            ?? dictionary["name"] as? String
            ?? dictionary["user_id"] as? String
        guard let name, !name.isEmpty else { return nil }
        let avatarString = dictionary["avatar_url"] as? String ?? dictionary["avatarUrl"] as? String
        return SetkaForwardedMessageSource(displayName: name,
                                           avatarURL: avatarString.flatMap(URL.init(string:)))
    }

    /// Extracts the emoji token from a custom emoji HTML img tag.
    /// E.g., from `<img data-mx-emoticon src="..." alt=":my_emoji:" ...>` extracts `:my_emoji:`
    static func extractEmojiToken(from htmlBody: String) -> [String] {
        let pattern = #"<img[^>]*data-mx-emoticon[^>]*alt="([^"]+)"[^>]*>"#
        guard let regex = try? Regex(pattern) else { return [] }
        return htmlBody.matches(of: regex)
            .compactMap { $0.output[1].substring }
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}
