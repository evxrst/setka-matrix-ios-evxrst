//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import MatrixRustSDK

struct SetkaUpdateManifest: Codable, Equatable {
    let versionCode: Int?
    let versionName: String?
    let apk: String?
    let apkUrl: String?
    let appStoreUrl: String?
    let title: String?
    let message: String?
    let changelog: String?
    let mandatory: Bool?
    let important: Bool?
    let sha256: String?

    enum CodingKeys: String, CodingKey {
        case versionCode = "version_code"
        case versionName = "version_name"
        case apk
        case apkUrl = "apk_url"
        case appStoreUrl = "app_store_url"
        case title, message, changelog, mandatory, important, sha256
    }

    var isMandatoryUpdate: Bool {
        mandatory == true || important == true
    }

    func shouldOfferUpdate(installedVersionCode: Int, installedVersionName: String) -> Bool {
        let versionNameComparison = SetkaUpdateVersionComparator.compareVersionNames(remoteVersionName: versionName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                                                                                     installedVersionName: installedVersionName.trimmingCharacters(in: .whitespacesAndNewlines))
        if versionNameComparison != 0 {
            return versionNameComparison > 0
        }
        guard let remoteVersionCode = versionCode else { return false }
        return SetkaUpdateVersionComparator.normalizeComparableVersionCode(remoteVersionCode)
            > SetkaUpdateVersionComparator.normalizeComparableVersionCode(installedVersionCode)
    }

    func resolvedUpdateURL(baseURL: String = SetkaServer.baseURL) -> URL? {
        let candidates = [appStoreUrl, apkUrl, apk]
        for candidate in candidates {
            guard let candidate, !candidate.isEmpty else { continue }
            if candidate.hasPrefix("http://") || candidate.hasPrefix("https://") {
                return URL(string: candidate)
            }
            let normalizedBase = baseURL.hasSuffix("/") ? baseURL : "\(baseURL)/"
            return URL(string: normalizedBase + candidate.trimmingCharacters(in: CharacterSet(charactersIn: "/")))
        }
        return nil
    }
}

struct SetkaUpdateInfo: Equatable {
    let manifest: SetkaUpdateManifest
    let updateURL: URL?
}

enum SetkaUpdateVersionComparator {
    static func normalizeComparableVersionCode(_ versionCode: Int) -> Int {
        versionCode >= 100_000_000 ? versionCode / 10 : versionCode
    }

    static func compareVersionNames(remoteVersionName: String, installedVersionName: String) -> Int {
        if remoteVersionName.isEmpty || installedVersionName.isEmpty { return 0 }
        if remoteVersionName == installedVersionName { return 0 }

        let remoteParts = versionNameParts(in: remoteVersionName)
        let installedParts = versionNameParts(in: installedVersionName)
        if remoteParts.isEmpty || installedParts.isEmpty {
            switch remoteVersionName.compare(installedVersionName) {
            case .orderedAscending: return -1
            case .orderedSame: return 0
            case .orderedDescending: return 1
            }
        }

        let maxSize = max(remoteParts.count, installedParts.count)
        for index in 0..<maxSize {
            let remotePart = remoteParts.indices.contains(index) ? remoteParts[index] : 0
            let installedPart = installedParts.indices.contains(index) ? installedParts[index] : 0
            if remotePart != installedPart {
                return remotePart < installedPart ? -1 : 1
            }
        }
        return switch remoteVersionName.compare(installedVersionName) {
        case .orderedAscending: -1
        case .orderedSame: 0
        case .orderedDescending: 1
        }
    }

    private static func versionNameParts(in versionName: String) -> [Int] {
        versionName
            .split(whereSeparator: { !$0.isNumber })
            .compactMap { Int($0) }
    }
}

enum SetkaServer {
    /// Matrix Client-Server API base (Synapse). `setka-matrix.ru` is the login landing page only.
    static let homeserverURL = URL(string: "https://matrix.setka-matrix.ru")!
    static let homeserverName = "matrix.setka-matrix.ru"

    /// Legacy hostname shown in invites; `.well-known` redirects to ``homeserverURL``.
    static let legacyHomeserverName = "setka-matrix.ru"

    static func isSetkaHomeserver(_ serverName: String?) -> Bool {
        guard let serverName, !serverName.isEmpty else { return false }
        let host = serverName.lowercased()
        return host == homeserverName
            || host == legacyHomeserverName
            || host.hasSuffix(".\(legacyHomeserverName)")
    }

    static func isSetkaPaymentReturnHost(_ host: String) -> Bool {
        let normalized = host.lowercased()
        return normalized == homeserverName || normalized == legacyHomeserverName
    }

    /// Topic prefix marking a Setka broadcast channel room (Android `SetkaChannelConfig.TOPIC_MARKER`).
    static let channelTopicMarker = "setka:channel"

    /// Privacy policy, terms and the other PDFs, one page.
    static let documentsURL = URL(string: "https://setka-matrix.ru/?page_id=435")!

    /// LiveKit JWT service. Same address the Android native call uses when the homeserver
    /// does not advertise a MatrixRTC transport.
    static let liveKitJWTServiceURL = URL(string: "https://call.setka-matrix.ru/livekit/jwt")!

    /// Host for user/room share permalinks (`https://share.setka-matrix.ru/#/@user:server`).
    static let shareHost = "share.setka-matrix.ru"

    /// Rewrites an SDK `matrix.to` permalink to the Setka share host so outgoing links open in the app/landing.
    static func sharePermalink(from url: URL) -> URL {
        guard url.host == "matrix.to",
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url
        }
        components.scheme = "https"
        components.host = shareHost
        return components.url ?? url
    }

    static func userSharePermalink(userID: String) -> URL? {
        guard let matrixTo = try? matrixToUserPermalink(userId: userID),
              let url = URL(string: matrixTo) else {
            return nil
        }
        return sharePermalink(from: url)
    }

    // Sygnal `app_id` registered with the homeserver pusher — must match push gateway config.
    // The APNs `.p8` key lives on Sygnal, not in the iOS client. Debug builds get sandbox APNs tokens,
    // which the production app ID would reject (and Synapse then drops the pusher), so they use their own.
    #if DEBUG
    static let pushPusherAppID = "com.setkagroup.matrix.ios.dev"
    #else
    static let pushPusherAppID = "com.setkagroup.matrix.ios.prod"
    #endif

    /// Sygnal push gateway. `setka-matrix.ru` is Synapse and answers `M_UNRECOGNIZED` on this path.
    /// The notify endpoint that accepts a pusher lives on the matrix host.
    static let pushGatewayURL = homeserverURL

    /// Base URL for Setka REST calls (`setka_profile`, `contact_list`, …).
    static func apiBaseURL(userIDServerName: String?, sessionHomeserver: String) -> String {
        if let userIDServerName, !userIDServerName.isEmpty {
            return "https://\(userIDServerName)".trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        }

        let normalized = sessionHomeserver.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let host = URL(string: normalized)?.host else { return normalized }
        if host == legacyHomeserverName {
            return homeserverURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        }
        return normalized
    }

    /// OAuth redirect URI accepted by Setka MAS (matches Android `login_redirect_scheme`).
    static let oAuthRedirectURL = URL(string: "io.element.android:/")!

    static let baseURL = "https://web.setka-matrix.ru"
    static let updateManifestURL = URL(string: "\(baseURL)/themes/element/img/app-ios/update.json")
    static let wallpaperBasePath = "/themes/element/img"

    static func updateManifestRequestURL() -> URL? {
        guard let updateManifestURL else { return nil }
        var components = URLComponents(url: updateManifestURL, resolvingAgainstBaseURL: false)
        var queryItems = components?.queryItems ?? []
        queryItems.append(.init(name: "ts", value: String(Int(Date().timeIntervalSince1970))))
        components?.queryItems = queryItems
        return components?.url
    }
}

enum SetkaWallpaperDefaults {
    static let lightWallpaperURL = URL(string: "https://web.setka-matrix.ru/themes/element/img/backgrounds/light_bg.png")
    static let darkWallpaperURL = URL(string: "https://web.setka-matrix.ru/themes/element/img/backgrounds/dark_bg.png")

    static func defaultWallpaperURL(isDark: Bool) -> URL? {
        isDark ? darkWallpaperURL : lightWallpaperURL
    }
}
