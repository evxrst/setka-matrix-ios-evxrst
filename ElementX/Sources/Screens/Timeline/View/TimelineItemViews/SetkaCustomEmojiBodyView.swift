//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI
import UIKit

/// Renders message bodies that contain Setka custom emoji (`data-mx-emoticon` HTML).
///
/// Custom emoji are drawn as inline `Text` image runs (same line-breaking rules as a
/// single character), not as separate flow-layout tiles that wrap as whole blocks.
struct SetkaCustomEmojiBodyView: View {
    private enum Constants {
        static let emojiSize: CGFloat = 18
        static let tokenPattern = #":[A-Za-z0-9_\-]{1,64}:"#
    }
    
    // Compiled once: these run for every chat-list row and timeline item on each render.
    private static let tokenRegex = try? NSRegularExpression(pattern: Constants.tokenPattern)
    private static let emoticonTagRegex = try? NSRegularExpression(pattern: #"<img[^>]*data-mx-emoticon[^>]*>"#,
                                                                   options: [.caseInsensitive])
    private static let attributeRegex = try? NSRegularExpression(pattern: #"([A-Za-z0-9:_-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#,
                                                                 options: [.caseInsensitive])
    
    let htmlBody: String
    let plainBody: String
    var mediaProvider: MediaProviderProtocol?
    var trailingReservedSize: CGSize = .zero
    var knownEmojisByToken: [String: SetkaSticker] = [:]
    var textFont: Font = .compound.bodyLG
    var textColor: Color = .compound.textPrimary
    var emojiSize: CGFloat = Constants.emojiSize

    @State private var imagesByMXC: [String: UIImage] = [:]

    static func canRenderCustomEmoji(htmlBody: String?, plainBody: String, knownEmojisByToken: [String: SetkaSticker]) -> Bool {
        // Every token is `:name:`, so most bodies are rejected without any regex work.
        guard plainBody.contains(":") else {
            return false
        }
        
        let htmlTokenToURL = parseEmojiURLsFromHTML(htmlBody)
        guard !knownEmojisByToken.isEmpty || !htmlTokenToURL.isEmpty, let regex = tokenRegex else {
            return false
        }
        
        let nsBody = plainBody as NSString
        let matches = regex.matches(in: plainBody, range: NSRange(location: 0, length: nsBody.length))
        return matches.contains { match in
            let token = nsBody.substring(with: match.range)
            return knownEmojisByToken[token] != nil || htmlTokenToURL[token] != nil
        }
    }

    var body: some View {
        inlineText
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
            .padding(.trailing, trailingReservedSize.width)
            .padding(.bottom, trailingReservedSize.height)
            .task(id: imageLoadKey) {
                await loadImages()
            }
    }

    private var segments: [SetkaCustomEmojiSegment] {
        Self.parseSegments(htmlBody: htmlBody,
                           fallbackBody: plainBody,
                           knownEmojisByToken: knownEmojisByToken,
                           emojiSize: emojiSize)
    }

    private var imageLoadKey: String {
        segments.compactMap { segment in
            if case .emoticon(let emoticon) = segment.kind {
                return emoticon.mxcURL
            }
            return nil
        }
        .joined(separator: "|")
    }

    /// Single `Text` tree so emoji participate in line breaking like one character.
    private var inlineText: Text {
        segments.reduce(Text(verbatim: "")) { partial, segment in
            switch segment.kind {
            case .text(let value):
                return partial + Text(verbatim: value)
                    .font(textFont)
                    .foregroundColor(textColor)
            case .emoticon(let emoticon):
                let image = imagesByMXC[emoticon.mxcURL] ?? Self.placeholderImage(size: emoticon.size)
                let rendered = Self.squareImage(image, size: emoticon.size)
                return partial + Text(Image(uiImage: rendered))
                    .baselineOffset(Self.baselineOffset(for: emoticon.size))
            }
        }
    }

    private func loadImages() async {
        let urls = segments.compactMap { segment -> String? in
            if case .emoticon(let emoticon) = segment.kind {
                return emoticon.mxcURL
            }
            return nil
        }
        guard !urls.isEmpty, let mediaProvider else { return }

        var loaded: [String: UIImage] = [:]
        for mxc in Set(urls) {
            if imagesByMXC[mxc] != nil { continue }
            guard let url = URL(string: mxc),
                  let mediaSource = try? MediaSourceProxy(url: url, mimeType: nil) else {
                continue
            }

            let pointSize = CGSize(width: emojiSize * 2, height: emojiSize * 2)
            if let cached = mediaProvider.imageFromSource(mediaSource, size: pointSize)
                ?? mediaProvider.imageFromSource(mediaSource) {
                loaded[mxc] = cached
                continue
            }

            switch await mediaProvider.loadImageFromSource(mediaSource, size: pointSize) {
            case .success(let image):
                loaded[mxc] = image
            case .failure:
                if case .success(let image) = await mediaProvider.loadImageFromSource(mediaSource, size: nil) {
                    loaded[mxc] = image
                }
            }
        }

        guard !loaded.isEmpty else { return }
        imagesByMXC.merge(loaded) { _, new in new }
    }

    private static func baselineOffset(for size: CGFloat) -> CGFloat {
        let font = UIFont.preferredFont(forTextStyle: .body)
        // Sit the glyph on the text baseline like a Unicode emoji.
        return font.descender + (font.lineHeight - size) / 2
    }

    private static func squareImage(_ image: UIImage, size: CGFloat) -> UIImage {
        let target = CGSize(width: size, height: size)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = UIScreen.main.scale
        format.opaque = false
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    private static func placeholderImage(size: CGFloat) -> UIImage {
        let target = CGSize(width: size, height: size)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = UIScreen.main.scale
        format.opaque = false
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            UIColor.secondarySystemFill.withAlphaComponent(0.35).setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: target), cornerRadius: size * 0.2).fill()
        }
    }
}

// MARK: - Parsing

private struct SetkaCustomEmojiSegment: Identifiable {
    enum Kind {
        case text(String)
        case emoticon(SetkaParsedEmoticon)
    }

    let id: Int
    let kind: Kind
}

private struct SetkaParsedEmoticon {
    let token: String
    let mxcURL: String
    let size: CGFloat
}

private extension SetkaCustomEmojiBodyView {
    static func parseSegments(htmlBody: String,
                              fallbackBody: String,
                              knownEmojisByToken: [String: SetkaSticker],
                              emojiSize: CGFloat) -> [SetkaCustomEmojiSegment] {
        let knownTokenToURL = knownEmojisByToken.reduce(into: [String: String]()) { dictionary, entry in
            dictionary[entry.key] = entry.value.mxcUrl
        }
        let htmlTokenToURL = Self.parseEmojiURLsFromHTML(htmlBody)
        let tokenToURL = knownTokenToURL.merging(htmlTokenToURL) { current, _ in current }
        
        guard !tokenToURL.isEmpty else {
            return [.init(id: 0, kind: .text(fallbackBody))]
        }
        
        guard let regex = Self.tokenRegex else {
            return [.init(id: 0, kind: .text(fallbackBody))]
        }
        
        let nsBody = fallbackBody as NSString
        let matches = regex.matches(in: fallbackBody, range: NSRange(location: 0, length: nsBody.length))
        guard !matches.isEmpty else {
            return [.init(id: 0, kind: .text(fallbackBody))]
        }
        
        var segments: [SetkaCustomEmojiSegment] = []
        var cursor = 0
        for match in matches {
            let range = match.range
            if range.location > cursor {
                let text = nsBody.substring(with: NSRange(location: cursor, length: range.location - cursor))
                if !text.isEmpty {
                    segments.append(.init(id: segments.count, kind: .text(text)))
                }
            }
            
            let token = nsBody.substring(with: range)
            guard let mxcURL = tokenToURL[token] else {
                if !token.isEmpty {
                    segments.append(.init(id: segments.count, kind: .text(token)))
                }
                cursor = range.location + range.length
                continue
            }
            
            let emoticon = SetkaParsedEmoticon(token: token, mxcURL: mxcURL, size: emojiSize)
            segments.append(.init(id: segments.count, kind: .emoticon(emoticon)))
            cursor = range.location + range.length
        }
        
        if cursor < nsBody.length {
            let trailingText = nsBody.substring(with: NSRange(location: cursor, length: nsBody.length - cursor))
            if !trailingText.isEmpty {
                segments.append(.init(id: segments.count, kind: .text(trailingText)))
            }
        }
        
        if !segments.contains(where: {
            if case .emoticon = $0.kind {
                return true
            }
            return false
        }) {
            return [.init(id: 0, kind: .text(fallbackBody))]
        }
        
        return segments
    }
    
    static func parseEmojiURLsFromHTML(_ htmlBody: String?) -> [String: String] {
        guard let htmlBody, !htmlBody.isEmpty else { return [:] }
        
        let tagRegex = emoticonTagRegex
        let attrRegex = attributeRegex
        guard let tagRegex, let attrRegex else {
            return [:]
        }
        
        let nsHTML = htmlBody as NSString
        let tagMatches = tagRegex.matches(in: htmlBody, range: NSRange(location: 0, length: nsHTML.length))
        guard !tagMatches.isEmpty else { return [:] }
        
        var result: [String: String] = [:]
        for tagMatch in tagMatches {
            let tag = nsHTML.substring(with: tagMatch.range)
            let nsTag = tag as NSString
            let attributeMatches = attrRegex.matches(in: tag, range: NSRange(location: 0, length: nsTag.length))
            
            var attributes: [String: String] = [:]
            for attributeMatch in attributeMatches {
                guard attributeMatch.numberOfRanges >= 5 else { continue }
                let key = nsTag.substring(with: attributeMatch.range(at: 1)).lowercased()
                let candidateRanges = [attributeMatch.range(at: 2), attributeMatch.range(at: 3), attributeMatch.range(at: 4)]
                let firstValue = candidateRanges
                    .filter { $0.location != NSNotFound && $0.length > 0 }
                    .map { nsTag.substring(with: $0) }
                    .first ?? ""
                attributes[key] = firstValue
            }
            
            let token = (attributes["alt"] ?? attributes["title"] ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let src = (attributes["data-mx-url"] ?? attributes["data-mx-src"] ?? attributes["src"] ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: #"\s+"#, with: "", options: .regularExpression)
            
            guard !token.isEmpty, !src.isEmpty else { continue }
            result[token] = src
        }
        
        return result
    }
}
