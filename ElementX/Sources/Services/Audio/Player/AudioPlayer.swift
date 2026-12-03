//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import AVFoundation
import Combine
import Foundation
import UIKit

private enum InternalAudioPlayerState {
    case none
    case loading
    case readyToPlay
    case playing
    case paused
    case stopped
    case finishedPlaying
    case error(Error)
}

class AudioPlayer: NSObject, AudioPlayerProtocol {
    var sourceURL: URL?
    
    private var playerItem: AVPlayerItem?
    private var internalAudioPlayer: AVQueuePlayer?
    
    private var cancellables = Set<AnyCancellable>()
    private let actionsSubject: PassthroughSubject<AudioPlayerAction, Never> = .init()
    var actions: AnyPublisher<AudioPlayerAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    private var internalState = InternalAudioPlayerState.none
    
    private var statusObserver: NSKeyValueObservation?
    private var rateObserver: NSKeyValueObservation?
    private var timeObserver: Any?
    private var autoplay = false
    
    private let audioSession = AVAudioSession.sharedInstance()
    
    // periphery:ignore - when set to nil is automatically cancelled
    @CancellableTask private var releaseAudioSessionTask: Task<Void, Never>?
    // periphery:ignore - cancelled explicitly via cancelVolumeFade()
    private var volumeFadeTask: Task<Void, Never>?
    
    private let releaseAudioSessionTimeoutInterval = 5.0
    private let fadeInDuration: TimeInterval = 0.45
    private let fadeOutDuration: TimeInterval = 0.55
    private var didStartEndFade = false
    
    private(set) var playbackURL: URL?
    var playbackPlayer: AVPlayer? {
        internalAudioPlayer
    }

    private(set) var playbackSpeed: Float = 1.0
    
    private var deinitInProgress = false
    
    var duration: TimeInterval {
        abs(CMTimeGetSeconds(internalAudioPlayer?.currentItem?.duration ?? .zero))
    }
    
    var currentTime: TimeInterval {
        let currentTime = abs(CMTimeGetSeconds(internalAudioPlayer?.currentTime() ?? .zero))
        return currentTime.isFinite ? currentTime : .zero
    }
    
    var state: MediaPlayerState {
        if case .loading = internalState {
            return .loading
        }
        if case .stopped = internalState {
            return .stopped
        }
        if case .playing = internalState {
            return .playing
        }
        if case .paused = internalState {
            return .paused
        }
        if case .error = internalState {
            return .error
        }
        return .stopped
    }
    
    private var isStopped = true
    
    deinit {
        deinitInProgress = true
        stop()
        unloadContent()
    }
    
    func load(sourceURL: URL, playbackURL: URL, autoplay: Bool) {
        unloadContent()
        setInternalState(.loading)
        self.sourceURL = sourceURL
        self.playbackURL = playbackURL
        self.autoplay = autoplay
        didStartEndFade = false
        let item = AVPlayerItem(url: playbackURL)
        // Circles are shown small. Capping the decoded frame keeps one player from heating the phone.
        item.preferredMaximumResolution = CGSize(width: 640, height: 640)
        item.preferredForwardBufferDuration = 1
        playerItem = item
        let player = AVQueuePlayer(playerItem: item)
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.automaticallyWaitsToMinimizeStalling = true
        internalAudioPlayer = player
        internalAudioPlayer?.volume = 0
        addObservers()
    }
    
    func reset() {
        releaseAudioSessionTask?.cancel()
        releaseAudioSessionTask = nil
        isStopped = true
        cancelVolumeFade()
        internalAudioPlayer?.volume = 0
        internalAudioPlayer?.pause()
        internalAudioPlayer?.seek(to: .zero)
        unloadContent()
        releaseAudioSession()
    }

    func unloadForCaptureHandoff() {
        releaseAudioSessionTask?.cancel()
        releaseAudioSessionTask = nil
        isStopped = true
        cancelVolumeFade()
        internalAudioPlayer?.volume = 0
        internalAudioPlayer?.pause()
        internalAudioPlayer?.seek(to: .zero)
        unloadContent()
        // Leave the shared session active — AVCaptureSession will reconfigure it.
        setInternalState(.stopped)
    }
    
    func play() {
        isStopped = false
        setupAudioSession()
        didStartEndFade = false
        // Soft start: ramp volume up from silence.
        internalAudioPlayer?.volume = 0
        internalAudioPlayer?.rate = playbackSpeed
        fadeVolume(to: 1, duration: resolvedFadeInDuration)
    }
    
    func pause() {
        guard case .playing = internalState else { return }
        cancelVolumeFade()
        internalAudioPlayer?.pause()
        releaseAudioSession(after: releaseAudioSessionTimeoutInterval)
    }
    
    func stop() {
        guard !isStopped else { return }
        isStopped = true
        cancelVolumeFade()
        internalAudioPlayer?.volume = 0
        internalAudioPlayer?.pause()
        internalAudioPlayer?.seek(to: .zero)
        releaseAudioSession(after: releaseAudioSessionTimeoutInterval)
    }
    
    func seek(to progress: Double) async {
        guard let internalAudioPlayer else { return }
        let time = progress * duration
        // Seeking away from the end should allow the outro fade again later.
        let remaining = duration - time
        if remaining > resolvedFadeOutDuration {
            didStartEndFade = false
            if state == .playing, internalAudioPlayer.volume < 1 {
                cancelVolumeFade()
                internalAudioPlayer.volume = 1
            }
        }
        await internalAudioPlayer.seek(to: CMTime(seconds: time, preferredTimescale: 60))
    }
    
    func setPlaybackSpeed(_ speed: Float) {
        playbackSpeed = speed
        if state == .playing {
            internalAudioPlayer?.rate = speed
        }
    }
    
    // MARK: - Private
    
    private var resolvedFadeInDuration: TimeInterval {
        guard duration.isFinite, duration > 0 else { return fadeInDuration }
        // Keep fades proportional on short clips so they don't eat the whole track.
        return min(fadeInDuration, max(0.12, duration * 0.12))
    }
    
    private var resolvedFadeOutDuration: TimeInterval {
        guard duration.isFinite, duration > 0 else { return fadeOutDuration }
        return min(fadeOutDuration, max(0.15, duration * 0.15))
    }
    
    private func setupAudioSession() {
        releaseAudioSessionTask = nil
        do {
            try audioSession.setCategory(.playback)
            try audioSession.setActive(true)
        } catch {
            MXLog.error("Could not redirect audio playback to speakers.")
        }
    }
    
    private func releaseAudioSession(after timeInterval: TimeInterval) {
        guard !deinitInProgress else {
            releaseAudioSession()
            return
        }
        releaseAudioSessionTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(timeInterval))
            guard !Task.isCancelled else { return }
            
            self?.releaseAudioSession()
        }
    }
    
    private func releaseAudioSession() {
        releaseAudioSessionTask = nil
        // Never tear down a capture / recording session that took over the shared audio session.
        // Video notes use `.playAndRecord` + `.videoRecording`; a delayed pause/stop release
        // must not deactivate that session mid-record (produces silent circles).
        guard audioSession.category == .playback,
              audioSession.mode != .videoRecording,
              !audioSession.isOtherAudioPlaying else {
            return
        }
        MXLog.info("releasing audio session")
        try? audioSession.setActive(false, options: .notifyOthersOnDeactivation)
    }
    
    private func unloadContent() {
        cancelVolumeFade()
        removeObservers()
        sourceURL = nil
        playbackURL = nil
        internalAudioPlayer?.replaceCurrentItem(with: nil)
        internalAudioPlayer = nil
        playerItem = nil
        didStartEndFade = false
    }
    
    private func addObservers() {
        guard let internalAudioPlayer, let playerItem else {
            return
        }
        
        statusObserver = playerItem.observe(\.status, options: [.old, .new]) { [weak self] _, _ in
            guard let self else { return }
            
            switch playerItem.status {
            case .failed:
                setInternalState(.error(playerItem.error ?? AudioPlayerError.genericError))
            case .readyToPlay:
                guard state == .loading else { return }
                setInternalState(.readyToPlay)
            default:
                break
            }
        }
        
        rateObserver = internalAudioPlayer.observe(\.rate, options: [.old, .new]) { [weak self] _, _ in
            guard let self else { return }
            
            if internalAudioPlayer.rate == 0 {
                if isStopped {
                    setInternalState(.stopped)
                } else {
                    setInternalState(.paused)
                }
            } else {
                setInternalState(.playing)
            }
        }
        
        // Coarse interval — only used to trigger the end fade, not UI progress.
        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserver = internalAudioPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] _ in
            self?.handlePlaybackTick()
        }
        
        NotificationCenter.default.publisher(for: Notification.Name.AVPlayerItemDidPlayToEndTime, object: playerItem)
            .sink { [weak self] _ in
                guard let self else { return }
                setInternalState(.finishedPlaying)
            }
            .store(in: &cancellables)
    }
    
    private func removeObservers() {
        statusObserver?.invalidate()
        statusObserver = nil
        rateObserver?.invalidate()
        rateObserver = nil
        if let timeObserver, let internalAudioPlayer {
            internalAudioPlayer.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        cancellables.removeAll()
    }
    
    private func handlePlaybackTick() {
        guard state == .playing, !didStartEndFade else { return }
        let trackDuration = duration
        guard trackDuration.isFinite, trackDuration > 0 else { return }
        
        let fadeOut = resolvedFadeOutDuration
        // Skip outro on very short media.
        guard trackDuration > fadeOut * 2 else { return }
        
        let remaining = trackDuration - currentTime
        guard remaining <= fadeOut, remaining >= 0 else { return }
        
        didStartEndFade = true
        fadeVolume(to: 0, duration: max(0.05, remaining))
    }
    
    private func fadeVolume(to target: Float, duration: TimeInterval) {
        cancelVolumeFade()
        guard let player = internalAudioPlayer else { return }
        guard duration > 0.001 else {
            player.volume = target
            return
        }
        
        let startVolume = player.volume
        let steps = max(1, Int((duration / 0.05).rounded(.up)))
        volumeFadeTask = Task { [weak self] in
            for step in 1...steps {
                guard !Task.isCancelled else { return }
                let progress = Float(step) / Float(steps)
                // Ease-in-out for a softer ramp.
                let eased = progress * progress * (3 - 2 * progress)
                await MainActor.run {
                    self?.internalAudioPlayer?.volume = startVolume + (target - startVolume) * eased
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self?.internalAudioPlayer?.volume = target
            }
        }
    }
    
    private func cancelVolumeFade() {
        volumeFadeTask?.cancel()
        volumeFadeTask = nil
    }
    
    private func setInternalState(_ state: InternalAudioPlayerState) {
        internalState = state
        switch state {
        case .none:
            break
        case .loading:
            actionsSubject.send(.didStartLoading)
        case .readyToPlay:
            actionsSubject.send(.didFinishLoading)
            if autoplay {
                autoplay = false
                play()
            }
        case .playing:
            actionsSubject.send(.didStartPlaying)
        case .paused:
            actionsSubject.send(.didPausePlaying)
        case .stopped:
            actionsSubject.send(.didStopPlaying)
        case .finishedPlaying:
            cancelVolumeFade()
            internalAudioPlayer?.volume = 0
            actionsSubject.send(.didFinishPlaying)
            unloadContent()
        case .error(let error):
            MXLog.error("audio player did fail. \(error)")
            actionsSubject.send(.didFailWithError(error: error))
        }
    }
}
