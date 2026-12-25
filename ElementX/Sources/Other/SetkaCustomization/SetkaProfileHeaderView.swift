//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import AVFoundation
import SwiftUI
import UIKit

enum SetkaProfileHeaderStyle {
    /// Compact card with sharp profile background (default).
    case card
}

/// Gradient and optional background MXC for Setka profile headers.
struct SetkaProfileBackgroundView: View {
    let colorHex: String?
    let backgroundMxc: String?
    var pendingBackgroundData: Data?
    var mediaProvider: MediaProviderProtocol?

    var body: some View {
        ZStack {
            if let data = pendingBackgroundData, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else if let color = SetkaCustomization.parseColor(colorHex) {
                LinearGradient(colors: [color.opacity(0.85), color.opacity(0.35)],
                               startPoint: .topLeading,
                               endPoint: .bottomTrailing)
            } else {
                Color.compound.bgSubtleSecondary
            }

            if pendingBackgroundData == nil, let url = mxcURL(backgroundMxc) {
                SetkaProfileRemoteBackgroundMedia(url: url, mediaProvider: mediaProvider) {
                    ZStack {
                        Color.compound.bgSubtleSecondary.opacity(0.55)
                        ProgressView()
                            .tint(.compound.iconSecondary)
                    }
                }
                .scaledToFill()
            }
        }
    }

    private func mxcURL(_ mxc: String?) -> URL? {
        guard let mxc, !mxc.isEmpty else { return nil }
        return URL(string: mxc)
    }
}

/// Full-page blurred wallpaper for profile / room-details screens.
struct SetkaProfilePageWallpaper: View {
    @Environment(\.colorScheme) private var colorScheme
    
    let backgroundMxc: String?
    var pendingBackgroundData: Data?
    var colorHex: String?
    var mediaProvider: MediaProviderProtocol?
    
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                baseFill
                    .frame(width: geometry.size.width, height: geometry.size.height)
                
                if let data = pendingBackgroundData, let image = UIImage(data: data) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .blur(radius: 32)
                        .scaleEffect(1.15)
                } else if let url = mxcURL(backgroundMxc) {
                    SetkaProfileRemoteBackgroundMedia(url: url, mediaProvider: mediaProvider) {
                        ZStack {
                            baseFill
                            ProgressView()
                                .tint(.compound.iconSecondary)
                        }
                    }
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .blur(radius: 32)
                    .scaleEffect(1.15)
                }
                
                Color.black.opacity(colorScheme == .dark ? 0.55 : 0.28)
            }
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
    
    @ViewBuilder
    private var baseFill: some View {
        if let color = SetkaCustomization.parseColor(colorHex) {
            color.opacity(0.35)
        } else {
            Color.compound.bgCanvasDefault
        }
    }
    
    private func mxcURL(_ mxc: String?) -> URL? {
        guard let mxc, !mxc.isEmpty else { return nil }
        return URL(string: mxc)
    }
}

/// Setka profile header with optional background MXC, accent gradient, badge and status emoji.
struct SetkaProfileHeaderView<Avatar: View>: View {
    let displayName: String
    let colorHex: String?
    let backgroundMxc: String?
    var pendingBackgroundData: Data?
    let badgeEmojiMxc: String?
    let statusEmojiMxc: String?
    var subtitle: String?
    var detailsText: String?
    var mediaProvider: MediaProviderProtocol?
    var onBadgeTap: (() -> Void)?
    var onStatusTap: (() -> Void)?
    var onDetailsTap: (() -> Void)?
    var style: SetkaProfileHeaderStyle = .card
    @ViewBuilder var avatar: () -> Avatar

    var body: some View {
        ZStack(alignment: .bottom) {
            // Overlay, not a child with scaledToFill: a vertical photo or video
            // otherwise reports its own height and pushes the whole card down.
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: bannerHeight)
                .overlay {
                    backgroundLayer
                        .scaledToFill()
                }
                .clipped()
            
            VStack(spacing: 12) {
                ZStack(alignment: .topTrailing) {
                    avatar()
                    // Status emoji sits on the avatar (swapped with badge).
                    statusEmojiOverlay
                }
                HStack(spacing: 8) {
                    Text(displayName)
                        .font(.compound.headingMDBold)
                        .foregroundColor(primaryTextColor)
                        .multilineTextAlignment(.center)
                    // Badge emoji sits next to the nickname (swapped with status).
                    badgeEmojiView
                }
                
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.compound.bodyMD)
                        .foregroundColor(secondaryTextColor)
                        .multilineTextAlignment(.center)
                }
                
                if let detailsText, !detailsText.isEmpty {
                    detailsLabel(detailsText)
                }
            }
            .padding(.vertical, 24)
            .padding(.horizontal, 16)
        }
        .frame(maxWidth: .infinity)
        .frame(height: bannerHeight)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var bannerHeight: CGFloat {
        248
    }

    @ViewBuilder
    private func detailsLabel(_ text: String) -> some View {
        let label = Text(text)
            .font(.compound.bodySM)
            .foregroundColor(secondaryTextColor)
            .multilineTextAlignment(.center)
            .textSelection(.enabled)
        if let onDetailsTap {
            Button(action: onDetailsTap) {
                label
            }
            .buttonStyle(.plain)
            .accessibilityHint(L10n.actionCopy)
        } else {
            label
        }
    }

    private var backgroundLayer: some View {
        SetkaProfileBackgroundView(colorHex: colorHex,
                                   backgroundMxc: backgroundMxc,
                                   pendingBackgroundData: pendingBackgroundData,
                                   mediaProvider: mediaProvider)
    }

    @ViewBuilder
    private var badgeEmojiView: some View {
        if let url = mxcURL(badgeEmojiMxc) {
            badgeEmojiContent {
                LoadableImage(url: url, mediaProvider: mediaProvider) {
                    Color.clear
                }
                .frame(width: 22, height: 22)
            }
        } else if onBadgeTap != nil {
            badgeEmojiContent {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.compound.iconOnSolidPrimary)
                    .background(Color.compound.bgActionPrimaryRest, in: Circle())
            }
        }
    }

    @ViewBuilder
    private var statusEmojiOverlay: some View {
        if let url = mxcURL(statusEmojiMxc) {
            statusEmojiContent {
                LoadableImage(url: url, mediaProvider: mediaProvider) {
                    Color.clear
                }
                .frame(width: 22, height: 22)
                .background(Color.compound.bgCanvasDefault, in: Circle())
            }
        } else if onStatusTap != nil {
            statusEmojiContent {
                Image(systemName: "face.smiling")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.compound.iconSecondary)
                    .frame(width: 22, height: 22)
            }
        }
    }
    
    @ViewBuilder
    private func statusEmojiContent<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        if let onStatusTap {
            Button(action: onStatusTap) {
                content()
            }
            .buttonStyle(.plain)
            .offset(x: 4, y: -4)
        } else {
            content()
                .offset(x: 4, y: -4)
                .allowsHitTesting(false)
        }
    }
    
    @ViewBuilder
    private func badgeEmojiContent<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        if let onBadgeTap {
            Button(action: onBadgeTap) {
                content()
            }
            .buttonStyle(.plain)
        } else {
            content()
                .allowsHitTesting(false)
        }
    }

    private func mxcURL(_ mxc: String?) -> URL? {
        guard let mxc, !mxc.isEmpty else { return nil }
        return URL(string: mxc)
    }
    
    private var primaryTextColor: Color {
        prefersDarkText ? Color.black.opacity(0.9) : Color.white.opacity(0.96)
    }
    
    private var secondaryTextColor: Color {
        prefersDarkText ? Color.black.opacity(0.68) : Color.white.opacity(0.82)
    }
    
    private var prefersDarkText: Bool {
        guard let color = SetkaCustomization.parseColor(colorHex) else {
            return false
        }
        let uiColor = UIColor(color)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard uiColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
            return false
        }
        let luminance = (0.2126 * red) + (0.7152 * green) + (0.0722 * blue)
        return luminance > 0.52
    }
}

struct SetkaProfileRemoteBackgroundMedia<Placeholder: View>: View {
    let url: URL
    var mediaProvider: MediaProviderProtocol?
    @ViewBuilder var placeholder: () -> Placeholder

    @State private var videoFileURL: URL?
    @State private var videoFileHandle: MediaFileHandleProxy?
    @State private var didResolveRemoteMedia = false

    var body: some View {
        Group {
            if let videoFileURL {
                SetkaProfileLoopingVideoView(fileURL: videoFileURL)
            } else {
                LoadableImage(url: url, preferAnimated: true, mediaProvider: mediaProvider) {
                    placeholder()
                }
            }
        }
        .onAppear {
            guard !didResolveRemoteMedia else { return }
            didResolveRemoteMedia = true
            Task { await resolveRemoteMediaKind() }
        }
        .onChange(of: url) { _, _ in
            didResolveRemoteMedia = false
            videoFileURL = nil
            videoFileHandle = nil
            Task { await resolveRemoteMediaKind() }
        }
    }

    private func resolveRemoteMediaKind() async {
        if SetkaBannerMediaKindCache.isVideo(for: url) == false {
            return
        }
        guard let mediaProvider,
              let source = try? MediaSourceProxy(url: url, mimeType: "video/mp4"),
              case .success(let handle) = await mediaProvider.loadFileFromSource(source),
              let fileURL = handle.url else {
            return
        }

        let asset = AVURLAsset(url: fileURL)
        let isVideo = await ((try? asset.loadTracks(withMediaType: .video).isEmpty) == false)
        SetkaBannerMediaKindCache.set(isVideo: isVideo, for: url)
        if isVideo {
            videoFileHandle = handle // Keep file alive while the player uses it.
            videoFileURL = fileURL
        }
    }
}

/// Pauses chat-list banner videos while a circle, voice message, or track is playing.
enum SetkaDecorativeVideoGate {
    private static var depth = 0
    static let didChange = Notification.Name("setkaDecorativeVideoGate")

    static var isSuspended: Bool {
        depth > 0
    }

    static func beginPlayback() {
        depth += 1
        guard depth == 1 else { return }
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    static func endPlayback() {
        guard depth > 0 else { return }
        depth -= 1
        guard depth == 0 else { return }
        NotificationCenter.default.post(name: didChange, object: nil)
    }
}

/// True while a finger is dragging or a list is still decelerating.
/// Decorative motion (holo sweep, banner decoders) waits until the scroll settles.
enum SetkaScrollMotion {
    static let didChange = Notification.Name("setkaScrollMotion")
    private static let lock = NSLock()
    private static var scrolling = false

    static var isScrolling: Bool {
        lock.lock()
        defer { lock.unlock() }
        return scrolling
    }

    static func setScrolling(_ value: Bool) {
        lock.lock()
        let changed = scrolling != value
        scrolling = value
        lock.unlock()
        guard changed else { return }
        if Thread.isMainThread {
            NotificationCenter.default.post(name: didChange, object: nil)
        } else {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: didChange, object: nil)
            }
        }
    }
}

/// One banner decoder at a time. A chat list full of looping videos cooks the phone.
private enum SetkaBannerPlayerBudget {
    weak static var active: SetkaProfileVideoPlayerLayerView?

    static func claim(_ view: SetkaProfileVideoPlayerLayerView) {
        if active !== view {
            active?.pauseForBudget()
            active = view
        }
        view.markActive()
    }

    static func release(_ view: SetkaProfileVideoPlayerLayerView) {
        guard active === view else { return }
        active = nil
    }
}

/// Remembers which banner MXCs are videos so a chat list doesn't probe the same file on every reuse.
enum SetkaBannerMediaKindCache {
    private static var isVideoByURL: [String: Bool] = [:]

    static func isVideo(for url: URL) -> Bool? {
        isVideoByURL[url.absoluteString]
    }

    static func set(isVideo: Bool, for url: URL) {
        isVideoByURL[url.absoluteString] = isVideo
    }
}

struct SetkaProfileLoopingVideoView: UIViewRepresentable {
    let fileURL: URL

    func makeUIView(context: Context) -> SetkaProfileVideoPlayerLayerView {
        SetkaProfileVideoPlayerLayerView(fileURL: fileURL)
    }

    func updateUIView(_ uiView: SetkaProfileVideoPlayerLayerView, context: Context) {
        uiView.update(fileURL: fileURL)
    }

    static func dismantleUIView(_ uiView: SetkaProfileVideoPlayerLayerView, coordinator: ()) {
        uiView.stopPlayback()
    }
}

final class SetkaProfileVideoPlayerLayerView: UIView {
    private var fileURL: URL
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var gateObserver: NSObjectProtocol?
    private var scrollObserver: NSObjectProtocol?
    private var pausedForBudget = false

    override class var layerClass: AnyClass {
        AVPlayerLayer.self
    }

    private var playerLayer: AVPlayerLayer {
        guard let playerLayer = layer as? AVPlayerLayer else {
            fatalError("Expected AVPlayerLayer")
        }
        return playerLayer
    }

    init(fileURL: URL) {
        self.fileURL = fileURL
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.backgroundColor = UIColor.clear.cgColor
        playerLayer.isOpaque = false
        gateObserver = NotificationCenter.default.addObserver(forName: SetkaDecorativeVideoGate.didChange,
                                                              object: nil,
                                                              queue: .main) { [weak self] _ in
            self?.updatePlayback()
        }
        scrollObserver = NotificationCenter.default.addObserver(forName: SetkaScrollMotion.didChange,
                                                                object: nil,
                                                                queue: .main) { [weak self] _ in
            self?.handleScrollMotion()
        }
    }

    deinit {
        if let gateObserver {
            NotificationCenter.default.removeObserver(gateObserver)
        }
        if let scrollObserver {
            NotificationCenter.default.removeObserver(scrollObserver)
        }
        SetkaBannerPlayerBudget.release(self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            pausedForBudget = false
            SetkaBannerPlayerBudget.release(self)
            releaseDecoder()
        } else {
            SetkaBannerPlayerBudget.claim(self)
            updatePlayback()
        }
    }

    func pauseForBudget() {
        pausedForBudget = true
        releaseDecoder()
    }

    func markActive() {
        pausedForBudget = false
        guard !SetkaScrollMotion.isScrolling else { return }
        configurePlaybackIfNeeded()
        updatePlayback()
    }

    func update(fileURL: URL) {
        guard fileURL != self.fileURL else { return }
        self.fileURL = fileURL
        stopPlayback()
        if window != nil {
            SetkaBannerPlayerBudget.claim(self)
        }
    }

    func stopPlayback() {
        SetkaBannerPlayerBudget.release(self)
        releaseDecoder()
    }

    /// Drop the decoder when this banner is not the one on screen. A paused AVPlayer still holds a decoder.
    private func releaseDecoder() {
        player?.pause()
        playerLayer.player = nil
        looper = nil
        player = nil
    }

    private func handleScrollMotion() {
        if SetkaScrollMotion.isScrolling {
            player?.pause()
        } else if window != nil, !pausedForBudget {
            configurePlaybackIfNeeded()
            updatePlayback()
        }
    }

    private func updatePlayback() {
        guard let player else { return }
        let blocked = window == nil || pausedForBudget || SetkaDecorativeVideoGate.isSuspended || SetkaScrollMotion.isScrolling
        if blocked {
            player.pause()
        } else {
            player.play()
        }
    }

    private func configurePlaybackIfNeeded() {
        guard player == nil, window != nil, !pausedForBudget, !SetkaScrollMotion.isScrolling else { return }
        let item = AVPlayerItem(url: fileURL)
        item.preferredMaximumResolution = CGSize(width: 256, height: 256)
        item.preferredForwardBufferDuration = 0.4
        let queuePlayer = AVQueuePlayer()
        queuePlayer.isMuted = true
        queuePlayer.volume = 0
        queuePlayer.actionAtItemEnd = .none
        queuePlayer.automaticallyWaitsToMinimizeStalling = true
        queuePlayer.preventsDisplaySleepDuringVideoPlayback = false
        looper = AVPlayerLooper(player: queuePlayer, templateItem: item)
        playerLayer.player = queuePlayer
        player = queuePlayer
        updatePlayback()
    }
}
