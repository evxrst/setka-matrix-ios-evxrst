//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import AVFoundation
import Compound
import SwiftUI
import UIKit

struct SetkaFeedTikTokPagerView: View {
    @ObservedObject var model: SetkaFeedViewModel
    let mediaProvider: MediaProviderProtocol?
    @ObservedObject var feedVideoPlayback: SetkaFeedVideoPlaybackController
    @Environment(\.compactMediaPlayer) private var compactMediaPlayer

    @State private var visiblePostID: String?

    var body: some View {
        // Full-bleed pager: when the scroll view sat inside the safe area it still auto-inset under the bars,
        // so the paging step (bounds) and page height diverged on iOS 18 and pages drifted.
        // The insets come from an outer reader: one that ignores the safe area always reports zero insets.
        GeometryReader { container in
            let safeAreaInsets = container.safeAreaInsets
            GeometryReader { geometry in
                let pageSize = CGSize(width: geometry.size.width, height: geometry.size.height)
                pager(pageSize: pageSize, safeAreaInsets: safeAreaInsets)
            }
            .ignoresSafeArea()
        }
        .clipped()
        .onAppear {
            scheduleVisiblePostSync()
        }
        .onChange(of: model.selectedTab) { _, _ in
            visiblePostID = nil
            feedVideoPlayback.stop()
            scheduleVisiblePostSync()
        }
        .onChange(of: model.posts.map(\.eventID)) { _, _ in
            // Setting scrollPosition in the same turn as the posts update crashes SwiftUI.
            scheduleVisiblePostSync()
        }
        .onChange(of: visiblePostID) { _, newID in
            guard let newID, let post = model.posts.first(where: { $0.eventID == newID }) else { return }
            model.recordViewIfNeeded(post)
            model.refreshMembershipIfNeeded(post)
            pauseCompactPlayerIfNeeded(for: post)
        }
    }

    private func pager(pageSize: CGSize, safeAreaInsets: EdgeInsets) -> some View {
        Group {
            if model.isLoading, model.posts.isEmpty {
                ProgressView()
                    .tint(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let loadError = model.loadError, model.posts.isEmpty {
                tikTokEmptyState(message: UntranslatedL10n.screenHomeFeedLoadError(loadError)) {
                    model.retry()
                }
            } else if model.posts.isEmpty {
                tikTokEmptyState(message: model.selectedTab == .subscriptions
                    ? UntranslatedL10n.screenHomeFeedSubscriptionsEmpty
                    : UntranslatedL10n.screenHomeFeedEmpty)
            } else {
                ScrollView(.vertical) {
                    LazyVStack(spacing: 0) {
                        ForEach(model.posts) { post in
                            SetkaFeedTikTokPageView(post: post,
                                                    pageSize: pageSize,
                                                    bottomInset: safeAreaInsets.bottom,
                                                    isActive: visiblePostID == post.eventID,
                                                    mediaProvider: mediaProvider,
                                                    knownEmojisByToken: model.knownEmojisByToken,
                                                    playbackController: feedVideoPlayback,
                                                    onOpenChannel: { model.openChannel(post.roomID) },
                                                    onComments: { model.openComments(post) },
                                                    onLike: { model.toggleLike(post) },
                                                    onSubscribe: { model.subscribe(post.roomID) },
                                                    onShare: { model.sharePost(post) })
                                .frame(width: pageSize.width, height: pageSize.height)
                                .id(post.eventID)
                                .onAppear {
                                    if post.eventID == model.posts.last?.eventID {
                                        model.loadMore()
                                    }
                                }
                        }

                        if model.hasReachedEnd {
                            SetkaFeedTikTokEndPage(tab: model.selectedTab,
                                                   bottomInset: safeAreaInsets.bottom,
                                                   onRefresh: { model.retry() },
                                                   onFindChannels: { model.selectTab(.channels) })
                                .frame(width: pageSize.width, height: pageSize.height)
                                .id(Self.endPageID)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $visiblePostID)
                .onScrollPhaseChange { _, phase in
                    SetkaScrollMotion.setScrolling(phase != .idle)
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled(false)
                .backportScrollEdgeEffectHidden()
                .frame(width: pageSize.width, height: pageSize.height)
                .clipped()
                // Overlay, not a stack row: an extra row breaks the page grid by its height.
                .overlay(alignment: .bottom) {
                    if model.isLoadingMore, visiblePostID == model.posts.last?.eventID {
                        ProgressView()
                            .tint(.white)
                            .padding(.bottom, safeAreaInsets.bottom + 40)
                    }
                }
            }
        }
        .frame(width: pageSize.width, height: pageSize.height)
        .background(Color.black)
        .overlay(alignment: .bottom) {
            SetkaFeedTikTokTabBarScrim(safeAreaBottom: safeAreaInsets.bottom)
        }
    }

    private static let endPageID = "setka-feed-end"

    private func scheduleVisiblePostSync() {
        Task { @MainActor in
            syncVisiblePostIfNeeded()
        }
    }

    private func syncVisiblePostIfNeeded() {
        if visiblePostID == Self.endPageID, model.hasReachedEnd {
            return
        }
        if let visiblePostID,
           model.posts.contains(where: { $0.eventID == visiblePostID }) {
            if let post = model.posts.first(where: { $0.eventID == visiblePostID }) {
                model.recordViewIfNeeded(post)
                pauseCompactPlayerIfNeeded(for: post)
            }
            return
        }
        visiblePostID = model.posts.first?.eventID
        if let visiblePostID, let post = model.posts.first(where: { $0.eventID == visiblePostID }) {
            model.recordViewIfNeeded(post)
            pauseCompactPlayerIfNeeded(for: post)
        }
    }

    private func pauseCompactPlayerIfNeeded(for post: SetkaFeedPost) {
        guard post.stopsCompactAudioPlayback else { return }
        compactMediaPlayer?.pauseForExternalPlayback()
    }

    private func tikTokEmptyState(message: String, retry: (() -> Void)? = nil) -> some View {
        VStack(spacing: 16) {
            Text(message)
                .font(.compound.bodyMD)
                .foregroundStyle(Color.white.opacity(0.72))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            if let retry {
                Button(L10n.actionRetry, action: retry)
                    .buttonStyle(.compound(.secondary, size: .medium))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }
}

// MARK: - Page

private struct SetkaFeedTikTokPageView: View {
    @Environment(\.setkaCustomization) private var setkaCustomization
    @Environment(\.setkaFeedInlinePlaybackAllowed) private var isInlinePlaybackAllowed
    @Environment(\.openURL) private var openURL

    let post: SetkaFeedPost
    let pageSize: CGSize
    /// Height covered by the tab bar / home indicator at the bottom of the full-bleed page.
    let bottomInset: CGFloat
    let isActive: Bool
    let mediaProvider: MediaProviderProtocol?
    let knownEmojisByToken: [String: SetkaSticker]
    @ObservedObject var playbackController: SetkaFeedVideoPlaybackController
    let onOpenChannel: () -> Void
    let onComments: () -> Void
    let onLike: () -> Void
    let onSubscribe: () -> Void
    let onShare: () -> Void

    @State private var pendingLink: SetkaFeedLinkActivation?
    @State private var showPlaybackSettings = false
    @State private var clearScreen = false

    /// Page is on-screen and the feed surface is visible (tab selected, not covered, app active).
    private var shouldPlay: Bool {
        isActive && isInlinePlaybackAllowed
    }

    private var showsPlaybackScrubber: Bool {
        shouldPlay && (post.isVideoNote || (post.msgtype == "m.video" && post.mediaMXC != nil && !post.isVideoNote))
    }

    var body: some View {
        ZStack {
            pageBackground

            if post.isVideoNote {
                SetkaFeedTikTokVideoNoteView(post: post,
                                             pageSize: pageSize,
                                             isActive: shouldPlay,
                                             mediaProvider: mediaProvider,
                                             playbackController: playbackController)
            } else if post.isTikTokVisualMedia {
                SetkaFeedTikTokVisualMediaView(post: post,
                                               pageSize: pageSize,
                                               isActive: shouldPlay,
                                               mediaProvider: mediaProvider,
                                               playbackController: playbackController)
            } else {
                SetkaFeedTikTokTextContentView(post: post,
                                               pageWidth: pageSize.width,
                                               knownEmojisByToken: knownEmojisByToken,
                                               mediaProvider: mediaProvider,
                                               pendingLink: $pendingLink)
            }

            if !clearScreen {
                SetkaFeedTikTokBottomGradient()

                VStack {
                    Spacer()
                    HStack(alignment: .bottom, spacing: 12) {
                        SetkaFeedTikTokCaptionColumn(post: post,
                                                     onOpenChannel: onOpenChannel,
                                                     pendingLink: $pendingLink)
                        SetkaFeedTikTokActionRail(post: post,
                                                  mediaProvider: mediaProvider,
                                                  onOpenChannel: onOpenChannel,
                                                  onLike: onLike,
                                                  onComments: onComments,
                                                  onShare: onShare,
                                                  onSubscribe: onSubscribe)
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, bottomInset + 28)
                }
                .frame(width: pageSize.width)
                .transition(.opacity)
            }

            if showsPlaybackScrubber {
                VStack {
                    Spacer()
                    SetkaFeedPlaybackScrubber(progress: playbackController.progress,
                                              accentColor: setkaCustomization.accentColor ?? Color.compound.textActionAccent) { value in
                        playbackController.seek(to: value)
                    }
                    .padding(.bottom, bottomInset + 4)
                }
                .allowsHitTesting(true)
            }
        }
        .frame(width: pageSize.width, height: pageSize.height)
        .clipped()
        .contentShape(Rectangle())
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in
            showPlaybackSettings = true
        })
        .overlay {
            if let pendingLink {
                GeometryReader { geo in
                    let container = geo.frame(in: .global)
                    ZStack {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { self.pendingLink = nil }

                        SetkaFeedLinkOpenPopup(url: pendingLink.url,
                                               anchorGlobal: pendingLink.anchorGlobal,
                                               containerGlobal: container) {
                            openURL(pendingLink.url)
                            self.pendingLink = nil
                        }
                    }
                }
            }
        }
        .animation(.easeOut(duration: 0.15), value: pendingLink?.url)
        .animation(.easeInOut(duration: 0.2), value: clearScreen)
        .onChange(of: post.eventID) { _, _ in
            pendingLink = nil
            clearScreen = false
        }
        .onChange(of: isActive) { _, active in
            if !active {
                pendingLink = nil
                clearScreen = false
            }
        }
        .sheet(isPresented: $showPlaybackSettings) {
            SetkaFeedPlaybackSettingsSheet(kind: post.playbackSettingsKind,
                                           playbackController: playbackController,
                                           clearScreen: $clearScreen)
        }
        .task(id: shouldPlay) {
            if shouldPlay {
                await startActivePlaybackIfNeeded()
            } else {
                playbackController.stopIfPlaying(postID: post.eventID)
            }
        }
    }

    @ViewBuilder
    private var pageBackground: some View {
        if post.isVideoNote || (post.isTikTokVisualMedia && post.msgtype != "m.sticker") {
            // Media page draws its own blurred content backdrop.
            Color.clear
        } else if post.msgtype == "m.sticker" {
            Color.black
        } else {
            SetkaFeedTikTokTextBackground(postID: post.eventID, accentColor: setkaCustomization.accentColor)
        }
    }

    private func startActivePlaybackIfNeeded() async {
        guard !post.isVideoNote,
              post.msgtype == "m.video",
              post.mediaMXC != nil,
              let mediaURL = post.mediaMXC.flatMap(URL.init(string:)),
              let mediaSource = try? MediaSourceProxy(url: mediaURL, mimeType: "video/mp4"),
              let mediaProvider else {
            return
        }

        playbackController.loadThumbnailIfNeeded(postID: post.eventID,
                                                 mediaSource: mediaSource,
                                                 filename: post.mediaFilename,
                                                 mediaProvider: mediaProvider)
        await playbackController.play(postID: post.eventID,
                                      mediaSource: mediaSource,
                                      filename: post.mediaFilename,
                                      mediaProvider: mediaProvider,
                                      loop: true)
    }
}

// MARK: - Visual media

private struct SetkaFeedTikTokVisualMediaView: View {
    let post: SetkaFeedPost
    let pageSize: CGSize
    let isActive: Bool
    let mediaProvider: MediaProviderProtocol?
    @ObservedObject var playbackController: SetkaFeedVideoPlaybackController

    var body: some View {
        ZStack {
            switch post.msgtype {
            case "m.sticker":
                Color.black
                tikTokSticker
            case "m.video":
                tikTokVideo
            default:
                tikTokPhoto
            }
        }
        .frame(width: pageSize.width, height: pageSize.height)
    }

    @ViewBuilder
    private var tikTokVideo: some View {
        let hasLivePlayer = isActive
            && playbackController.activePlayer != nil
            && playbackController.activePostID == post.eventID

        ZStack {
            SetkaFeedBlurredMediaBackdrop {
                if hasLivePlayer, let player = playbackController.activePlayer {
                    SetkaFeedInlineVideoPlayerView(player: player, videoGravity: .resizeAspectFill)
                } else if let thumbnail = playbackController.thumbnail(for: post.eventID) {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                } else {
                    Color.black
                }
            }

            Group {
                if hasLivePlayer, let player = playbackController.activePlayer {
                    SetkaFeedInlineVideoPlayerView(player: player, videoGravity: .resizeAspect)
                } else if let thumbnail = playbackController.thumbnail(for: post.eventID) {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                } else {
                    ProgressView()
                        .tint(.white)
                }
            }
            .frame(maxWidth: pageSize.width, maxHeight: pageSize.height)

            if hasLivePlayer, playbackController.isPlaybackPaused {
                Image(systemName: "play.fill")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.92))
                    .shadow(color: .black.opacity(0.35), radius: 4, x: 0, y: 2)
            }
        }
        .frame(maxWidth: pageSize.width, maxHeight: pageSize.height)
        .contentShape(Rectangle())
        .onTapGesture {
            guard isActive, playbackController.activePostID == post.eventID else { return }
            playbackController.togglePauseResume()
        }
    }

    @ViewBuilder
    private var tikTokPhoto: some View {
        if let mediaURL = post.mediaMXC.flatMap(URL.init(string:)) {
            ZStack {
                SetkaFeedBlurredMediaBackdrop {
                    LoadableImage(url: mediaURL, mediaProvider: mediaProvider) { view in
                        AnyView(GeometryReader { geo in
                            view
                                .aspectRatio(contentMode: .fill)
                                .frame(width: geo.size.width, height: geo.size.height)
                                .clipped()
                        })
                    } placeholder: {
                        Color.compound.bgSubtlePrimary
                    }
                }

                LoadableImage(url: mediaURL, mediaProvider: mediaProvider) { view in
                    AnyView(view.aspectRatio(contentMode: .fit))
                } placeholder: {
                    ProgressView().tint(.white)
                }
                .frame(maxWidth: pageSize.width, maxHeight: pageSize.height)
            }
        }
    }

    @ViewBuilder
    private var tikTokSticker: some View {
        if let mediaURL = post.mediaMXC.flatMap(URL.init(string:)) {
            LoadableImage(url: mediaURL, mediaProvider: mediaProvider) { view in
                AnyView(view.aspectRatio(contentMode: .fit))
            } placeholder: {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white.opacity(0.08))
                    .frame(width: 220, height: 220)
            }
            .frame(maxWidth: pageSize.width, maxHeight: pageSize.height)
        }
    }
}

/// Soft blurred fill of the same media + theme-tinted scrim (light → white, dark → black).
private struct SetkaFeedBlurredMediaBackdrop<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @ViewBuilder var content: () -> Content

    private var scrimOpacity: Double {
        colorScheme == .dark ? 0.36 : 0.28
    }

    var body: some View {
        ZStack {
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .blur(radius: 6)

            (colorScheme == .dark ? Color.black : Color.white)
                .opacity(scrimOpacity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .allowsHitTesting(false)
    }
}

// MARK: - Text / non-visual posts

private struct SetkaFeedTikTokTextContentView: View {
    let post: SetkaFeedPost
    let pageWidth: CGFloat
    let knownEmojisByToken: [String: SetkaSticker]
    let mediaProvider: MediaProviderProtocol?
    @Binding var pendingLink: SetkaFeedLinkActivation?

    var body: some View {
        VStack(spacing: 14) {
            if post.msgtype == "m.audio" || post.msgtype == "m.file" {
                SetkaFeedTikTokAttachmentBubble(post: post)
            }

            VStack(alignment: .leading, spacing: 8) {
                if !post.channelDisplayName.isEmpty {
                    Text(post.channelDisplayName)
                        .font(.compound.bodySMSemibold)
                        .foregroundStyle(Color.compound.textPrimary)
                }

                if shouldShowBubbleBody {
                    SetkaFeedTikTokBubbleBody(post: post,
                                              knownEmojisByToken: knownEmojisByToken,
                                              mediaProvider: mediaProvider,
                                              pendingLink: $pendingLink)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Color.compound._bgBubbleIncoming, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.white.opacity(0.08), lineWidth: 0.5)
            }
            .frame(maxWidth: min(pageWidth - 56, 340), alignment: .leading)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var shouldShowBubbleBody: Bool {
        guard !post.body.isEmpty else { return post.msgtype != "m.audio" && post.msgtype != "m.file" }
        if post.isVideoNote {
            return true
        }
        if post.msgtype == "m.audio" || post.msgtype == "m.file" {
            return post.body != post.mediaMXC
        }
        if post.msgtype == "m.video" || post.msgtype == "m.image" {
            return post.body != post.mediaMXC && !post.body.lowercased().hasSuffix(".mp4")
        }
        return true
    }
}

private struct SetkaFeedTikTokAttachmentBubble: View {
    let post: SetkaFeedPost

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: post.msgtype == "m.audio" ? "waveform" : "doc.fill")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(Color.compound.iconSecondary)
            Text(post.body.isEmpty ? attachmentTitle : SetkaTimelineHelper.displayBodyIfVideoNoteFilename(post.body))
                .font(.compound.bodyMDSemibold)
                .foregroundStyle(Color.compound.textPrimary)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color.compound.bgSubtlePrimary.opacity(0.65), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var attachmentTitle: String {
        post.msgtype == "m.audio" ? L10n.commonAudio : L10n.commonFile
    }
}

private struct SetkaFeedTikTokBubbleBody: View {
    let post: SetkaFeedPost
    let knownEmojisByToken: [String: SetkaSticker]
    let mediaProvider: MediaProviderProtocol?
    @Binding var pendingLink: SetkaFeedLinkActivation?

    var body: some View {
        let bodyText = post.displayBody
        if SetkaCustomEmojiBodyView.canRenderCustomEmoji(htmlBody: nil,
                                                         plainBody: bodyText,
                                                         knownEmojisByToken: knownEmojisByToken) {
            SetkaCustomEmojiBodyView(htmlBody: "",
                                     plainBody: bodyText,
                                     mediaProvider: mediaProvider,
                                     knownEmojisByToken: knownEmojisByToken,
                                     textFont: .compound.bodyLG,
                                     textColor: .compound.textPrimary,
                                     emojiSize: 22)
        } else {
            SetkaFeedFormattedBodyText(text: bodyText, style: .bubble, pendingLink: $pendingLink)
        }
    }
}

private struct SetkaFeedTikTokTextBackground: View {
    let postID: String
    let accentColor: Color?

    var body: some View {
        LinearGradient(colors: gradientColors,
                       startPoint: .topLeading,
                       endPoint: .bottomTrailing)
            .overlay {
                RadialGradient(colors: [(accentColor ?? .red).opacity(0.28), .clear],
                               center: UnitPoint(x: 0.5 + backgroundOffset.x / 280,
                                                 y: 0.45 + backgroundOffset.y / 400),
                               startRadius: 12,
                               endRadius: 220)
            }
            .overlay {
                Color.black.opacity(0.28)
            }
    }

    private var gradientColors: [Color] {
        let base = accentColor ?? Color.compound.textActionAccent
        let hash = UInt(bitPattern: postID.hashValue)
        let secondaryHue = Double(hash % 360) / 360.0
        let secondary = Color(hue: secondaryHue, saturation: 0.45, brightness: 0.28)
        return [secondary.opacity(0.95), base.opacity(0.35), Color.black.opacity(0.92)]
    }

    private var backgroundOffset: CGPoint {
        let hash = UInt(bitPattern: postID.hashValue)
        let x = CGFloat(hash % 120) - 60
        let y = CGFloat((hash / 120) % 120) - 80
        return CGPoint(x: x, y: y)
    }
}

private struct SetkaFeedTikTokTabBarScrim: View {
    let safeAreaBottom: CGFloat

    var body: some View {
        VStack {
            Spacer()
            LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .black.opacity(0.12), location: 0.35),
                .init(color: .black.opacity(0.55), location: 0.72),
                .init(color: .black.opacity(0.88), location: 1)
            ], startPoint: .top, endPoint: .bottom)
                .frame(height: max(safeAreaBottom + 96, 120))
        }
        .allowsHitTesting(false)
    }
}

private struct SetkaFeedTikTokVideoNoteView: View {
    let post: SetkaFeedPost
    let pageSize: CGSize
    let isActive: Bool
    let mediaProvider: MediaProviderProtocol?
    @ObservedObject var playbackController: SetkaFeedVideoPlaybackController

    @State private var isExpanded = false

    private var hasLivePlayer: Bool {
        isActive
            && isExpanded
            && playbackController.activePlayer != nil
            && playbackController.activePostID == post.eventID
    }

    var body: some View {
        ZStack {
            SetkaFeedBlurredMediaBackdrop {
                if hasLivePlayer, let player = playbackController.activePlayer {
                    SetkaFeedInlineVideoPlayerView(player: player, videoGravity: .resizeAspectFill)
                } else if let thumbnail = playbackController.thumbnail(for: post.eventID) {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                } else {
                    Color.black
                }
            }

            Group {
                if hasLivePlayer, let player = playbackController.activePlayer {
                    SetkaFeedInlineVideoPlayerView(player: player, videoGravity: .resizeAspectFill)
                        .setkaFeedVideoNoteCircleFixedSize()
                } else if playbackController.loadingPostID == post.eventID {
                    Circle()
                        .fill(Color.white.opacity(0.08))
                        .setkaFeedVideoNoteCircleFixedSize()
                        .overlay {
                            ProgressView().tint(.white)
                        }
                } else if let thumbnail = playbackController.thumbnail(for: post.eventID) {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .setkaFeedVideoNoteCircleFixedSize()
                } else {
                    Circle()
                        .fill(Color.white.opacity(0.08))
                        .frame(width: SetkaVideoNoteCircleStyle.feedExpandedDiameter,
                               height: SetkaVideoNoteCircleStyle.feedExpandedDiameter)
                        .overlay {
                            ProgressView().tint(.white)
                        }
                }
            }

            if !isActive || playbackController.isPlaybackPaused {
                Image(systemName: "play.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.92))
                    .shadow(color: .black.opacity(0.35), radius: 4, x: 0, y: 2)
            }
        }
        .frame(width: pageSize.width, height: pageSize.height)
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture {
            guard isActive else { return }
            if isExpanded {
                if playbackController.activePostID == post.eventID {
                    playbackController.togglePauseResume()
                } else {
                    startPlayback()
                }
            } else {
                isExpanded = true
                startPlayback()
            }
        }
        .onChange(of: isActive) { _, active in
            if !active {
                isExpanded = false
                playbackController.stopIfPlaying(postID: post.eventID)
                playbackController.cancelThumbnailLoad(postID: post.eventID)
            } else {
                loadThumbnailIfNeeded()
                isExpanded = true
                startPlayback()
            }
        }
        .onAppear {
            loadThumbnailIfNeeded()
            guard isActive else { return }
            isExpanded = true
            startPlayback()
        }
    }

    private func loadThumbnailIfNeeded() {
        guard let mediaURL = post.mediaMXC.flatMap(URL.init(string:)),
              let mediaSource = try? MediaSourceProxy(url: mediaURL, mimeType: "video/mp4"),
              let mediaProvider else { return }
        playbackController.loadThumbnailIfNeeded(postID: post.eventID,
                                                 mediaSource: mediaSource,
                                                 filename: post.mediaFilename,
                                                 mediaProvider: mediaProvider)
    }

    private func startPlayback() {
        guard let mediaURL = post.mediaMXC.flatMap(URL.init(string:)),
              let mediaSource = try? MediaSourceProxy(url: mediaURL, mimeType: "video/mp4"),
              let mediaProvider else { return }
        Task {
            await playbackController.play(postID: post.eventID,
                                          mediaSource: mediaSource,
                                          filename: post.mediaFilename,
                                          mediaProvider: mediaProvider,
                                          loop: true)
        }
    }
}

// MARK: - Scrubber

private struct SetkaFeedPlaybackScrubber: View {
    let progress: Double
    let accentColor: Color
    let onSeek: (Double) -> Void

    @State private var dragProgress: Double?

    private var isDragging: Bool {
        dragProgress != nil
    }

    private var displayedProgress: Double {
        dragProgress ?? progress
    }

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.28))
                    .frame(height: 2)
                Capsule()
                    .fill(accentColor)
                    .frame(width: max(2, width * displayedProgress), height: isDragging ? 3 : 2)
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
            .contentShape(Rectangle())
            .animation(isDragging ? nil : .linear(duration: 0.1), value: displayedProgress)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    dragProgress = min(max(value.location.x / width, 0), 1)
                }
                .onEnded { value in
                    let final = min(max(value.location.x / width, 0), 1)
                    onSeek(final)
                    dragProgress = nil
                })
        }
        .frame(height: 18)
    }
}

// MARK: - Chrome

private struct SetkaFeedTikTokBottomGradient: View {
    var body: some View {
        VStack {
            Spacer()
            LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .black.opacity(0.12), location: 0.55),
                .init(color: .black.opacity(0.22), location: 1)
            ], startPoint: .top, endPoint: .bottom)
                .frame(height: 120)
        }
        .allowsHitTesting(false)
    }
}

private struct SetkaFeedTikTokCaptionColumn: View {
    let post: SetkaFeedPost
    let onOpenChannel: () -> Void
    @Binding var pendingLink: SetkaFeedLinkActivation?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: onOpenChannel) {
                Text(post.channelDisplayName)
                    .font(.compound.bodyMDSemibold)
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
            }
            .buttonStyle(.plain)

            // Caption only over media — text posts already show the body in the bubble.
            if post.isTikTokVisualMedia || post.isVideoNote,
               let caption = post.tikTokCaption, !caption.isEmpty {
                SetkaFeedFormattedBodyText(text: caption,
                                           style: .caption,
                                           lineLimit: 3,
                                           pendingLink: $pendingLink)
            }

            if let categoryLabel = post.categoryLabel {
                Text(categoryLabel)
                    .font(.compound.bodyXS)
                    .foregroundStyle(Color.white.opacity(0.62))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SetkaFeedTikTokActionRail: View {
    let post: SetkaFeedPost
    let mediaProvider: MediaProviderProtocol?
    let onOpenChannel: () -> Void
    let onLike: () -> Void
    let onComments: () -> Void
    let onShare: () -> Void
    let onSubscribe: () -> Void

    @Environment(\.setkaCustomization) private var setkaCustomization
    /// TikTok: after subscribing the "+" turns into a tick for a moment, then the badge goes away.
    @State private var showsSubscribedTick = false

    var body: some View {
        VStack(spacing: 18) {
            Button(action: onOpenChannel) {
                LoadableAvatarImage(url: post.channelAvatar.flatMap(URL.init(string:)),
                                    name: post.channelName,
                                    contentID: post.roomID,
                                    avatarSize: .custom(46),
                                    mediaProvider: mediaProvider)
                    .overlay {
                        Circle().stroke(Color.white.opacity(0.85), lineWidth: 1.5)
                    }
            }
            .buttonStyle(.plain)
            .overlay(alignment: .bottom) {
                subscribeBadge
                    .offset(y: 10)
            }
            .padding(.bottom, 6)

            SetkaFeedLikeHeartButton(isLiked: post.liked,
                                     label: post.likeCount > 0 ? "\(post.likeCount)" : UntranslatedL10n.screenHomeFeedLike,
                                     action: onLike,
                                     foregroundColor: .white,
                                     likedColor: .red,
                                     iconSize: 24,
                                     font: .compound.bodyXSSemibold)

            actionButton(icon: \.threads,
                         label: post.commentsButtonLabel,
                         isHighlighted: false,
                         action: onComments)

            actionButton(icon: \.share,
                         label: L10n.actionShare,
                         isHighlighted: false,
                         action: onShare)

            if post.viewCount > 0 {
                VStack(spacing: 4) {
                    CompoundIcon(\.visibilityOn, size: .medium, relativeTo: .compound.bodyMD)
                        .foregroundStyle(Color.white)
                    Text("\(post.viewCount)")
                        .font(.compound.bodyXSSemibold)
                        .foregroundStyle(Color.white.opacity(0.88))
                }
            }
        }
        .frame(width: 64)
        .onChange(of: post.isMember) { _, isMember in
            guard isMember, showsSubscribedTick else { return }
            Task {
                try? await Task.sleep(for: .seconds(1))
                withAnimation(.easeOut(duration: 0.25)) { showsSubscribedTick = false }
            }
        }
        .onChange(of: post.eventID) { _, _ in
            showsSubscribedTick = false
        }
    }

    @ViewBuilder
    private var subscribeBadge: some View {
        if !post.isMember || showsSubscribedTick {
            Button {
                guard !post.isMember else { return }
                withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { showsSubscribedTick = true }
                onSubscribe()
            } label: {
                Image(systemName: showsSubscribedTick ? "checkmark" : "plus")
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundStyle(showsSubscribedTick ? Color.black : Color.white)
                    .frame(width: 20, height: 20)
                    .background(showsSubscribedTick ? Color.white : (setkaCustomization.accentColor ?? .red), in: Circle())
                    .contentTransition(.symbolEffect(.replace))
                    .padding(6)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .transition(.scale.combined(with: .opacity))
            .accessibilityLabel(UntranslatedL10n.screenHomeFeedSubscribe)
        }
    }

    private func actionButton(icon: KeyPath<CompoundIcons, Image>,
                              label: String,
                              isHighlighted: Bool,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                CompoundIcon(icon, size: .medium, relativeTo: .compound.bodyMD)
                    .foregroundStyle(isHighlighted ? Color.compound.iconAccentTertiary : Color.white)
                Text(label)
                    .font(.compound.bodyXSSemibold)
                    .foregroundStyle(Color.white.opacity(0.88))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Helpers

private extension SetkaFeedPost {
    var channelDisplayName: String {
        channelName ?? roomID
    }

    /// Feed video or circle — compact audio must yield when this post is on screen.
    var stopsCompactAudioPlayback: Bool {
        isVideoNote || (msgtype == "m.video" && mediaMXC != nil)
    }

    var isTikTokVisualMedia: Bool {
        switch msgtype {
        case "m.image", "m.sticker":
            mediaMXC != nil
        case "m.video":
            mediaMXC != nil && !isVideoNote
        case "m.file":
            mediaMXC != nil && SetkaTimelineHelper.isVideoFile(filename: body, mimeType: nil)
        default:
            false
        }
    }

    var tikTokCaption: String? {
        guard !body.isEmpty else { return nil }
        switch msgtype {
        case "m.image", "m.video":
            // Replace bare `video-note-….mp4` (and similar) with the friendly label.
            if SetkaTimelineHelper.isVideoNote(filename: body) {
                return SetkaTimelineHelper.videoNoteDisplayName
            }
            let lowercased = body.lowercased()
            if lowercased.hasSuffix(".mp4") || lowercased.hasSuffix(".mov") || lowercased.hasSuffix(".m4v") {
                return nil
            }
            return body
        case "m.sticker":
            return nil
        case "m.audio", "m.file":
            return body == mediaMXC ? nil : SetkaTimelineHelper.displayBodyIfVideoNoteFilename(body)
        default:
            return SetkaTimelineHelper.displayBodyIfVideoNoteFilename(body)
        }
    }
}

// MARK: - End of feed

/// TikTok-style "you're all caught up" page after the last post.
private struct SetkaFeedTikTokEndPage: View {
    @Environment(\.setkaCustomization) private var setkaCustomization

    let tab: SetkaFeedTab
    let bottomInset: CGFloat
    let onRefresh: () -> Void
    let onFindChannels: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            ZStack {
                Circle()
                    .fill((setkaCustomization.accentColor ?? .red).opacity(0.18))
                    .frame(width: 96, height: 96)
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(setkaCustomization.accentColor ?? .red)
            }
            VStack(spacing: 8) {
                Text(UntranslatedL10n.screenHomeFeedEndTitle)
                    .font(.compound.headingMDBold)
                    .foregroundStyle(.white)
                Text(message)
                    .font(.compound.bodyMD)
                    .foregroundStyle(Color.white.opacity(0.72))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
            }
            VStack(spacing: 10) {
                Button(action: onFindChannels) {
                    Text(UntranslatedL10n.screenHomeFeedEndFindChannels)
                        .font(.compound.bodyLGSemibold)
                        .foregroundStyle(.white)
                        .frame(width: 220, height: 46)
                        .background(setkaCustomization.accentColor ?? .red, in: Capsule())
                }
                Button(action: onRefresh) {
                    Text(UntranslatedL10n.screenHomeFeedEndRefresh)
                        .font(.compound.bodyLGSemibold)
                        .foregroundStyle(.white)
                        .frame(width: 220, height: 46)
                        .background(Color.white.opacity(0.14), in: Capsule())
                }
            }
            .buttonStyle(.plain)
            .padding(.top, 6)
            Spacer()
        }
        .padding(.bottom, bottomInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }

    private var message: String {
        switch tab {
        case .subscriptions:
            UntranslatedL10n.screenHomeFeedEndSubscriptionsMessage
        default:
            UntranslatedL10n.screenHomeFeedEndMessage
        }
    }
}
