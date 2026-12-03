//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

/// Keeps room timeline playback wired to the global compact player after leaving the room
/// (Telegram-style mini-player on the chats list).
///
/// Handlers are bound to the room whose timeline started playback, not the last room opened,
/// otherwise opening another chat while the mini-player plays makes next/previous look up
/// events in the wrong timeline and silently fail.
@MainActor
final class CompactMediaPlayerPlaybackBridge {
    static let shared = CompactMediaPlayerPlaybackBridge()

    private final class WeakTimeline {
        weak var value: AnyObject?
        init(_ value: TimelineViewModelProtocol) {
            self.value = value as AnyObject
        }

        var timelineViewModel: TimelineViewModelProtocol? {
            value as? TimelineViewModelProtocol
        }
    }

    private weak var player: CompactMediaPlayerModel?
    /// Open rooms, held weakly — their coordinators own the view models.
    private var registeredRooms: [String: WeakTimeline] = [:]
    /// Strongly retained so playback survives the room screen being popped.
    private var playbackTimelineViewModel: TimelineViewModelProtocol?
    private var playbackRoomID: String?

    private init() { }

    func bind(_ player: CompactMediaPlayerModel) {
        self.player = player
        if playbackTimelineViewModel != nil {
            applyHandlers()
        }
    }

    /// True while the mini-player is on-screen — room leave must not stopAll/dismiss.
    var shouldRetainPlayback: Bool {
        player?.isVisible == true
    }

    func registerRoom(_ roomID: String, timelineViewModel: TimelineViewModelProtocol) {
        registeredRooms[roomID] = WeakTimeline(timelineViewModel)
        // Re-entering the playing room (or nothing playing yet): bind to the fresh timeline.
        if playbackRoomID == roomID || player?.isVisible != true {
            activate(roomID: roomID, timelineViewModel: timelineViewModel)
        }
    }

    /// Shows the mini-player for a timeline item that was started outside the chat bubble.
    func present(playerState: AudioPlayerState, playlist: [CompactMediaPlayerItem]) {
        player?.show(for: playerState, playlist: playlist)
    }

    /// Called by timeline media views when playback starts, so the player follows that room.
    func playbackStarted(inRoom roomID: String) {
        guard playbackRoomID != roomID, let timelineViewModel = registeredRooms[roomID]?.timelineViewModel else { return }
        activate(roomID: roomID, timelineViewModel: timelineViewModel)
    }

    /// Called when the room screen coordinator is torn down (user navigated back to chats).
    func roomCoordinatorWillDeinit(roomID: String, timelineViewModel: TimelineViewModelProtocol) {
        if registeredRooms[roomID]?.value == nil || registeredRooms[roomID]?.value === (timelineViewModel as AnyObject) {
            registeredRooms[roomID] = nil
        }
        guard playbackRoomID == roomID, player?.isVisible != true else { return }
        release()
    }

    func release() {
        playbackTimelineViewModel = nil
        playbackRoomID = nil
        player?.playTimelineItemHandler = nil
        player?.stopPlaybackHandler = nil
        player?.preloadTimelineItemsHandler = nil
        player?.clearAudioPreloadHandler = nil
        player?.currentPlaylistHandler = nil
    }

    // MARK: - Private

    private func activate(roomID: String, timelineViewModel: TimelineViewModelProtocol) {
        playbackRoomID = roomID
        playbackTimelineViewModel = timelineViewModel
        applyHandlers()
    }

    private func applyHandlers() {
        guard let player, let timelineViewModel = playbackTimelineViewModel else { return }
        let context = timelineViewModel.context

        player.playTimelineItemHandler = { itemID in
            await context.viewState.playAudioFromStart?(itemID)
        }
        player.stopPlaybackHandler = {
            context.send(viewAction: .handleAudioPlayerAction(.stopAll))
        }
        player.preloadTimelineItemsHandler = { itemIDs in
            context.send(viewAction: .handleAudioPlayerAction(.preload(itemIDs: itemIDs)))
        }
        player.clearAudioPreloadHandler = {
            context.send(viewAction: .handleAudioPlayerAction(.clearPreload))
        }
        player.currentPlaylistHandler = {
            context.viewState.compactMediaPlaylist
        }
    }
}
