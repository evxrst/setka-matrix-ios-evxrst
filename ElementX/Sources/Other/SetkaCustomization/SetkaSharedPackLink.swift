//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum SetkaSharedPackLinkParser {
    static let shareLinkPrefixes = [
        "https://web.setka-matrix.ru/#/setka-pack/",
        "https://matrix.setka-matrix.ru/setka-pack/"
    ]

    struct Link: Equatable {
        let token: String
        let url: String
        let name: String?
        let kind: String?
        let iconMxcUrl: String?
        let creatorUserID: String?
    }

    static func parseToken(from url: URL) -> String? {
        if let link = parse(text: url.absoluteString) {
            return link.token
        }
        
        if let fragment = url.fragment?.trimmingCharacters(in: .whitespacesAndNewlines),
           fragment.hasPrefix("/setka-pack/") {
            let token = String(fragment.dropFirst("/setka-pack/".count))
            return parse(text: "\(shareLinkPrefixes[0])\(token)")?.token
        }
        
        let pathComponents = url.pathComponents.filter { $0 != "/" }
        if pathComponents.count >= 2,
           pathComponents[0] == "setka-pack" {
            let token = pathComponents[1]
            return parse(text: "\(shareLinkPrefixes[1])\(token)")?.token
        }
        
        return nil
    }

    static func parse(text: String) -> Link? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let prefix = shareLinkPrefixes.first(where: { trimmed.hasPrefix($0) }) else { return nil }
        
        let token = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = token.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, parts[0] == "v1", !parts[1].isEmpty else { return nil }

        guard let payloadData = Data(base64URLEncoded: parts[1]),
              let payloadJson = try? JSONSerialization.jsonObject(with: payloadData) as? [String: Any] else {
            return nil
        }

        let name = (payloadJson["n"] as? String)?.nilIfBlank
        let kind = (payloadJson["k"] as? String)?.nilIfBlank
        let icon = (payloadJson["i"] as? String)?.nilIfBlank
        let creatorUserID = (payloadJson["u"] as? String)?.nilIfBlank

        return Link(token: token,
                    url: "\(prefix)\(token)",
                    name: name,
                    kind: kind,
                    iconMxcUrl: icon,
                    creatorUserID: creatorUserID)
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

private extension Data {
    init?(base64URLEncoded string: String) {
        var base64 = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let padding = (4 - base64.count % 4) % 4
        base64.append(String(repeating: "=", count: padding))
        self.init(base64Encoded: base64)
    }
}
