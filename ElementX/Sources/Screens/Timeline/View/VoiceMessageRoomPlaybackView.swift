//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import DSWaveformImage
import DSWaveformImageViews
import SwiftUI

struct VoiceMessageRoomPlaybackView: View {
    let playerState: AudioPlayerState
    @ScaledMetric private var waveformLineWidth = 2.0
    @ScaledMetric private var waveformLinePadding = 2.0
    @GestureState var isDragging = false
    
    let onPlayPause: () -> Void
    let onSeek: (Double) -> Void
    let onScrubbing: (Bool) -> Void
    let onPlaybackSpeedChange: () -> Void
    
    var body: some View {
        HStack(spacing: 8) {
            VoiceMessagePlaybackControls(playerState: playerState,
                                         onPlayPause: onPlayPause,
                                         onPlaybackSpeedChange: onPlaybackSpeedChange)
            VoiceMessageWaveformTrack(playerState: playerState,
                                      lineWidth: waveformLineWidth,
                                      linePadding: waveformLinePadding,
                                      isDragging: $isDragging,
                                      onSeek: onSeek)
        }
        .padding(.leading, 2)
        .padding(.trailing, 8)
        .onChange(of: isDragging) { _, newValue in
            onScrubbing(newValue)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(VoiceMessagePlaybackTime.accessibilityLabel(for: playerState))
    }
}

private struct VoiceMessagePlaybackControls: View {
    @ObservedObject var playerState: AudioPlayerState
    let onPlayPause: () -> Void
    let onPlaybackSpeedChange: () -> Void
    
    var body: some View {
        HStack(spacing: 8) {
            VoiceMessageButton(state: .init(playerState.playerButtonPlaybackState),
                               size: .medium,
                               action: onPlayPause)
            VStack(spacing: 2) {
                PlaybackSpeedButton(speed: playerState.playbackSpeed,
                                    onTap: onPlaybackSpeedChange)
                Text(VoiceMessagePlaybackTime.timeLabel(for: playerState))
                    .lineLimit(1)
                    .font(.compound.bodyXSSemibold)
                    .foregroundColor(.compound.textSecondary)
                    .monospacedDigit()
                    .fixedSize(horizontal: true, vertical: true)
            }
        }
    }
}

private struct VoiceMessageWaveformTrack: View {
    @ObservedObject var playerState: AudioPlayerState
    let lineWidth: CGFloat
    let linePadding: CGFloat
    var isDragging: GestureState<Bool>
    let onSeek: (Double) -> Void
    
    var body: some View {
        waveform
            .waveformInteraction(isDragging: isDragging,
                                 progress: playerState.progress,
                                 showCursor: playerState.showProgressIndicator,
                                 onSeek: onSeek)
    }
    
    @ViewBuilder
    private var waveform: some View {
        if let url = playerState.fileURL {
            VoiceMessageCachedWaveform(url: url, lineWidth: lineWidth, linePadding: linePadding)
                .equatable()
                .progressMask(progress: playerState.progress)
        } else {
            EstimatedWaveformView(lineWidth: lineWidth,
                                  linePadding: linePadding,
                                  waveform: playerState.waveform,
                                  progress: playerState.progress)
        }
    }
}

private struct VoiceMessageCachedWaveform: View, Equatable {
    let url: URL
    let lineWidth: CGFloat
    let linePadding: CGFloat
    
    var body: some View {
        WaveformView(audioURL: url,
                     configuration: .init(style: .striped(.init(color: .black, width: lineWidth, spacing: linePadding)),
                                          verticalScalingFactor: 1.0)) {
            Color.clear
        }
    }
}

@MainActor
private enum VoiceMessagePlaybackTime {
    static func durationString(for playerState: AudioPlayerState) -> String {
        let duration = Date(timeIntervalSinceReferenceDate: playerState.duration)
        return if playerState.duration >= 600 {
            DateFormatter.longElapsedTimeFormatter.string(from: duration)
        } else {
            DateFormatter.elapsedTimeFormatter.string(from: duration)
        }
    }
    
    static func timeLabel(for playerState: AudioPlayerState) -> String {
        let percent = playerState.progress > 0.0 ? playerState.progress : 1.0
        let elapsed = Date(timeIntervalSinceReferenceDate: playerState.duration * percent)
        if playerState.duration >= 600 {
            return DateFormatter.longElapsedTimeFormatter.string(from: elapsed)
        } else {
            return DateFormatter.elapsedTimeFormatter.string(from: elapsed)
        }
    }
    
    static func accessibilityLabel(for playerState: AudioPlayerState) -> String {
        if playerState.progress > 0.0 {
            L10n.a11yPausedVoiceMessage(durationString(for: playerState), timeLabel(for: playerState))
        } else {
            L10n.a11yVoiceMessage(durationString(for: playerState))
        }
    }
}

private extension DateFormatter {
    static let elapsedTimeFormatter: DateFormatter = {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "m:ss"
        return dateFormatter
    }()
    
    static let longElapsedTimeFormatter: DateFormatter = {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "mm:ss"
        return dateFormatter
    }()
}

struct VoiceMessageRoomPlaybackView_Previews: PreviewProvider, TestablePreview {
    static let waveform = EstimatedWaveform(data: [3, 127, 400, 266, 126, 122, 373, 251, 45, 112,
                                                   334, 205, 99, 138, 397, 354, 125, 361, 199, 51,
                                                   294, 131, 19, 2, 3, 3, 1, 2, 0, 0,
                                                   0, 0, 0, 0, 0, 3])
    
    static var playerState = AudioPlayerState(id: .timelineItemIdentifier(.randomEvent),
                                              title: L10n.commonVoiceMessage,
                                              duration: 10.0,
                                              waveform: waveform,
                                              progress: 0.3)
    
    static var previews: some View {
        VoiceMessageRoomPlaybackView(playerState: playerState,
                                     onPlayPause: { },
                                     onSeek: { value in Task { await playerState.updateState(progress: value) } },
                                     onScrubbing: { _ in },
                                     onPlaybackSpeedChange: { })
            .fixedSize(horizontal: false, vertical: true)
    }
}
