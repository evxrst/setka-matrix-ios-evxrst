//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import Foundation
import SwiftUI

struct AudioRoomTimelineView: View {
    @Environment(\.timelineContext) private var context
    @Environment(\.compactMediaPlayer) private var compactMediaPlayer
    @Environment(\.setkaCustomization) private var setkaCustomization
    let timelineItem: AudioRoomTimelineItem
    @ObservedObject var playerState: AudioPlayerState

    private var accentColor: Color {
        setkaCustomization.accentColor ?? Color.compound.textActionAccent
    }

    var body: some View {
        TimelineStyler(timelineItem: timelineItem) {
            VStack(alignment: .leading, spacing: 8) {
                telegramAudioContent
                    .accessibilityLabel(L10n.commonAudio)

                if let formattedCaption = timelineItem.content.formattedCaption {
                    FormattedBodyText(attributedString: formattedCaption,
                                      trailingReservedSize: timelineItem.trailingReservedSize,
                                      boostFontSize: timelineItem.shouldBoost)
                } else if let caption = timelineItem.content.caption {
                    FormattedBodyText(text: caption,
                                      trailingReservedSize: timelineItem.trailingReservedSize,
                                      boostFontSize: timelineItem.shouldBoost)
                }
            }
        }
        .onAppear { showCompactPlayerIfNeeded(playerState.playbackState) }
        .onReceive(playerState.$playbackState) { showCompactPlayerIfNeeded($0) }
    }

    private var telegramAudioContent: some View {
        HStack(alignment: .center, spacing: 10) {
            playPauseButton

            VStack(alignment: .leading, spacing: 4) {
                Text(timelineItem.content.filename)
                    .font(.compound.bodyLGSemibold)
                    .foregroundStyle(.compound.textPrimary)
                    .lineLimit(2)

                progressTrack

                Text(subtitleLabel)
                    .font(.compound.bodySM)
                    .foregroundStyle(.compound.textSecondary)
                    .monospacedDigit()
            }
            .frame(minWidth: 140, maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 2)
    }

    private var playPauseButton: some View {
        Button {
            context?.send(viewAction: .handleAudioPlayerAction(.playPause(itemID: timelineItem.id)))
        } label: {
            ZStack {
                Circle()
                    .fill(accentColor)
                    .frame(width: 44, height: 44)

                if playerState.playerButtonPlaybackState == .loading {
                    ProgressView()
                        .tint(.white)
                } else {
                    CompoundIcon(isPlaying ? \.pauseSolid : \.playSolid,
                                 size: .medium,
                                 relativeTo: .compound.headingLG)
                        .foregroundStyle(.white)
                        .offset(x: isPlaying ? 0 : 1)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPlaying ? L10n.a11yPause : L10n.a11yPlay)
    }

    private var progressTrack: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.compound.borderInteractiveSecondary.opacity(0.55))
                Capsule()
                    .fill(accentColor)
                    .frame(width: max(2, width * displayedProgress), height: 3)
            }
            .frame(height: 3)
            .frame(maxHeight: .infinity, alignment: .center)
            .contentShape(Rectangle())
            .animation(isPlaying ? .linear(duration: 1.0 / 30.0) : nil, value: displayedProgress)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let progress = min(max(value.location.x / width, 0), 1)
                        context?.send(viewAction: .handleAudioPlayerAction(.seek(itemID: timelineItem.id, progress: progress)))
                    }
            )
        }
        .frame(height: 14)
    }

    private var displayedProgress: Double {
        guard playerState.duration > 0 else { return 0 }
        return min(max(playerState.progress, 0), 1)
    }

    private var isPlaying: Bool {
        playerState.playerButtonPlaybackState == .playing
    }

    private var subtitleLabel: String {
        if displayedProgress > 0.001 || isPlaying {
            return "\(formatTime(playerState.duration * displayedProgress)) / \(formatTime(timelineItem.content.duration))"
        }
        if let fileSize = timelineItem.content.fileSize {
            return fileSize.formatted(.byteCount(style: .file))
        }
        return formatTime(timelineItem.content.duration)
    }

    private func formatTime(_ interval: TimeInterval) -> String {
        let duration = Date(timeIntervalSinceReferenceDate: max(interval, 0))
        if interval >= 600 {
            return Self.longElapsedTimeFormatter.string(from: duration)
        }
        return Self.elapsedTimeFormatter.string(from: duration)
    }

    private static let elapsedTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "m:ss"
        return formatter
    }()

    private static let longElapsedTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "mm:ss"
        return formatter
    }()

    private func showCompactPlayerIfNeeded(_ state: AudioPlayerPlaybackState) {
        guard state == .playing, let compactMediaPlayer else { return }
        let eventID = timelineItem.id.eventID ?? timelineItem.id.uniqueID.value
        let item = CompactMediaPlayerItem(id: eventID,
                                          title: timelineItem.content.filename,
                                          senderName: timelineItem.sender.displayName ?? timelineItem.sender.id,
                                          type: .audio,
                                          duration: timelineItem.content.duration,
                                          timelineItemID: timelineItem.id)
        let playlist = context?.viewState.compactMediaPlaylist ?? [item]
        if let roomID = context?.viewState.roomID {
            CompactMediaPlayerPlaybackBridge.shared.playbackStarted(inRoom: roomID)
        }
        compactMediaPlayer.show(for: playerState, playlist: playlist)
    }
}

struct AudioRoomTimelineView_Previews: PreviewProvider, TestablePreview {
    static let viewModel = TimelineViewModel.mock

    static var previews: some View {
        VStack(spacing: 20) {
            AudioRoomTimelineView(timelineItem: makeItem(filename: "audio.ogg",
                                                         fileSize: 2 * 1024 * 1024),
                                  playerState: makePlayerState())

            AudioRoomTimelineView(timelineItem: makeItem(filename: "Best Song Ever.mp3",
                                                         fileSize: 7 * 1024 * 1024,
                                                         caption: "This song rocks!"),
                                  playerState: makePlayerState())
        }
        .environmentObject(viewModel.context)
    }

    static func makeItem(filename: String, fileSize: UInt, caption: String? = nil) -> AudioRoomTimelineItem {
        .init(id: .randomEvent,
              timestamp: .mock,
              isOutgoing: false,
              isEditable: false,
              canBeRepliedTo: true,
              sender: .init(id: "Bob"),
              content: .init(filename: filename,
                             caption: caption,
                             duration: 300,
                             waveform: nil,
                             source: nil,
                             fileSize: fileSize,
                             contentType: nil))
    }

    static func makePlayerState() -> AudioPlayerState {
        AudioPlayerState(id: .timelineItemIdentifier(.randomEvent),
                         title: L10n.commonAudio,
                         duration: 300)
    }
}
