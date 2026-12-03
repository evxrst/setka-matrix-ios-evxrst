//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import AVFoundation
import SwiftUI
import UIKit

extension Notification.Name {
    /// Stops feed inline video playback so the mic is free for video-note capture.
    static let setkaPrepareVideoNoteRecording = Notification.Name("setkaPrepareVideoNoteRecording")
    /// Feed is about to play inline video — pause the global compact audio player.
    static let setkaFeedWillStartVideoPlayback = Notification.Name("setkaFeedWillStartVideoPlayback")
}

/// Ensures only one feed video plays at a time and caches generated thumbnails.
@MainActor
final class SetkaFeedVideoPlaybackController: ObservableObject {
    @Published private(set) var activePostID: String?
    @Published private(set) var activePlayer: AVPlayer?
    @Published private(set) var loadingPostID: String?
    /// True when the active item was paused by the user (tap-to-pause).
    @Published private(set) var isPlaybackPaused = false
    /// 0...1 progress of the active item.
    @Published private(set) var progress: Double = 0
    /// Loop by default so feed clips don't jump layout when they finish.
    @Published var isLoopEnabled = true
    @Published var playbackRate: Float = 1.0

    private var thumbnailCache: [String: UIImage] = [:]
    private var thumbnailTasks: [String: Task<Void, Never>] = [:]
    private var endObserver: NSObjectProtocol?
    private var failureObserver: NSKeyValueObservation?
    private var progressObserver: Any?
    /// Keeps decrypted media alive while AVPlayer reads from disk.
    private var activeMediaFileHandle: MediaFileHandleProxy?
    private var cachedMediaHandles: [String: MediaFileHandleProxy] = [:]
    private var prepareRecordingObserver: NSObjectProtocol?
    private var callObserver: NSObjectProtocol?
    private var holdsDecorativeGate = false
    /// Bumped on every `stop()` / new `play()` so in-flight loads from a previous tab cannot resume audio.
    private var playbackGeneration: UInt64 = 0

    init() {
        prepareRecordingObserver = NotificationCenter.default.addObserver(forName: .setkaPrepareVideoNoteRecording,
                                                                          object: nil,
                                                                          queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.stopForRecording()
            }
        }
        callObserver = NotificationCenter.default.addObserver(forName: SetkaCallRuntime.didChange,
                                                              object: nil,
                                                              queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard SetkaCallRuntime.isActive else { return }
                self?.stop()
            }
        }
    }

    deinit {
        if let prepareRecordingObserver {
            NotificationCenter.default.removeObserver(prepareRecordingObserver)
        }
        if let callObserver {
            NotificationCenter.default.removeObserver(callObserver)
        }
        if holdsDecorativeGate {
            SetkaDecorativeVideoGate.endPlayback()
        }
    }

    func thumbnail(for postID: String) -> UIImage? {
        thumbnailCache[postID]
    }

    func loadThumbnailIfNeeded(postID: String,
                               mediaSource: MediaSourceProxy,
                               filename: String?,
                               mediaProvider: MediaProviderProtocol) {
        guard thumbnailCache[postID] == nil, thumbnailTasks[postID] == nil else { return }

        thumbnailTasks[postID] = Task { [weak self] in
            defer { self?.thumbnailTasks[postID] = nil }
            guard let self, !Task.isCancelled else { return }

            let thumbnailSize = CGSize(width: 640, height: 640)
            switch await mediaProvider.loadThumbnailForSource(source: mediaSource, size: thumbnailSize) {
            case .success(let data):
                guard let image = UIImage(data: data) else { return }
                thumbnailCache[postID] = image
                objectWillChange.send()
            case .failure:
                // Fall back to a frame from the downloaded file when the server has no thumbnail.
                guard let fileURL = await loadMediaFileURL(postID: postID,
                                                           source: mediaSource,
                                                           filename: filename,
                                                           mediaProvider: mediaProvider),
                    let image = await generateThumbnail(from: fileURL) else {
                    return
                }
                thumbnailCache[postID] = image
                objectWillChange.send()
            }
        }
    }

    func cancelThumbnailLoad(postID: String) {
        thumbnailTasks[postID]?.cancel()
        thumbnailTasks[postID] = nil
    }

    func togglePlayback(postID: String,
                        mediaSource: MediaSourceProxy,
                        filename: String?,
                        mediaProvider: MediaProviderProtocol) async {
        if activePostID == postID {
            stop()
            return
        }

        await play(postID: postID,
                   mediaSource: mediaSource,
                   filename: filename,
                   mediaProvider: mediaProvider,
                   loop: isLoopEnabled)
    }

    func play(postID: String,
              mediaSource: MediaSourceProxy,
              filename: String?,
              mediaProvider: MediaProviderProtocol,
              loop: Bool) async {
        isLoopEnabled = loop

        if activePostID == postID, let activePlayer {
            activatePlaybackAudioSession()
            activePlayer.play()
            activePlayer.rate = playbackRate
            isPlaybackPaused = false
            return
        }

        playbackGeneration &+= 1
        let generation = playbackGeneration
        clearPlayer()
        loadingPostID = postID

        guard let fileURL = await loadMediaFileURL(postID: postID,
                                                   source: mediaSource,
                                                   filename: filename,
                                                   mediaProvider: mediaProvider) else {
            if generation == playbackGeneration {
                loadingPostID = nil
            }
            return
        }

        // Tab switch / stop() / a newer play() happened while we were loading.
        guard generation == playbackGeneration, !Task.isCancelled else { return }

        loadingPostID = nil
        activePostID = postID
        isPlaybackPaused = false
        progress = 0

        activatePlaybackAudioSession()

        let playerItem = AVPlayerItem(url: fileURL)
        playerItem.preferredMaximumResolution = CGSize(width: 960, height: 960)
        playerItem.preferredForwardBufferDuration = 1
        let player = AVPlayer(playerItem: playerItem)
        player.automaticallyWaitsToMinimizeStalling = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        activePlayer = player
        if !holdsDecorativeGate {
            holdsDecorativeGate = true
            SetkaDecorativeVideoGate.beginPlayback()
        }
        observePlaybackEnd(for: playerItem)
        observePlaybackFailure(for: playerItem, postID: postID)
        observeProgress(for: player)
        player.play()
        player.rate = playbackRate
    }

    /// Tap-to-pause / tap-to-resume for the currently playing feed item.
    func togglePauseResume() {
        guard let activePlayer, activePostID != nil else { return }
        if isPlaybackPaused || activePlayer.rate == 0 {
            activatePlaybackAudioSession()
            activePlayer.play()
            activePlayer.rate = playbackRate
            isPlaybackPaused = false
        } else {
            activePlayer.pause()
            isPlaybackPaused = true
        }
    }

    func seek(to progress: Double) {
        guard let player = activePlayer,
              let item = player.currentItem else { return }
        let duration = item.duration.seconds
        guard duration.isFinite, duration > 0 else { return }
        let clamped = min(max(progress, 0), 1)
        let time = CMTime(seconds: duration * clamped, preferredTimescale: 600)
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
        self.progress = clamped
    }

    func setPlaybackRate(_ rate: Float) {
        playbackRate = rate
        guard let activePlayer, !isPlaybackPaused, activePlayer.rate > 0 else { return }
        activePlayer.rate = rate
    }

    func stopIfPlaying(postID: String) {
        guard activePostID == postID || loadingPostID == postID else { return }
        stop()
    }

    func stop() {
        playbackGeneration &+= 1
        clearPlayer()
    }

    /// Stops feed playback before video-note capture.
    /// Do not deactivate `AVAudioSession` here — that races `AVCaptureSession`
    /// (FigAudioSession -19224) and produces silent video notes.
    func stopForRecording() {
        stop()
    }

    private func clearPlayer() {
        failureObserver?.invalidate()
        failureObserver = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        if let progressObserver {
            activePlayer?.removeTimeObserver(progressObserver)
        }
        progressObserver = nil
        if holdsDecorativeGate {
            holdsDecorativeGate = false
            SetkaDecorativeVideoGate.endPlayback()
        }
        activePlayer?.pause()
        activePlayer?.replaceCurrentItem(with: nil)
        activePlayer = nil
        activePostID = nil
        loadingPostID = nil
        isPlaybackPaused = false
        progress = 0
        activeMediaFileHandle = nil
    }

    private func loadMediaFileURL(postID: String,
                                  source: MediaSourceProxy,
                                  filename: String?,
                                  mediaProvider: MediaProviderProtocol) async -> URL? {
        if let cachedHandle = cachedMediaHandles[postID], let url = cachedHandle.url {
            activeMediaFileHandle = cachedHandle
            return url
        }

        switch await mediaProvider.loadFileFromSource(source, filename: filename) {
        case .success(let handle):
            guard let url = handle.url else {
                MXLog.error("Setka feed video load failed: missing file URL for \(postID)")
                return nil
            }
            cachedMediaHandles[postID] = handle
            activeMediaFileHandle = handle
            return url
        case .failure(let error):
            MXLog.error("Setka feed video load failed for \(postID): \(error)")
            return nil
        }
    }

    private func activatePlaybackAudioSession() {
        NotificationCenter.default.post(name: .setkaFeedWillStartVideoPlayback, object: nil)
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            MXLog.error("Setka feed failed to activate playback audio session: \(error)")
        }
    }

    private func generateThumbnail(from url: URL) async -> UIImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 640, height: 640)
        let time = CMTime(seconds: 0, preferredTimescale: 600)

        return await withCheckedContinuation { continuation in
            generator.generateCGImageAsynchronously(for: time) { cgImage, _, _ in
                if let cgImage {
                    continuation.resume(returning: UIImage(cgImage: cgImage))
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func observeProgress(for player: AVPlayer) {
        if let progressObserver {
            player.removeTimeObserver(progressObserver)
            self.progressObserver = nil
        }
        // 4 Hz. The feed observes this object, so a faster tick redraws the whole pager.
        let interval = CMTime(value: 1, timescale: 4)
        progressObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            let seconds = time.seconds
            Task { @MainActor in
                self?.applyProgress(seconds: seconds)
            }
        }
    }

    private func applyProgress(seconds: Double) {
        guard let item = activePlayer?.currentItem else { return }
        let duration = item.duration.seconds
        guard duration.isFinite, duration > 0 else { return }
        let next = min(max(seconds / duration, 0), 1)
        guard abs(next - progress) > 0.02 else { return }
        progress = next
    }

    private func observePlaybackEnd(for playerItem: AVPlayerItem) {
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime,
                                                             object: playerItem,
                                                             queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, let player = self.activePlayer else { return }
                if self.isLoopEnabled {
                    player.seek(to: .zero)
                    player.play()
                    player.rate = self.playbackRate
                    self.isPlaybackPaused = false
                    self.progress = 0
                } else {
                    // Keep the last frame + player alive so chrome/layout don't jump.
                    self.progress = 1
                    player.pause()
                    self.isPlaybackPaused = true
                }
            }
        }
    }

    private func observePlaybackFailure(for playerItem: AVPlayerItem, postID: String) {
        failureObserver?.invalidate()
        failureObserver = playerItem.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor in
                guard item.status == .failed else { return }
                MXLog.error("Setka feed video playback failed for \(postID): \(String(describing: item.error))")
                self?.stop()
            }
        }
    }
}

private struct SetkaFeedVideoPlaybackControllerKey: EnvironmentKey {
    static let defaultValue: SetkaFeedVideoPlaybackController? = nil
}

private struct SetkaFeedInlinePlaybackAllowedKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var setkaFeedVideoPlayback: SetkaFeedVideoPlaybackController? {
        get { self[SetkaFeedVideoPlaybackControllerKey.self] }
        set { self[SetkaFeedVideoPlaybackControllerKey.self] = newValue }
    }

    /// Combined tab-surface + scene activity gate for feed inline video / video-note audio.
    var setkaFeedInlinePlaybackAllowed: Bool {
        get { self[SetkaFeedInlinePlaybackAllowedKey.self] }
        set { self[SetkaFeedInlinePlaybackAllowedKey.self] = newValue }
    }
}

struct SetkaFeedInlineVideoPlayerView: UIViewRepresentable {
    let player: AVPlayer
    var videoGravity: AVLayerVideoGravity = .resizeAspect

    func makeUIView(context: Context) -> SetkaFeedPlayerLayerView {
        let view = SetkaFeedPlayerLayerView()
        view.playerLayer.videoGravity = videoGravity
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ uiView: SetkaFeedPlayerLayerView, context: Context) {
        uiView.playerLayer.videoGravity = videoGravity
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }
}

final class SetkaFeedPlayerLayerView: UIView {
    override class var layerClass: AnyClass {
        AVPlayerLayer.self
    }

    var playerLayer: AVPlayerLayer {
        guard let playerLayer = layer as? AVPlayerLayer else {
            fatalError("Expected AVPlayerLayer backing layer")
        }
        return playerLayer
    }
}
