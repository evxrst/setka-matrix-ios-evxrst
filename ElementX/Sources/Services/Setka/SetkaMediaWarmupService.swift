//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import UIKit

/// Deduplicated media warmup into Kingfisher memory/disk — avoids re-fetching on every screen visit.
@MainActor
final class SetkaMediaWarmupService {
    static let shared = SetkaMediaWarmupService()

    struct ProfileDecoration: Equatable {
        let statusEmojiMxc: String?
        let badgeEmojiMxc: String?
    }

    private(set) var cachedOwnProfile: SetkaProfile?
    private var profileDecorationsByUserID: [String: ProfileDecoration] = [:]
    private var warmedKeys = Set<String>()

    private init() { }

    func updateOwnProfile(_ profile: SetkaProfile, mediaProvider: MediaProviderProtocol) {
        cachedOwnProfile = profile.normalized()
        Task {
            await warmMXC(profile.backgroundMxc, mediaProvider: mediaProvider)
            await warmMXC(profile.badgeEmojiMxc, mediaProvider: mediaProvider)
            await warmMXC(profile.statusEmojiMxc, mediaProvider: mediaProvider)
        }
    }

    func storeProfileDecoration(for userID: String, statusEmojiMxc: String?, badgeEmojiMxc: String?) {
        profileDecorationsByUserID[userID] = ProfileDecoration(statusEmojiMxc: statusEmojiMxc,
                                                                 badgeEmojiMxc: badgeEmojiMxc)
    }

    func profileDecoration(for userID: String) -> ProfileDecoration? {
        profileDecorationsByUserID[userID]
    }

    func warmProfileEmojis(statusEmojiMxc: String?, badgeEmojiMxc: String?, mediaProvider: MediaProviderProtocol) async {
        let emojiSize = CGSize(width: 16, height: 16)
        await warmMXC(statusEmojiMxc, mediaProvider: mediaProvider, size: emojiSize)
        await warmMXC(badgeEmojiMxc, mediaProvider: mediaProvider, size: emojiSize)
    }

    func warmMXC(_ mxc: String?, mediaProvider: MediaProviderProtocol, size: CGSize? = nil) async {
        guard let source = mediaSource(from: mxc) else { return }
        let key = cacheKey(for: source.url, size: size)
        guard warmedKeys.insert(key).inserted else { return }

        if mediaProvider.imageFromSource(source, size: size) != nil {
            return
        }

        _ = await mediaProvider.loadImageFromSource(source, size: size)
    }

    func warmFeedPosts(_ posts: [SetkaFeedPost], mediaProvider: MediaProviderProtocol) async {
        let thumbSize = CGSize(width: 512, height: 512)
        for post in posts.prefix(6) {
            await warmMXC(post.mediaMXC, mediaProvider: mediaProvider, size: thumbSize)
            if let avatar = post.channelAvatar {
                await warmMXC(avatar, mediaProvider: mediaProvider, size: CGSize(width: 96, height: 96))
            }
        }
    }

    func warmRoomListBackgrounds(_ entries: [(backgroundMxc: String?, colorHex: String?)],
                                 mediaProvider: MediaProviderProtocol) async {
        let rowSize = CGSize(width: 320, height: 120)
        for entry in entries.prefix(24) {
            await warmMXC(entry.backgroundMxc, mediaProvider: mediaProvider, size: rowSize)
        }
    }

    func resetSessionCache() {
        cachedOwnProfile = nil
        profileDecorationsByUserID.removeAll()
        warmedKeys.removeAll()
    }

    private func mediaSource(from mxc: String?) -> MediaSourceProxy? {
        guard let mxc,
              !mxc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let url = URL(string: mxc) else { return nil }
        return try? MediaSourceProxy(url: url, mimeType: nil)
    }

    private func cacheKey(for url: URL, size: CGSize?) -> String {
        if let size {
            return "\(url.absoluteString){\(size.width),\(size.height)}"
        }
        return url.absoluteString
    }
}
