//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation

struct CompactMediaPlayerItem: Identifiable, Equatable {
    let id: String
    let title: String
    let senderName: String
    let type: MediaType
    var duration: TimeInterval = 0
    /// When set, playlist navigation can request playback through the room timeline.
    let timelineItemID: TimelineItemIdentifier?

    enum MediaType: Equatable {
        case audio
        case voiceMessage
        case videoNote
    }

    init(id: String,
         title: String,
         senderName: String,
         type: MediaType,
         duration: TimeInterval = 0,
         timelineItemID: TimelineItemIdentifier? = nil) {
        self.id = id
        self.title = title
        self.senderName = senderName
        self.type = type
        self.duration = duration
        self.timelineItemID = timelineItemID
    }

    static func == (lhs: CompactMediaPlayerItem, rhs: CompactMediaPlayerItem) -> Bool {
        lhs.id == rhs.id
    }
}

/// Playback position lives here so ticks don't invalidate the app root that owns the player model.
@MainActor
final class CompactMediaPlayerClock: ObservableObject {
    @Published var progress: Double = 0
}

@MainActor
class CompactMediaPlayerModel: ObservableObject {
    @Published var currentItem: CompactMediaPlayerItem?
    @Published var isPlaying = false
    /// Not published. UI that draws the position observes `playbackClock`.
    private(set) var progress: Double = 0
    let playbackClock = CompactMediaPlayerClock()
    @Published var playbackSpeed: AudioPlaybackSpeed = .default
    @Published var playlist: [CompactMediaPlayerItem] = []
    @Published var currentIndex = 0
    @Published var isVisible = false
    @Published var isExpanded = false
    @Published var isShowingRoomPlaylist = false

    /// Room timeline plays a timeline item from the start and returns the live player state.
    var playTimelineItemHandler: ((TimelineItemIdentifier) async -> AudioPlayerState?)?
    /// Force-stops active audio in the timeline (even if this model lost the bound state).
    var stopPlaybackHandler: (() -> Void)?
    /// Warms media for playlist timeline items (no playback).
    var preloadTimelineItemsHandler: (([TimelineItemIdentifier]) -> Void)?
    /// Clears retained preload handles when the player is dismissed.
    var clearAudioPreloadHandler: (() -> Void)?
    /// Current room playlist from the timeline, so tracks that arrived during playback are picked up.
    var currentPlaylistHandler: (() -> [CompactMediaPlayerItem])?

    private var observedPlayerState: AudioPlayerState?
    private var playerStateSubscription: AnyCancellable?
    private var progressSubscription: AnyCancellable?
    private var finishPlaybackSubscription: AnyCancellable?
    private var lastObservedProgress: Double = 0
    private var lastPlaybackState: AudioPlayerPlaybackState = .stopped
    private var isAdvancingPlaylist = false
    /// Generation token so late async play handlers don't clobber a newer selection.
    private var playbackGeneration = 0
    private var switchingTask: Task<Void, Never>?
    private var preloadedTimelineIDs = Set<TimelineItemIdentifier.UniqueID>()

    var currentItemDuration: TimeInterval {
        observedPlayerState?.duration ?? currentItem?.duration ?? 0
    }

    var currentTime: TimeInterval {
        progress * currentItemDuration
    }

    var hasRoomPlaylist: Bool {
        playlist.count > 1
    }

    /// Play/pause affordance — mirrors timeline controls and resists stale `.readyToPlay` after `.playing`.
    var showsPauseButton: Bool {
        if let state = observedPlayerState {
            return state.playbackState == .playing
                || state.playerButtonPlaybackState == .playing
                || state.isPublishingProgress
        }
        return isPlaying
    }

    func showsPauseButton(forPlaylistIndex index: Int) -> Bool {
        index == currentIndex && showsPauseButton
    }

    func show(for playerState: AudioPlayerState, playlist: [CompactMediaPlayerItem], deferPlaylistAdvanceReset: Bool = false) {
        if !deferPlaylistAdvanceReset {
            isAdvancingPlaylist = false
        }
        switchingTask?.cancel()
        switchingTask = nil
        observedPlayerState = playerState
        if !playlist.isEmpty {
            if self.playlist.map(\.id) != playlist.map(\.id) {
                preloadedTimelineIDs.removeAll()
            }
            self.playlist = playlist
        }

        let eventId: String
        switch playerState.id {
        case .timelineItemIdentifier(let itemID):
            eventId = itemID.eventID ?? itemID.uniqueID.value
        case .recorderPreview:
            eventId = UUID().uuidString
        }

        if let idx = self.playlist.firstIndex(where: { $0.id == eventId }) {
            currentIndex = idx
        } else if let single = playlist.first {
            // Keep a growing room playlist when a new item starts outside the known set.
            if !self.playlist.contains(where: { $0.id == single.id }) {
                self.playlist.append(single)
            }
            currentIndex = self.playlist.firstIndex { $0.id == single.id } ?? self.playlist.count - 1
        }

        let item = self.playlist.first { $0.id == eventId } ?? CompactMediaPlayerItem(id: eventId,
                                                                                      title: playerState.title,
                                                                                      senderName: "",
                                                                                      type: .voiceMessage,
                                                                                      duration: playerState.duration)
        currentItem = item
        setProgress(playerState.progress)
        lastObservedProgress = playerState.progress
        playbackSpeed = playerState.playbackSpeed
        syncIsPlaying(from: playerState)
        isVisible = true

        subscribeToPlayerState(playerState)
        requestPlaylistPreload(prioritizing: currentIndex)
    }

    func togglePlayPause() {
        guard !isAdvancingPlaylist else { return }

        if let playerState = observedPlayerState, playerState.isAttached {
            playerState.togglePlayback()
            syncIsPlaying(from: playerState)
            return
        }

        if isPlaying {
            stopPlaybackHandler?()
            isPlaying = false
            return
        }

        guard let timelineItemID = currentItem?.timelineItemID, let playTimelineItemHandler else { return }
        MXLog.info("Compact player: play with no bound state — restarting \(timelineItemID)")
        playbackGeneration += 1
        let generation = playbackGeneration
        switchingTask?.cancel()
        isAdvancingPlaylist = true
        isPlaying = true
        switchingTask = Task { @MainActor in
            let state = await playTimelineItemHandler(timelineItemID)
            guard generation == self.playbackGeneration else { return }
            if let state {
                self.show(for: state, playlist: self.playlist)
            } else {
                self.recoverFromFailedSwitch()
            }
        }
    }

    func seek(to progress: Double) {
        Task {
            await observedPlayerState?.updateState(progress: progress)
            self.setProgress(progress)
        }
    }

    func cyclePlaybackSpeed() {
        playbackSpeed = playbackSpeed.next
        observedPlayerState?.setPlaybackSpeed(playbackSpeed)
    }

    func setPlaybackSpeed(_ speed: AudioPlaybackSpeed) {
        playbackSpeed = speed
        observedPlayerState?.setPlaybackSpeed(speed)
    }

    func playItem(at index: Int) {
        guard index >= 0, index < playlist.count else { return }
        let item = playlist[index]

        // Telegram: tap current track toggles pause/play.
        if item.id == currentItem?.id {
            togglePlayPause()
            return
        }

        playbackGeneration += 1
        let generation = playbackGeneration
        switchingTask?.cancel()

        currentIndex = index
        currentItem = item
        setProgress(0)
        lastObservedProgress = 0
        isPlaying = false

        // Soft switch: detach locally only. Do not call stopPlaybackHandler here —
        // it fires async stopAll and races with playFromStart, leaving ghost audio.
        observedPlayerState?.detachAudioPlayer()
        cancelSubscriptions()
        observedPlayerState = nil

        guard let timelineItemID = item.timelineItemID else {
            MXLog.error("Compact player: playlist item \(item.id) has no timelineItemID")
            recoverFromFailedSwitch()
            return
        }
        guard let playTimelineItemHandler else {
            MXLog.error("Compact player: playTimelineItemHandler is nil — cannot switch track")
            recoverFromFailedSwitch()
            return
        }

        isAdvancingPlaylist = true
        isPlaying = true
        switchingTask = Task { @MainActor in
            let state = await playTimelineItemHandler(timelineItemID)
            guard !Task.isCancelled, generation == self.playbackGeneration else { return }

            if let state {
                self.show(for: state, playlist: self.playlist, deferPlaylistAdvanceReset: true)
            } else {
                MXLog.error("Compact player: playFromStart returned no state for \(item.id)")
                self.recoverFromFailedSwitch()
            }

            self.requestPlaylistPreload(prioritizing: index)
        }
    }

    func nextTrack() {
        refreshPlaylistFromTimeline()
        let nextIndex = currentIndex + 1
        guard nextIndex < playlist.count else {
            dismiss()
            return
        }
        playItem(at: nextIndex)
    }

    func previousTrack() {
        if progress > 0.05 {
            seek(to: 0)
            return
        }
        let prevIndex = currentIndex - 1
        guard prevIndex >= 0 else { return }
        playItem(at: prevIndex)
    }

    func toggleRoomPlaylist() {
        guard hasRoomPlaylist else { return }
        isShowingRoomPlaylist.toggle()
    }

    /// Pauses timeline audio but keeps the mini-player visible (feed video / circle took over).
    func pauseForExternalPlayback() {
        guard isVisible else { return }
        guard showsPauseButton || isPlaying else { return }

        if let state = observedPlayerState, state.isAttached {
            state.pausePlayback()
        } else {
            stopPlaybackHandler?()
        }
        isPlaying = false
    }

    func stop() {
        playbackGeneration += 1
        switchingTask?.cancel()
        switchingTask = nil
        observedPlayerState?.stopAndReset()
        // If the compact model lost the bound state, still force-stop shared playback.
        stopPlaybackHandler?()
        clearAudioPreloadHandler?()
        preloadedTimelineIDs.removeAll()
        isPlaying = false
        setProgress(0)
        lastObservedProgress = 0
        lastPlaybackState = .stopped
        currentItem = nil
        playlist = []
        currentIndex = 0
        isVisible = false
        isExpanded = false
        isShowingRoomPlaylist = false
        isAdvancingPlaylist = false
        observedPlayerState = nil
        cancelSubscriptions()
        CompactMediaPlayerPlaybackBridge.shared.release()
    }

    func dismiss() {
        stop()
    }

    // MARK: - Private

    /// Warms the current track and the next few so auto-advance is instant without downloading the whole room.
    private func requestPlaylistPreload(prioritizing index: Int) {
        guard let preloadTimelineItemsHandler, playlist.indices.contains(index) else { return }

        let upcoming = playlist[index..<min(playlist.count, index + 4)]
        let itemIDs = upcoming.compactMap(\.timelineItemID)
            .filter { !preloadedTimelineIDs.contains($0.uniqueID) }
        guard !itemIDs.isEmpty else { return }
        itemIDs.forEach { preloadedTimelineIDs.insert($0.uniqueID) }
        preloadTimelineItemsHandler(itemIDs)
    }

    private func refreshPlaylistFromTimeline() {
        guard let fresh = currentPlaylistHandler?(), let currentID = currentItem?.id,
              let index = fresh.firstIndex(where: { $0.id == currentID }) else {
            return
        }
        if fresh.map(\.id) != playlist.map(\.id) {
            playlist = fresh
        }
        currentIndex = index
    }

    private func recoverFromFailedSwitch() {
        isAdvancingPlaylist = false
        isPlaying = false
        switchingTask?.cancel()
        switchingTask = nil
        observedPlayerState?.detachAudioPlayer()
        observedPlayerState = nil
        stopPlaybackHandler?()
    }

    private func setProgress(_ value: Double) {
        let clamped = min(max(value, 0), 1)
        progress = clamped
        if clamped == 0 || clamped >= 0.999 || abs(clamped - playbackClock.progress) >= 0.01 {
            playbackClock.progress = clamped
        }
    }

    private func cancelSubscriptions() {
        playerStateSubscription?.cancel()
        playerStateSubscription = nil
        finishPlaybackSubscription?.cancel()
        finishPlaybackSubscription = nil
        progressSubscription?.cancel()
        progressSubscription = nil
    }

    private func syncIsPlaying(from state: AudioPlayerState) {
        isPlaying = state.playbackState == .playing
            || state.playerButtonPlaybackState == .playing
            || state.isPublishingProgress
    }

    private func subscribeToPlayerState(_ state: AudioPlayerState) {
        cancelSubscriptions()
        syncIsPlaying(from: state)

        playerStateSubscription = Publishers.CombineLatest(state.$playbackState, state.$playerButtonPlaybackState)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] playbackState, buttonState in
                guard let self else { return }
                lastPlaybackState = playbackState
                switch playbackState {
                case .playing:
                    isPlaying = true
                    isAdvancingPlaylist = false
                    switchingTask?.cancel()
                    switchingTask = nil
                case .stopped:
                    if !isAdvancingPlaylist, !state.isPublishingProgress {
                        isPlaying = false
                    }
                case .readyToPlay:
                    if !isAdvancingPlaylist, !state.isPublishingProgress, buttonState != .playing {
                        isPlaying = false
                    }
                case .loading:
                    if state.isPublishingProgress || buttonState == .playing {
                        isPlaying = true
                    }
                case .error:
                    isPlaying = false
                    isAdvancingPlaylist = false
                    switchingTask?.cancel()
                    switchingTask = nil
                }
            }

        progressSubscription = state.$progress
            .receive(on: DispatchQueue.main)
            .throttle(for: .milliseconds(250), scheduler: RunLoop.main, latest: true)
            .sink { [weak self] progress in
                guard let self else { return }
                lastObservedProgress = progress
                self.setProgress(progress)
            }

        // Ignore the current value on subscribe so a leftover `true` doesn't skip tracks.
        finishPlaybackSubscription = state.$didFinishPlayback
            .receive(on: DispatchQueue.main)
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] didFinish in
                guard let self, didFinish, !isAdvancingPlaylist else { return }
                refreshPlaylistFromTimeline()
                if currentIndex + 1 < playlist.count {
                    nextTrack()
                } else {
                    dismiss()
                }
            }
    }
}
