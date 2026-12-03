//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Compound
import SwiftUI
import UIKit

struct SetkaFeedView: View {
    @ObservedObject var model: SetkaFeedViewModel
    let mediaProvider: MediaProviderProtocol?
    @StateObject private var feedVideoPlayback = SetkaFeedVideoPlaybackController()
    @Environment(\.compactMediaPlayer) private var compactMediaPlayer
    @Environment(\.isContainingTabSurfaceActive) private var isTabSurfaceActive
    @Environment(\.scenePhase) private var scenePhase
    @State private var isCompactPlayerVisible = false

    @Namespace private var filterSelectionNamespace
    private let filterChipAnimation = Animation.spring(response: 0.42, dampingFraction: 0.82)

    private var feedFilterChromeHeight: CGFloat {
        isCompactPlayerVisible ? 100 : 56
    }

    private var usesTikTokFeedLayout: Bool {
        !model.showSearch && (model.selectedTab == .recommended || model.selectedTab == .subscriptions)
    }

    /// Tab still alive under TabView — stop audio when leaving feed, opening a channel, or backgrounding.
    private var isInlinePlaybackAllowed: Bool {
        isTabSurfaceActive && scenePhase == .active
    }

    var body: some View {
        ZStack(alignment: .top) {
            feedContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            VStack(spacing: 0) {
                filtersAndSearchChrome
                if model.showSearch {
                    searchBar
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        }
        .animation(filterChipAnimation, value: model.showSearch)
        .animation(filterChipAnimation, value: model.selectedTab)
        .modifier(SetkaFeedLegacyTabBarModifier(isDarkSurface: usesTikTokFeedLayout))
        .environment(\.setkaFeedVideoPlayback, feedVideoPlayback)
        .environment(\.setkaFeedInlinePlaybackAllowed, isInlinePlaybackAllowed)
        .task {
            model.appearIfNeeded()
        }
        .onChange(of: usesTikTokFeedLayout) { _, usesTikTok in
            if !usesTikTok {
                feedVideoPlayback.stop()
            }
        }
        .onChange(of: model.selectedTab) { _, _ in
            // Invalidate in-flight play() from the previous filter before the pager rebuilds.
            feedVideoPlayback.stop()
        }
        .onChange(of: isInlinePlaybackAllowed) { _, allowed in
            if !allowed {
                feedVideoPlayback.stop()
            }
        }
        .onDisappear {
            feedVideoPlayback.stop()
        }
        .onReceive(compactMediaPlayerVisibilityPublisher) { isCompactPlayerVisible = $0 }
        .onReceive(NotificationCenter.default.publisher(for: .setkaFeedWillStartVideoPlayback)) { _ in
            compactMediaPlayer?.pauseForExternalPlayback()
        }
    }

    private var compactMediaPlayerVisibilityPublisher: AnyPublisher<Bool, Never> {
        if let compactMediaPlayer {
            return compactMediaPlayer.$isVisible.eraseToAnyPublisher()
        }
        return Just(false).eraseToAnyPublisher()
    }

    @ViewBuilder
    private var feedContent: some View {
        if usesTikTokFeedLayout {
            SetkaFeedTikTokPagerView(model: model,
                                     mediaProvider: mediaProvider,
                                     feedVideoPlayback: feedVideoPlayback)
                .id(model.selectedTab)
        } else {
            ScrollView {
                legacyFeedContent
                    .padding(.top, feedFilterChromeHeight)
                    .frame(maxWidth: .infinity, alignment: .top)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .backportScrollEdgeEffectHidden()
            .background(Color.compound.bgCanvasDefault)
        }
    }

    private var filtersAndSearchChrome: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(SetkaFeedTab.allCases) { tab in
                                feedFilterChip(tab)
                                    .id(tab.id)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                    }
                    .clipShape(Rectangle())
                    .onAppear {
                        DispatchQueue.main.async {
                            proxy.scrollTo(model.selectedTab.id, anchor: .center)
                        }
                    }
                    .onChange(of: model.selectedTab) { _, newValue in
                        withAnimation(filterChipAnimation) {
                            proxy.scrollTo(newValue.id, anchor: .center)
                        }
                    }
                }

                Button {
                    if model.showSearch {
                        model.closeSearch()
                    } else {
                        model.openSearch()
                    }
                } label: {
                    CompoundIcon(model.showSearch ? \.close : \.search, size: .small, relativeTo: .compound.bodySM)
                        .foregroundStyle(usesTikTokFeedLayout ? Color.white.opacity(0.9) : Color.compound.iconSecondary)
                        .frame(width: 36, height: 36)
                        .background { searchButtonBackground }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(UntranslatedL10n.screenHomeFeedSearch)
                .padding(.trailing, 8)
            }

            if let compactMediaPlayer, isCompactPlayerVisible {
                Rectangle()
                    .fill(usesTikTokFeedLayout
                        ? Color.white.opacity(0.22)
                        : Color.compound.borderInteractivePrimary.opacity(0.45))
                    .frame(height: 1)
                    .padding(.horizontal, 10)

                CompactMediaPlayerView(model: compactMediaPlayer, placement: .homeHeader)
            }
        }
        .background {
            feedChromeMaterial
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            if !usesTikTokFeedLayout {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Color.compound.borderInteractiveSecondary.opacity(0.22), lineWidth: 0.5)
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 4)
        .padding(.bottom, 6)
        .background {
            if usesTikTokFeedLayout {
                LinearGradient(colors: [.black.opacity(0.92), .black.opacity(0.55), .clear],
                               startPoint: .top,
                               endPoint: .bottom)
                    .padding(.bottom, -24)
                    .allowsHitTesting(false)
            }
        }
    }

    private func feedFilterChip(_ tab: SetkaFeedTab) -> some View {
        let isActive = model.selectedTab == tab
        let activeTextColor = usesTikTokFeedLayout ? Color.white : Color.compound.textPrimary
        let inactiveTextColor = usesTikTokFeedLayout ? Color.white.opacity(0.72) : Color.compound.textSecondary
        return Button {
            withAnimation(filterChipAnimation) {
                model.selectTab(tab)
            }
        } label: {
            Text(tab.title)
                .font(.compound.bodyMDSemibold)
                .foregroundStyle(isActive ? activeTextColor : inactiveTextColor)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background {
                    if isActive {
                        Capsule()
                            .fill(usesTikTokFeedLayout
                                ? Color.white.opacity(0.18)
                                : Color.compound.bgSubtlePrimary.opacity(0.72))
                            .matchedGeometryEffect(id: "feedFilterSelection", in: filterSelectionNamespace)
                    } else {
                        Capsule()
                            .fill(usesTikTokFeedLayout
                                ? Color.white.opacity(0.08)
                                : Color.compound.bgSubtleSecondary.opacity(0.55))
                    }
                }
                .overlay {
                    if !isActive {
                        Capsule()
                            .strokeBorder(usesTikTokFeedLayout
                                ? Color.white.opacity(0.18)
                                : Color.compound.borderInteractiveSecondary.opacity(0.28), lineWidth: 0.5)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var searchBar: some View {
        TextField(UntranslatedL10n.screenHomeFeedSearchHint, text: $model.searchQuery)
            .textFieldStyle(.plain)
            .font(.compound.bodyMD)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background { searchFieldBackground }
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
            .onChange(of: model.searchQuery) { _, newValue in
                model.updateSearchQuery(newValue)
            }
    }

    @ViewBuilder
    private var feedChromeMaterial: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        if #available(iOS 26, *), !ProcessInfo.isRunningUnitTests {
            shape.fill(.clear).glassEffect(.regular, in: shape)
        } else {
            shape.fill(.ultraThinMaterial)
                .overlay { shape.fill(Color.compound.bgCanvasDefault.opacity(0.22)) }
        }
    }

    @ViewBuilder
    private var searchButtonBackground: some View {
        if #available(iOS 26, *), !ProcessInfo.isRunningUnitTests {
            Circle().fill(.clear).glassEffect(.regular.interactive(), in: Circle())
        } else {
            Circle().fill(.ultraThinMaterial)
        }
    }

    @ViewBuilder
    private var searchFieldBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        if #available(iOS 26, *), !ProcessInfo.isRunningUnitTests {
            shape.fill(.clear).glassEffect(.regular, in: shape)
        } else {
            shape.fill(.ultraThinMaterial)
                .overlay { shape.fill(Color.compound.bgSubtleSecondary.opacity(0.55)) }
        }
    }

    @ViewBuilder
    private var legacyFeedContent: some View {
        if model.showSearch {
            searchResults
        } else {
            switch model.selectedTab {
            case .channels:
                channelsList
            case .recommended, .subscriptions:
                postsList(model.posts, emptyText: model.selectedTab == .subscriptions
                    ? UntranslatedL10n.screenHomeFeedSubscriptionsEmpty
                    : UntranslatedL10n.screenHomeFeedEmpty)
            }
        }
    }

    private var searchResults: some View {
        Group {
            if model.isSearching, model.searchResults.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else if let searchError = model.searchError {
                errorView(searchError)
            } else if model.searchResults.isEmpty {
                emptyView(UntranslatedL10n.screenHomeFeedSearchEmpty)
            } else {
                postsList(model.searchResults, emptyText: UntranslatedL10n.screenHomeFeedSearchEmpty)
            }
        }
    }

    private var channelsList: some View {
        Group {
            if model.isLoading, model.publicChannels.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else if let channelsError = model.channelsError, model.publicChannels.isEmpty {
                errorView(channelsError)
            } else if model.publicChannels.isEmpty {
                emptyView(UntranslatedL10n.screenHomePublicChannelsEmpty)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(model.publicChannels) { channel in
                        Button {
                            model.openChannel(channel.roomID)
                        } label: {
                            HStack(spacing: 12) {
                                LoadableAvatarImage(url: channel.avatarURL.flatMap(URL.init(string:)),
                                                    name: channel.name,
                                                    contentID: channel.roomID,
                                                    avatarSize: .room(on: .chats),
                                                    mediaProvider: mediaProvider)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(channel.name ?? channel.roomID)
                                        .font(.compound.bodyLGSemibold)
                                        .foregroundStyle(Color.compound.textPrimary)
                                        .lineLimit(1)
                                    if let subtitle = channelSubtitle(channel) {
                                        Text(subtitle)
                                            .font(.compound.bodySM)
                                            .foregroundStyle(Color.compound.textSecondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func postsList(_ posts: [SetkaFeedPost], emptyText: String) -> some View {
        Group {
            if model.isLoading, posts.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else if let loadError = model.loadError, posts.isEmpty {
                errorView(loadError)
            } else if posts.isEmpty {
                emptyView(emptyText)
            } else {
                LazyVStack(spacing: 14) {
                    ForEach(posts) { post in
                        SetkaFeedPostCard(post: post,
                                          mediaProvider: mediaProvider,
                                          knownEmojisByToken: model.knownEmojisByToken,
                                          onOpenChannel: { model.openChannel(post.roomID) },
                                          onComments: { model.openComments(post) },
                                          onLike: { model.toggleLike(post) },
                                          onSubscribe: { model.subscribe(post.roomID) },
                                          onShare: { model.sharePost(post) })
                            .onAppear {
                                model.recordViewIfNeeded(post)
                                if post.id == posts.last?.id {
                                    model.loadMore()
                                }
                            }
                    }
                    if model.isLoadingMore {
                        ProgressView()
                            .padding(.vertical, 12)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
    }

    private func emptyView(_ text: String) -> some View {
        Text(text)
            .font(.compound.bodyMD)
            .foregroundStyle(Color.compound.textSecondary)
            .multilineTextAlignment(.center)
            .padding(24)
            .frame(maxWidth: .infinity, minHeight: 160)
    }

    private func errorView(_ text: String) -> some View {
        VStack(spacing: 12) {
            Text(UntranslatedL10n.screenHomeFeedLoadError(text))
                .font(.compound.bodyMD)
                .foregroundStyle(Color.compound.textSecondary)
                .multilineTextAlignment(.center)
            Button(L10n.actionRetry) {
                model.retry()
            }
            .buttonStyle(.compound(.secondary, size: .medium))
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: 160)
    }

    private func channelSubtitle(_ channel: SetkaPublicChannel) -> String? {
        var parts: [String] = []
        if let members = channel.numJoinedMembers {
            parts.append(UntranslatedL10n.screenHomePublicChannelsMembers(members))
        }
        if let topic = SetkaChannelConfig.displayTopic(channel.topic) {
            parts.append(topic)
        }
        return parts.isEmpty ? channel.canonicalAlias : parts.joined(separator: " · ")
    }
}

/// Pre-iOS 26 the default tab bar material reads as a grey slab over the full-bleed black pager.
private struct SetkaFeedLegacyTabBarModifier: ViewModifier {
    let isDarkSurface: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content
        } else if isDarkSurface {
            content
                .toolbarBackground(Color.black, for: .tabBar)
                .toolbarBackground(.visible, for: .tabBar)
                .toolbarColorScheme(.dark, for: .tabBar)
        } else {
            content
        }
    }
}

private struct SetkaFeedPostCard: View {
    let post: SetkaFeedPost
    let mediaProvider: MediaProviderProtocol?
    let knownEmojisByToken: [String: SetkaSticker]
    let onOpenChannel: () -> Void
    let onComments: () -> Void
    let onLike: () -> Void
    let onSubscribe: () -> Void
    let onShare: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: onOpenChannel) {
                HStack(alignment: .top, spacing: 10) {
                    LoadableAvatarImage(url: post.channelAvatar.flatMap(URL.init(string:)),
                                        name: post.channelName,
                                        contentID: post.roomID,
                                        avatarSize: .user(on: .chats),
                                        mediaProvider: mediaProvider)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(post.channelName ?? post.roomID)
                            .font(.compound.bodyMDSemibold)
                            .foregroundStyle(Color.compound.textPrimary)
                            .lineLimit(1)
                        HStack(spacing: 6) {
                            if let categoryLabel = post.categoryLabel {
                                Text(categoryLabel)
                                    .font(.compound.bodyXS)
                                    .foregroundStyle(Color.compound.textSecondary)
                                    .lineLimit(1)
                            }
                            if post.categoryLabel != nil {
                                Text("·")
                                    .foregroundStyle(Color.compound.textSecondary)
                            }
                            Text(post.formattedTimestamp)
                                .font(.compound.bodyXS)
                                .foregroundStyle(Color.compound.textSecondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(.plain)

            SetkaFeedPostMediaView(post: post, mediaProvider: mediaProvider)

            if shouldShowBody {
                feedBody
            }

            HStack(spacing: 16) {
                SetkaFeedLikeHeartButton(isLiked: post.liked,
                                         label: post.likeCount > 0 ? "\(post.likeCount)" : UntranslatedL10n.screenHomeFeedLike,
                                         action: onLike,
                                         foregroundColor: .compound.textSecondary,
                                         likedColor: .red,
                                         iconSize: 18,
                                         font: .compound.bodySMSemibold)

                Button(action: onComments) {
                    Label {
                        Text(post.commentsButtonLabel)
                    } icon: {
                        CompoundIcon(\.threads, size: .xSmall, relativeTo: .compound.bodySM)
                    }
                    .font(.compound.bodySMSemibold)
                    .foregroundStyle(Color.compound.textSecondary)
                }
                .buttonStyle(.plain)

                Button(action: onShare) {
                    Label(L10n.actionShare, icon: \.share)
                        .font(.compound.bodySMSemibold)
                        .foregroundStyle(Color.compound.textSecondary)
                }
                .buttonStyle(.plain)

                if post.viewCount > 0 {
                    Label("\(post.viewCount)", icon: \.visibilityOn)
                        .font(.compound.bodySM)
                        .foregroundStyle(Color.compound.textSecondary)
                        .labelStyle(.titleAndIcon)
                }

                Spacer(minLength: 0)

                if !post.isMember {
                    Button(UntranslatedL10n.screenHomeFeedJoin, action: onSubscribe)
                        .font(.compound.bodySMSemibold)
                        .foregroundStyle(Color.compound.textOnSolidPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.compound.bgActionPrimaryRest, in: Capsule())
                }
            }
        }
        .padding(14)
        .background(Color.compound.bgSubtleSecondary.opacity(0.55), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.compound.borderInteractiveSecondary.opacity(0.18), lineWidth: 0.5)
        }
    }

    @ViewBuilder
    private var feedBody: some View {
        let bodyText = post.displayBody
        if SetkaCustomEmojiBodyView.canRenderCustomEmoji(htmlBody: nil,
                                                         plainBody: bodyText,
                                                         knownEmojisByToken: knownEmojisByToken) {
            SetkaCustomEmojiBodyView(htmlBody: "",
                                     plainBody: bodyText,
                                     mediaProvider: mediaProvider,
                                     knownEmojisByToken: knownEmojisByToken,
                                     textFont: .compound.bodyMD,
                                     emojiSize: 20)
        } else {
            SetkaFeedFormattedBodyWithLinkPopup(text: bodyText, style: .list)
        }
    }

    private var shouldShowBody: Bool {
        guard !post.body.isEmpty else { return false }
        if post.isVideoNote {
            return true
        }
        if post.mediaMXC != nil, post.msgtype == "m.image" || post.msgtype == "m.video" {
            // Hide raw filenames for regular videos; keep captions / non-filename bodies.
            return post.body != post.mediaMXC && !post.body.lowercased().hasSuffix(".mp4")
        }
        if post.msgtype == "m.sticker" {
            return false
        }
        if post.msgtype == "m.audio" || post.msgtype == "m.file" {
            return post.body != post.mediaMXC
        }
        return true
    }
}

private enum SetkaFeedLayout {
    static var maxMediaWidth: CGFloat {
        UIScreen.main.bounds.width - 60
    }
}

private struct SetkaFeedPostMediaView: View {
    @Environment(\.setkaFeedVideoPlayback) private var feedVideoPlayback

    let post: SetkaFeedPost
    let mediaProvider: MediaProviderProtocol?

    var body: some View {
        if let mediaURL = post.mediaMXC.flatMap(URL.init(string:)) {
            switch post.msgtype {
            case "m.sticker":
                LoadableImage(url: mediaURL, mediaProvider: mediaProvider) {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.compound.bgSubtlePrimary)
                        .frame(width: 168, height: 168)
                }
                .frame(width: 168, height: 168)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            case "m.video":
                if let feedVideoPlayback, let mediaSource = try? MediaSourceProxy(url: mediaURL, mimeType: "video/mp4") {
                    SetkaFeedVideoMediaView(post: post,
                                            mediaSource: mediaSource,
                                            mediaProvider: mediaProvider,
                                            playbackController: feedVideoPlayback)
                }
            case "m.file" where SetkaTimelineHelper.isVideoFile(filename: post.body, mimeType: nil):
                if let feedVideoPlayback, let mediaSource = try? MediaSourceProxy(url: mediaURL, mimeType: "video/mp4") {
                    SetkaFeedVideoMediaView(post: post,
                                            mediaSource: mediaSource,
                                            mediaProvider: mediaProvider,
                                            playbackController: feedVideoPlayback)
                }
            case "m.audio", "m.file":
                HStack(spacing: 10) {
                    Image(systemName: post.msgtype == "m.audio" ? "waveform" : "doc.fill")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(Color.compound.iconSecondary)
                        .frame(width: 28)
                    Text(post.body.isEmpty ? mediaFallbackTitle : SetkaTimelineHelper.displayBodyIfVideoNoteFilename(post.body))
                        .font(.compound.bodyMD)
                        .foregroundStyle(Color.compound.textPrimary)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.compound.bgSubtlePrimary.opacity(0.65), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            default:
                SetkaFeedPhotoMediaView(url: mediaURL, mediaProvider: mediaProvider)
            }
        }
    }

    private var mediaFallbackTitle: String {
        post.msgtype == "m.audio" ? L10n.commonAudio : L10n.commonFile
    }
}

private struct SetkaFeedPhotoMediaView: View {
    let url: URL
    let mediaProvider: MediaProviderProtocol?

    var body: some View {
        LoadableImage(url: url, mediaProvider: mediaProvider) { view in
            AnyView(view.aspectRatio(contentMode: .fit))
        } placeholder: {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.compound.bgSubtlePrimary)
                .frame(width: SetkaFeedLayout.maxMediaWidth, height: 180)
        }
        .frame(maxWidth: SetkaFeedLayout.maxMediaWidth)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct SetkaFeedVideoChrome: ViewModifier {
    let isVideoNote: Bool

    func body(content: Content) -> some View {
        if isVideoNote {
            content
                .frame(width: 220, height: 220)
                .clipShape(Circle())
        } else {
            content
                .frame(maxWidth: SetkaFeedLayout.maxMediaWidth)
                .frame(minHeight: 180, maxHeight: 360)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}

private struct SetkaFeedVideoPlaceholder: View {
    let isVideoNote: Bool

    var body: some View {
        if isVideoNote {
            Circle()
                .fill(Color.compound.bgSubtlePrimary)
                .frame(width: 220, height: 220)
        } else {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.compound.bgSubtlePrimary)
                .frame(width: SetkaFeedLayout.maxMediaWidth, height: 200)
        }
    }
}

private struct SetkaFeedVideoMediaView: View {
    let post: SetkaFeedPost
    let mediaSource: MediaSourceProxy
    let mediaProvider: MediaProviderProtocol?
    @ObservedObject var playbackController: SetkaFeedVideoPlaybackController
    @Environment(\.setkaFeedInlinePlaybackAllowed) private var isInlinePlaybackAllowed

    private var isPlaying: Bool {
        isInlinePlaybackAllowed
            && playbackController.activePostID == post.eventID
            && !playbackController.isPlaybackPaused
    }

    private var isActiveForPost: Bool {
        isInlinePlaybackAllowed && playbackController.activePostID == post.eventID
    }

    private var isLoading: Bool {
        playbackController.loadingPostID == post.eventID
    }

    var body: some View {
        ZStack {
            if isActiveForPost, let player = playbackController.activePlayer {
                SetkaFeedInlineVideoPlayerView(player: player)
                    .modifier(SetkaFeedVideoChrome(isVideoNote: post.isVideoNote))
            } else if let thumbnail = playbackController.thumbnail(for: post.eventID) {
                Image(uiImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: post.isVideoNote ? .fill : .fit)
                    .modifier(SetkaFeedVideoChrome(isVideoNote: post.isVideoNote))
            } else {
                SetkaFeedVideoPlaceholder(isVideoNote: post.isVideoNote)
            }

            if post.isVideoNote {
                if isLoading, !isPlaying {
                    ProgressView()
                }
            } else if !isPlaying {
                Button {
                    guard isInlinePlaybackAllowed, let mediaProvider else { return }
                    if isActiveForPost {
                        playbackController.togglePauseResume()
                        return
                    }
                    Task {
                        await playbackController.play(postID: post.eventID,
                                                      mediaSource: mediaSource,
                                                      filename: post.mediaFilename,
                                                      mediaProvider: mediaProvider,
                                                      loop: false)
                    }
                } label: {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 48))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Color.white, Color.black.opacity(0.25))
                }
                .buttonStyle(.plain)
                .disabled(isLoading || mediaProvider == nil || !isInlinePlaybackAllowed)

                if isLoading {
                    ProgressView()
                }
            }
        }
        .frame(maxWidth: post.isVideoNote ? 220 : SetkaFeedLayout.maxMediaWidth, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture {
            guard isActiveForPost else { return }
            playbackController.togglePauseResume()
        }
        .onAppear {
            guard let mediaProvider else { return }
            playbackController.loadThumbnailIfNeeded(postID: post.eventID,
                                                     mediaSource: mediaSource,
                                                     filename: post.mediaFilename,
                                                     mediaProvider: mediaProvider)
            guard post.isVideoNote, isInlinePlaybackAllowed else { return }
            Task {
                await playbackController.play(postID: post.eventID,
                                              mediaSource: mediaSource,
                                              filename: post.mediaFilename,
                                              mediaProvider: mediaProvider,
                                              loop: true)
            }
        }
        .onDisappear {
            playbackController.stopIfPlaying(postID: post.eventID)
        }
    }
}

private extension SetkaFeedPost {
    var formattedTimestamp: String {
        let seconds = createdAt > 9_999_999_999 ? TimeInterval(createdAt) / 1000 : TimeInterval(createdAt)
        return Date(timeIntervalSince1970: seconds).formattedMinimal()
    }
}

private extension SetkaFeedTab {
    var title: String {
        switch self {
        case .recommended: UntranslatedL10n.screenHomeFeedTabRecommended
        case .subscriptions: UntranslatedL10n.screenHomeFeedTabSubscriptions
        case .channels: UntranslatedL10n.screenHomeFeedTabChannels
        }
    }
}
