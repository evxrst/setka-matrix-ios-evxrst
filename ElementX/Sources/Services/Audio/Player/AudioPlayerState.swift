//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation
import MediaPlayer
import UIKit

enum AudioPlayerPlaybackState {
    case loading
    case readyToPlay
    case playing
    case stopped
    case error
}

enum AudioPlayerStateIdentifier {
    case timelineItemIdentifier(TimelineItemIdentifier)
    case recorderPreview
}

@MainActor
class AudioPlayerState: ObservableObject, Identifiable {
    let id: AudioPlayerStateIdentifier
    let title: String
    private(set) var duration: Double
    let waveform: EstimatedWaveform
    @Published private(set) var progress: Double
    
    @Published private(set) var playbackState: AudioPlayerPlaybackState
    @Published private(set) var didFinishPlayback = false
    /// It's similar to `playbackState`, with the a difference: `.loading`
    /// updates are delayed by a fixed amount of time
    @Published private(set) var playerButtonPlaybackState: AudioPlayerPlaybackState
    @Published private(set) var playbackSpeed: AudioPlaybackSpeed
    
    private weak var audioPlayer: AudioPlayerProtocol?
    private var audioPlayerSubscription: AnyCancellable?
    private var playbackStateSubscription: AnyCancellable?
    private var displayLink: CADisplayLink?
    private var lastNowPlayingInfoUpdate: CFTimeInterval = 0
    private var lastProgressPublishTime: CFTimeInterval = 0
    private var lastPublishedProgress: Double = -1
    private var retainedMediaFileHandle: MediaFileHandleProxy?
    
    /// The file url that the last player attached to this object has loaded.
    /// The file url persists even if the AudioPlayer will be detached later.
    private(set) var fileURL: URL?
    
    var showProgressIndicator: Bool {
        progress > 0
    }
    
    var isAttached: Bool {
        audioPlayer != nil
    }
    
    var isPublishingProgress: Bool {
        displayLink != nil
    }

    /// Shared decoder for video notes. Nil for voice and music.
    var playbackPlayer: AVPlayer? {
        audioPlayer?.playbackPlayer
    }
    
    init(id: AudioPlayerStateIdentifier, title: String,
         duration: Double,
         waveform: EstimatedWaveform? = nil,
         progress: Double = 0.0,
         playbackSpeed: AudioPlaybackSpeed = .default,
         playbackSpeedPublisher: AnyPublisher<AudioPlaybackSpeed, Never>? = nil) {
        self.id = id
        self.title = title
        self.duration = duration
        self.waveform = waveform ?? EstimatedWaveform(data: [])
        self.progress = progress
        self.playbackSpeed = playbackSpeed
        lastPublishedProgress = progress
        playbackState = .stopped
        playerButtonPlaybackState = .stopped
        playbackSpeedPublisher?.assign(to: &$playbackSpeed)
        setupPlaybackStateSubscription()
    }
    
    deinit {
        displayLink?.invalidate()
        displayLink = nil
    }
    
    func updateState(progress: Double) async {
        let progress = max(0.0, min(progress, 1.0))
        self.progress = progress
        lastPublishedProgress = progress
        if let audioPlayer {
            var shouldResumeProgressPublishing = false
            if audioPlayer.state == .playing {
                shouldResumeProgressPublishing = true
                stopPublishProgress()
            }
            await audioPlayer.seek(to: progress)
            if shouldResumeProgressPublishing, audioPlayer.state == .playing {
                startPublishProgress()
            }
        }
    }
    
    func attachAudioPlayer(_ audioPlayer: AudioPlayerProtocol) {
        if self.audioPlayer != nil {
            detachAudioPlayer()
        }
        playbackState = .loading
        self.audioPlayer = audioPlayer
        subscribeToAudioPlayer(audioPlayer: audioPlayer)
        setPlaybackSpeed(playbackSpeed)
    }
    
    func detachAudioPlayer() {
        audioPlayer?.stop()
        stopPublishProgress()
        audioPlayerSubscription = nil
        audioPlayer = nil
        retainedMediaFileHandle = nil
        playbackState = .stopped
    }
    
    /// Clears seek position without detaching — used when starting the same item from the beginning.
    func prepareForRestart() {
        progress = 0.0
        lastPublishedProgress = 0.0
        didFinishPlayback = false
    }

    /// Stops playback, unloads the media, and clears progress so the next play starts from the beginning.
    /// Reserved for dismissing the compact player (X), not mid-playlist switches.
    func stopAndReset() {
        stopPublishProgress()
        audioPlayerSubscription = nil
        // Full reset (not just stop) so the same source is reloaded from 0 next time.
        audioPlayer?.reset()
        audioPlayer = nil
        retainedMediaFileHandle = nil
        progress = 0.0
        lastPublishedProgress = 0.0
        didFinishPlayback = false
        playbackState = .stopped
        playerButtonPlaybackState = .stopped
    }

    /// Stops playback without deactivating the shared audio session (for camera/mic handoff).
    func stopAndUnloadForCapture() {
        stopPublishProgress()
        audioPlayerSubscription = nil
        audioPlayer?.unloadForCaptureHandoff()
        audioPlayer = nil
        retainedMediaFileHandle = nil
        progress = 0.0
        lastPublishedProgress = 0.0
        didFinishPlayback = false
        playbackState = .stopped
        playerButtonPlaybackState = .stopped
    }

    func togglePlayback() {
        guard let audioPlayer else { return }
        if playbackState == .playing {
            audioPlayer.pause()
        } else {
            audioPlayer.play()
        }
    }

    /// Pauses without resetting progress — used when feed video takes over audio output.
    func pausePlayback() {
        guard playbackState == .playing || isPublishingProgress else { return }
        stopPublishProgress()
        audioPlayer?.pause()
        playbackState = .readyToPlay
        playerButtonPlaybackState = .readyToPlay
    }

    func retainMediaFileHandle(_ handle: MediaFileHandleProxy?) {
        retainedMediaFileHandle = handle
    }
    
    func reportError() {
        playbackState = .error
    }
    
    func setPlaybackSpeed(_ speed: AudioPlaybackSpeed) {
        playbackSpeed = speed
        audioPlayer?.setPlaybackSpeed(speed.rawValue)
    }
    
    // MARK: - Private
    
    private func subscribeToAudioPlayer(audioPlayer: AudioPlayerProtocol) {
        audioPlayerSubscription = audioPlayer.actions
            .receive(on: DispatchQueue.main)
            .sink { [weak self] action in
                guard let self else {
                    return
                }
                Task {
                    await self.handleAudioPlayerAction(action)
                }
            }
    }
    
    private func handleAudioPlayerAction(_ action: AudioPlayerAction) async {
        switch action {
        case .didStartLoading:
            didFinishPlayback = false
            playbackState = .loading
        case .didFinishLoading:
            if let audioPlayerDuration = audioPlayer?.duration, audioPlayerDuration != duration {
                MXLog.info("updating duration: \(duration) -> \(audioPlayerDuration)")
                duration = audioPlayerDuration
            }
            fileURL = audioPlayer?.playbackURL
            // Actions are handled on unstructured Tasks — loading can finish after play started.
            if playbackState != .playing {
                playbackState = .readyToPlay
            }
        case .didStartPlaying:
            didFinishPlayback = false
            if let audioPlayer {
                await restoreAudioPlayerState(audioPlayer: audioPlayer)
            }
            startPublishProgress()
            playbackState = .playing
            setUpRemoteCommandCenter()
        case .didPausePlaying:
            didFinishPlayback = false
            stopPublishProgress()
            playbackState = .stopped
        case .didStopPlaying:
            didFinishPlayback = false
            playbackState = .stopped
            stopPublishProgress()
            tearDownRemoteCommandCenter()
        case .didFinishPlaying:
            didFinishPlayback = true
            playbackState = .stopped
            progress = 0.0
            lastPublishedProgress = 0.0
            stopPublishProgress()
            tearDownRemoteCommandCenter()
        case .didFailWithError:
            didFinishPlayback = false
            stopPublishProgress()
            playbackState = .error
        }
    }
    
    private func startPublishProgress() {
        if displayLink != nil {
            stopPublishProgress()
        }
        lastProgressPublishTime = 0
        displayLink = CADisplayLink(target: self, selector: #selector(updateProgress))
        // Keep the waveform moving without driving SwiftUI/table layout at display refresh.
        displayLink?.preferredFrameRateRange = .init(minimum: 2, maximum: 4, preferred: 4)
        SetkaDecorativeVideoGate.beginPlayback()
        displayLink?.add(to: .main, forMode: .default)
    }
    
    // periphery:ignore:parameters displayLink - required for objc selector
    @objc private func updateProgress(displayLink: CADisplayLink) {
        if let currentTime = audioPlayer?.currentTime, duration > 0 {
            let next = min(max(currentTime / duration, 0), 1)
            let now = CACurrentMediaTime()
            let delta = abs(next - lastPublishedProgress)
            if delta < 0.01, now - lastProgressPublishTime < 0.12, next < 0.999 {
                // Skip sub-pixel progress that would relayout the timeline cell.
            } else {
                lastPublishedProgress = next
                lastProgressPublishTime = now
                progress = next
            }
        }
        
        // Now Playing metadata does not need frame-rate updates.
        let now = CACurrentMediaTime()
        if now - lastNowPlayingInfoUpdate >= 1.0 {
            lastNowPlayingInfoUpdate = now
            updateNowPlayingInfoCenter()
        }
    }
    
    private func stopPublishProgress() {
        let wasPublishing = displayLink != nil
        displayLink?.invalidate()
        displayLink = nil
        if wasPublishing {
            SetkaDecorativeVideoGate.endPlayback()
        }
    }
    
    private func restoreAudioPlayerState(audioPlayer: AudioPlayerProtocol) async {
        await audioPlayer.seek(to: progress)
    }
    
    private func setupPlaybackStateSubscription() {
        playbackStateSubscription = $playbackState
            .map { state in
                switch state {
                case .loading:
                    return Just(state)
                        .delay(for: .seconds(2), scheduler: RunLoop.main)
                        .eraseToAnyPublisher()
                case .playing, .stopped, .error, .readyToPlay:
                    return Just(state)
                        .eraseToAnyPublisher()
                }
            }
            .switchToLatest()
            .removeDuplicates()
            .weakAssign(to: \.playerButtonPlaybackState, on: self)
    }
    
    private func setUpRemoteCommandCenter() {
        UIApplication.shared.beginReceivingRemoteControlEvents()
        
        let commandCenter = MPRemoteCommandCenter.shared()
        
        commandCenter.playCommand.isEnabled = true
        commandCenter.playCommand.removeTarget(nil)
        commandCenter.playCommand.addTarget { [weak self] _ in
            guard let audioPlayer = self?.audioPlayer else {
                return MPRemoteCommandHandlerStatus.commandFailed
            }
            
            audioPlayer.play()
            
            return MPRemoteCommandHandlerStatus.success
        }
        
        commandCenter.pauseCommand.isEnabled = true
        commandCenter.pauseCommand.removeTarget(nil)
        commandCenter.pauseCommand.addTarget { [weak self] _ in
            guard let audioPlayer = self?.audioPlayer else {
                return MPRemoteCommandHandlerStatus.commandFailed
            }
            
            audioPlayer.pause()
            
            return MPRemoteCommandHandlerStatus.success
        }
        
        commandCenter.skipForwardCommand.isEnabled = true
        commandCenter.skipForwardCommand.removeTarget(nil)
        commandCenter.skipForwardCommand.addTarget { [weak self] event in
            guard let audioPlayer = self?.audioPlayer, let skipEvent = event as? MPSkipIntervalCommandEvent else {
                return MPRemoteCommandHandlerStatus.commandFailed
            }
            
            Task {
                await audioPlayer.seek(to: audioPlayer.currentTime + skipEvent.interval)
            }
            
            return MPRemoteCommandHandlerStatus.success
        }
        
        commandCenter.skipBackwardCommand.isEnabled = true
        commandCenter.skipBackwardCommand.removeTarget(nil)
        commandCenter.skipBackwardCommand.addTarget { [weak self] event in
            guard let audioPlayer = self?.audioPlayer, let skipEvent = event as? MPSkipIntervalCommandEvent else {
                return MPRemoteCommandHandlerStatus.commandFailed
            }
            
            Task {
                await audioPlayer.seek(to: audioPlayer.currentTime - skipEvent.interval)
            }
            
            return MPRemoteCommandHandlerStatus.success
        }
    }
    
    private func tearDownRemoteCommandCenter() {
        UIApplication.shared.endReceivingRemoteControlEvents()
        
        let nowPlayingInfoCenter = MPNowPlayingInfoCenter.default()
        nowPlayingInfoCenter.nowPlayingInfo = nil
        nowPlayingInfoCenter.playbackState = .stopped
        
        let commandCenter = MPRemoteCommandCenter.shared()
        commandCenter.playCommand.isEnabled = false
        commandCenter.playCommand.removeTarget(nil)
        commandCenter.pauseCommand.isEnabled = false
        commandCenter.pauseCommand.removeTarget(nil)
        commandCenter.skipForwardCommand.isEnabled = false
        commandCenter.skipForwardCommand.removeTarget(nil)
        commandCenter.skipBackwardCommand.isEnabled = false
        commandCenter.skipBackwardCommand.removeTarget(nil)
    }
    
    private func updateNowPlayingInfoCenter() {
        guard let audioPlayer else {
            return
        }
        
        let nowPlayingInfoCenter = MPNowPlayingInfoCenter.default()
        nowPlayingInfoCenter.nowPlayingInfo = [MPMediaItemPropertyTitle: title,
                                               MPMediaItemPropertyPlaybackDuration: audioPlayer.duration as Any,
                                               MPNowPlayingInfoPropertyElapsedPlaybackTime: audioPlayer.currentTime as Any]
    }
}

extension AudioPlayerState: Equatable {
    nonisolated static func == (lhs: AudioPlayerState, rhs: AudioPlayerState) -> Bool {
        lhs.id == rhs.id
    }
}
