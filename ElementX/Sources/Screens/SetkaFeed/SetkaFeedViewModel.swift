//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation

@MainActor
final class SetkaFeedViewModel: ObservableObject {
    @Published var selectedTab: SetkaFeedTab = .recommended
    @Published var posts: [SetkaFeedPost] = []
    @Published var publicChannels: [SetkaPublicChannel] = []
    @Published var isLoading = false
    @Published var isLoadingMore = false
    @Published var loadError: String?
    @Published var channelsError: String?
    @Published var showSearch = false
    @Published var searchQuery = ""
    @Published var searchResults: [SetkaFeedPost] = []
    @Published var isSearching = false
    @Published var searchError: String?
    @Published private(set) var knownEmojisByToken: [String: SetkaSticker] = [:]
    /// Set only from a server answer, so cached posts shown while loading never end on "that's all".
    @Published private(set) var hasReachedEnd = false

    var onOpenRoom: ((String) -> Void)?
    var onOpenComments: ((SetkaFeedPost) -> Void)?
    var onSharePost: ((SetkaFeedPost) -> Void)?

    private let api: SetkaAPIServiceProtocol
    private let clientProxy: ClientProxyProtocol
    private let mediaProvider: MediaProviderProtocol
    private var nextBatch: String?
    private var searchTask: Task<Void, Never>?
    private var recordedViews = Set<String>()
    private var hasLoadedEmojiIndex = false
    private var feedLoadGeneration: UInt64 = 0
    private let feedCache: SetkaFeedCache

    /// Cached posts shown before the network answers; their media was warmed on the previous visit.
    private static let instantCachedPostsCount = 7

    init(api: SetkaAPIServiceProtocol, clientProxy: ClientProxyProtocol, mediaProvider: MediaProviderProtocol) {
        self.api = api
        self.clientProxy = clientProxy
        self.mediaProvider = mediaProvider
        feedCache = SetkaFeedCache(userID: clientProxy.userID)
    }

    func appearIfNeeded() {
        Task { await loadEmojiIndexIfNeeded() }
        switch selectedTab {
        case .channels:
            if publicChannels.isEmpty {
                Task { await loadChannels() }
            }
        case .recommended, .subscriptions:
            if posts.isEmpty {
                startFeedLoad(reset: true)
            }
        }
    }

    func selectTab(_ tab: SetkaFeedTab) {
        guard selectedTab != tab else { return }
        selectedTab = tab
        if tab == .channels {
            appearIfNeeded()
        } else {
            startFeedLoad(reset: true)
        }
    }

    private func startFeedLoad(reset: Bool) {
        feedLoadGeneration &+= 1
        let generation = feedLoadGeneration
        Task { await loadFeed(reset: reset, generation: generation) }
    }

    func loadMore() {
        guard !isLoadingMore, nextBatch != nil, selectedTab != .channels else { return }
        let generation = feedLoadGeneration
        Task { await loadFeed(reset: false, generation: generation) }
    }

    func retry() {
        if selectedTab == .channels {
            Task { await loadChannels() }
        } else {
            startFeedLoad(reset: true)
        }
    }

    func openSearch() {
        showSearch = true
    }

    func closeSearch() {
        showSearch = false
        searchQuery = ""
        searchResults = []
        searchError = nil
        isSearching = false
        searchTask?.cancel()
    }

    func updateSearchQuery(_ query: String) {
        searchQuery = query
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            searchResults = []
            searchError = nil
            isSearching = false
            return
        }
        isSearching = true
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled else { return }
            switch await api.searchFeedPosts(query: trimmed, limit: 20, since: nil) {
            case .success(let page):
                searchResults = await hydrateCommentCounts(enrichMembership(page.posts))
                searchError = nil
            case .failure(let error):
                searchError = error.localizedDescription
            }
            isSearching = false
        }
    }

    func openChannel(_ roomID: String) {
        onOpenRoom?(roomID)
    }

    func openComments(_ post: SetkaFeedPost) {
        onOpenComments?(post)
    }

    func subscribe(_ roomID: String) {
        Task {
            if clientProxy.roomSummaryForIdentifier(roomID) == nil {
                if case .failure(let error) = await clientProxy.joinRoom(roomID, via: []) {
                    MXLog.error("Setka feed join failed: \(error)")
                    return
                }
            }
            if case .success = await api.subscribeToChannel(roomID: roomID) {
                updatePosts { post in
                    guard post.roomID == roomID else { return post }
                    var copy = post
                    copy.isMember = true
                    copy.subscribed = true
                    return copy
                }
            }
        }
    }

    func toggleLike(_ post: SetkaFeedPost) {
        Task {
            switch await api.toggleFeedPostLike(eventID: post.eventID) {
            case .success(let result):
                updatePosts { item in
                    guard item.eventID == post.eventID else { return item }
                    var copy = item
                    copy.liked = result.liked
                    copy.likeCount = result.likeCount
                    return copy
                }
            case .failure(let error):
                MXLog.error("Setka feed like failed: \(error)")
            }

            if clientProxy.roomSummaryForIdentifier(post.roomID) == nil {
                _ = await clientProxy.joinRoom(post.roomID, via: [])
            }

            if case let .joined(roomProxy) = await clientProxy.roomForIdentifier(post.roomID) {
                _ = await roomProxy.timeline.toggleReaction("❤️", to: .eventID(post.eventID))
            }
        }
    }

    func sharePost(_ post: SetkaFeedPost) {
        onSharePost?(post)
    }

    func recordViewIfNeeded(_ post: SetkaFeedPost) {
        guard recordedViews.insert(post.eventID).inserted else { return }
        Task {
            if case .success(let count) = await api.recordFeedPostView(eventID: post.eventID) {
                updatePosts { item in
                    guard item.eventID == post.eventID else { return item }
                    var copy = item
                    copy.viewCount = count
                    return copy
                }
            }
        }
    }

    // MARK: - Private

    private func loadFeed(reset: Bool, generation: UInt64) async {
        let tab = selectedTab
        guard let mode = tab.mode else { return }
        guard generation == feedLoadGeneration else { return }
        if reset {
            hasReachedEnd = false
            let cached = deduped(Array(feedCache.posts(for: mode).prefix(Self.instantCachedPostsCount)))
            posts = await enrichMembership(cached)
            isLoading = posts.isEmpty
            loadError = nil
            nextBatch = nil
        } else {
            isLoadingMore = true
        }

        let result = await api.getFeed(mode: mode, limit: 20, since: reset ? nil : nextBatch, query: nil)
        // The user may have switched filters meanwhile; that tab owns `posts` now.
        guard selectedTab == tab, generation == feedLoadGeneration else { return }

        switch result {
        case .success(let page):
            let enriched = await enrichMembership(page.posts)
            if reset {
                feedCache.store(enriched, for: mode)
                posts = deduped(mergingFreshPage(enriched, intoShown: posts))
            } else {
                let existing = Set(posts.map(\.eventID))
                posts.append(contentsOf: enriched.filter { !existing.contains($0.eventID) })
            }
            nextBatch = page.nextBatch
            hasReachedEnd = page.nextBatch == nil && !posts.isEmpty
            loadError = nil
            let mediaProvider = mediaProvider
            Task { await SetkaMediaWarmupService.shared.warmFeedPosts(enriched, mediaProvider: mediaProvider) }
            let counted = await hydrateCommentCounts(reset ? posts : enriched)
            guard selectedTab == tab, generation == feedLoadGeneration else { return }
            if reset {
                posts = deduped(counted)
            } else {
                let counts = Dictionary(counted.map { ($0.eventID, $0.commentCount) }) { _, last in last }
                posts = posts.map { post in
                    guard let count = counts[post.eventID], count > post.commentCount else { return post }
                    var copy = post
                    copy.commentCount = count
                    return copy
                }
            }
        case .failure(let error):
            // Keep cached posts on screen when offline; only an empty feed shows the error.
            if reset, posts.isEmpty {
                nextBatch = nil
                loadError = error.localizedDescription
            }
        }

        guard generation == feedLoadGeneration else { return }
        isLoading = false
        isLoadingMore = false
    }

    /// `ForEach` crashes the feed if the server or the cache repeats an event id.
    private func deduped(_ posts: [SetkaFeedPost]) -> [SetkaFeedPost] {
        var seen = Set<String>()
        return posts.filter { seen.insert($0.eventID).inserted }
    }

    /// Keeps the cached posts the user may already be watching in place and appends the rest of the fresh page.
    private func mergingFreshPage(_ fresh: [SetkaFeedPost], intoShown shown: [SetkaFeedPost]) -> [SetkaFeedPost] {
        guard !shown.isEmpty else { return fresh }
        let freshByID = Dictionary(fresh.map { ($0.eventID, $0) }) { first, _ in first }
        let shownIDs = Set(shown.map(\.eventID))
        return shown.map { freshByID[$0.eventID] ?? $0 } + fresh.filter { !shownIDs.contains($0.eventID) }
    }

    private func loadChannels() async {
        isLoading = true
        channelsError = nil
        switch await api.getPublicChannels(limit: 80, since: nil, query: nil) {
        case .success(let page):
            publicChannels = page.channels.sorted { ($0.numJoinedMembers ?? 0) > ($1.numJoinedMembers ?? 0) }
        case .failure(let error):
            channelsError = error.localizedDescription
        }
        isLoading = false
    }

    private func enrichMembership(_ posts: [SetkaFeedPost]) async -> [SetkaFeedPost] {
        posts.map { post in
            var copy = post
            copy.isMember = isSubscribed(to: post)
            return copy
        }
    }

    /// Own channels and server-side subscriptions count too: the room list may not have synced the room yet.
    private func isSubscribed(to post: SetkaFeedPost) -> Bool {
        post.subscribed || post.sender == clientProxy.userID || clientProxy.roomSummaryForIdentifier(post.roomID) != nil
    }

    /// Re-checks when a post comes on screen, as the room list often finishes syncing after the feed loaded.
    func refreshMembershipIfNeeded(_ post: SetkaFeedPost) {
        guard !post.isMember, isSubscribed(to: post) else { return }
        updatePosts { item in
            guard item.roomID == post.roomID else { return item }
            var copy = item
            copy.isMember = true
            return copy
        }
    }

    private func hydrateCommentCounts(_ posts: [SetkaFeedPost]) async -> [SetkaFeedPost] {
        await withTaskGroup(of: (String, Int).self) { group in
            for post in posts where post.commentCount == 0 {
                group.addTask {
                    let count = await self.fetchThreadCount(roomID: post.roomID, eventID: post.eventID) ?? 0
                    return (post.eventID, count)
                }
            }

            var counts: [String: Int] = [:]
            for await (eventID, count) in group where count > 0 {
                counts[eventID] = count
            }

            return posts.map { post in
                guard let count = counts[post.eventID] else { return post }
                var copy = post
                copy.commentCount = max(copy.commentCount, count)
                return copy
            }
        }
    }

    private func fetchThreadCount(roomID: String, eventID: String) async -> Int? {
        let encodedRoom = SetkaContactHelper.encodeMatrixPathSegment(roomID)
        let encodedEvent = SetkaContactHelper.encodeMatrixPathSegment(eventID)
        let path = "/_matrix/client/v3/rooms/\(encodedRoom)/event/\(encodedEvent)"
        switch await clientProxy.executeAuthenticatedRequest(method: "GET", path: path, body: nil, contentType: "application/json") {
        case .success(let data):
            return SetkaFeedPostWire.threadCount(fromEventJSON: data)
        case .failure:
            return nil
        }
    }

    private func updatePosts(_ transform: (SetkaFeedPost) -> SetkaFeedPost) {
        posts = deduped(posts.map(transform))
        searchResults = deduped(searchResults.map(transform))
    }

    private func loadEmojiIndexIfNeeded() async {
        guard !hasLoadedEmojiIndex else { return }
        hasLoadedEmojiIndex = true

        switch await api.getStickerPacks() {
        case .success(let packs):
            var emojiByToken: [String: SetkaSticker] = [:]
            for pack in packs where pack.kind == .emoji {
                for sticker in pack.stickers {
                    emojiByToken[SetkaEmojiHelper.inlineEmojiToken(for: sticker)] = sticker
                }
            }
            knownEmojisByToken = emojiByToken
        case .failure(let error):
            MXLog.error("Setka feed emoji index failed: \(error.localizedDescription)")
        }
    }
}
