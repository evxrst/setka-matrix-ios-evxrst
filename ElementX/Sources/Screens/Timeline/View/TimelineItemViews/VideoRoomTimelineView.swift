//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import AVFoundation
import Combine
import Compound
import SwiftUI
import UIKit

struct VideoRoomTimelineView: View {
    @Environment(\.timelineContext) private var context
    @Environment(\.compactMediaPlayer) private var compactMediaPlayer
    let timelineItem: VideoRoomTimelineItem
    var playerState: AudioPlayerState?
    @State private var videoNotePlaybackState: AudioPlayerPlaybackState = .stopped
    @State private var isVideoNoteExpanded = false
    
    private var hasMediaCaption: Bool {
        timelineItem.content.caption != nil
    }

    private var isVideoNote: Bool {
        SetkaTimelineHelper.isVideoNote(filename: timelineItem.content.filename)
    }

    private var isChannelMainFeed: Bool {
        context?.viewState.isSetkaChannel == true && context?.viewState.timelineKind.isThread != true
    }

    private var captionTrailingReservedSize: CGSize {
        isChannelMainFeed ? .zero : timelineItem.trailingReservedSize
    }

    private var isVideoNotePlaying: Bool {
        switch videoNotePlaybackState {
        case .playing, .loading:
            return true
        case .readyToPlay, .stopped, .error:
            return false
        }
    }

    var body: some View {
        TimelineStyler(timelineItem: timelineItem) {
            VStack(alignment: .leading, spacing: 6) {
                mediaViewWithStateObserver
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(isVideoNote ? UntranslatedL10n.commonVideoMessage : L10n.commonVideo)

                if let attributedCaption = timelineItem.content.formattedCaption {
                    FormattedBodyText(attributedString: attributedCaption,
                                      trailingReservedSize: captionTrailingReservedSize,
                                      boostFontSize: timelineItem.shouldBoost)
                } else if let caption = timelineItem.content.caption {
                    FormattedBodyText(text: caption,
                                      trailingReservedSize: captionTrailingReservedSize,
                                      boostFontSize: timelineItem.shouldBoost)
                }
            }
        }
    }

    @ViewBuilder
    private var channelVideoThumbnail: some View {
        let imageInfo = timelineItem.content.thumbnailInfo
        let metrics = SetkaChannelMediaFrameMetrics.resolve(imageInfo: imageInfo)

        if metrics.needsSideFill, let thumbnailSource = imageInfo?.source {
            LoadableImage(mediaSource: thumbnailSource,
                          mediaType: .timelineItem(uniqueID: timelineItem.id.uniqueID),
                          blurhash: timelineItem.content.blurhash,
                          size: imageInfo?.size,
                          mediaProvider: context?.mediaProvider) { imageView in
                AnyView(SetkaChannelFilledMediaLayout(metrics: metrics,
                                                      cornerRadius: hasMediaCaption ? 6 : 0,
                                                      foreground: AnyView(imageView.overlay { playIcon })))
            } placeholder: {
                RoundedRectangle(cornerRadius: hasMediaCaption ? 6 : 0, style: .continuous)
                    .fill(Color.compound.bgSubtlePrimary)
                    .frame(width: metrics.width, height: metrics.height)
                    .overlay { playIcon }
            }
        } else {
            thumbnail
                .frame(width: metrics.width, height: metrics.height)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: hasMediaCaption ? 6 : 0))
        }
    }
    
    @ViewBuilder
    private var mediaView: some View {
        if isVideoNote {
            videoNoteMediaView
                .setkaVideoNoteCircle(isExpanded: isVideoNoteExpanded)
                .onTapGesture {
                    setVideoNoteExpanded(true)
                    context?.send(viewAction: .handleAudioPlayerAction(.playPause(itemID: timelineItem.id)))
                }
        } else if isChannelMainFeed {
            channelVideoThumbnail
                .onTapGesture {
                    context?.send(viewAction: .mediaTapped(itemID: timelineItem.id))
                }
        } else {
            thumbnail
                .timelineMediaFrame(imageInfo: timelineItem.content.thumbnailInfo)
                .clipShape(RoundedRectangle(cornerRadius: hasMediaCaption ? 6 : 0))
                .onTapGesture {
                    context?.send(viewAction: .mediaTapped(itemID: timelineItem.id))
                }
        }
    }
    
    private var videoNoteMediaView: some View {
        ZStack {
            thumbnail

            if isVideoNotePlaying, let playbackPlayer = playerState?.playbackPlayer {
                InlineVideoPreviewView(player: playbackPlayer)
                    .transition(.opacity.animation(.easeInOut(duration: 0.2)))
            }
        }
    }
    
    private var compactPlayerItem: CompactMediaPlayerItem {
        let eventID = timelineItem.id.eventID ?? timelineItem.id.uniqueID.value
        return CompactMediaPlayerItem(id: eventID,
                                      title: SetkaTimelineHelper.displayName(filename: timelineItem.content.filename,
                                                                             caption: timelineItem.content.caption),
                                      senderName: timelineItem.sender.displayName ?? timelineItem.sender.id,
                                      type: .videoNote,
                                      duration: timelineItem.content.videoInfo.duration,
                                      timelineItemID: timelineItem.id)
    }
    
    @ViewBuilder
    var thumbnail: some View {
        if let thumbnailSource = timelineItem.content.thumbnailInfo?.source {
            LoadableImage(mediaSource: thumbnailSource,
                          mediaType: .timelineItem(uniqueID: timelineItem.id.uniqueID),
                          blurhash: timelineItem.content.blurhash,
                          size: timelineItem.content.thumbnailInfo?.size,
                          mediaProvider: context?.mediaProvider) { imageView in
                imageView
                    .overlay { playIcon }
            } placeholder: {
                placeholder
            }
        } else if isVideoNote {
            LoadableImage(mediaSource: timelineItem.content.videoInfo.source,
                          mediaType: .timelineItem(uniqueID: timelineItem.id.uniqueID),
                          blurhash: timelineItem.content.blurhash,
                          size: timelineItem.content.videoInfo.size,
                          mediaProvider: context?.mediaProvider) { imageView in
                imageView
                    .overlay { playIcon }
            } placeholder: {
                placeholder
            }
        } else {
            placeholder
                .overlay { playIcon }
        }
    }
    
    var playIcon: some View {
        Image(systemName: isVideoNotePlaying ? "pause.fill" : "play.fill")
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(.compound.iconPrimary)
            .padding(13)
            .background {
                ZStack {
                    Circle().fill(.compound.bgSubtleSecondary)
                    Circle().stroke(.compound.borderInteractiveSecondary)
                }
            }
    }
    
    var placeholder: some View {
        Rectangle()
            .foregroundStyle(timelineItem.isOutgoing ? .compound._bgBubbleOutgoing : .compound._bgBubbleIncoming)
            .opacity(0.3)
    }
    
    @ViewBuilder
    private var mediaViewWithStateObserver: some View {
        if let playerState {
            mediaView
                .onAppear {
                    guard isVideoNote,
                          playerState.playbackState == .playing,
                          let compactMediaPlayer else { return }
                    let playlist = context?.viewState.compactMediaPlaylist ?? [compactPlayerItem]
                    if let roomID = context?.viewState.roomID {
                        CompactMediaPlayerPlaybackBridge.shared.playbackStarted(inRoom: roomID)
                    }
                    compactMediaPlayer.show(for: playerState, playlist: playlist)
                }
                .onReceive(playerState.$playbackState) { newState in
                    guard isVideoNote,
                          newState == .playing,
                          let compactMediaPlayer else { return }
                    let playlist = context?.viewState.compactMediaPlaylist ?? [compactPlayerItem]
                    if let roomID = context?.viewState.roomID {
                        CompactMediaPlayerPlaybackBridge.shared.playbackStarted(inRoom: roomID)
                    }
                    compactMediaPlayer.show(for: playerState, playlist: playlist)
                }
                .onReceive(playerState.$playerButtonPlaybackState) { newState in
                    videoNotePlaybackState = newState
                    updateVideoNoteExpansion(for: newState)
                }
                .onReceive(playerState.$playbackState) { newState in
                    videoNotePlaybackState = newState
                    updateVideoNoteExpansion(for: newState)
                }
                .onReceive(playerState.$didFinishPlayback) { didFinish in
                    guard didFinish else { return }
                    setVideoNoteExpanded(false)
                }
                .onReceive(compactMediaPlayerVisibilityPublisher) { isVisible in
                    guard !isVisible else { return }
                    setVideoNoteExpanded(false)
                }
                .onReceive(NotificationCenter.default.publisher(for: .setkaPrepareVideoNoteRecording)) { _ in
                    setVideoNoteExpanded(false)
                }
        } else {
            mediaView
        }
    }
    
    private var compactMediaPlayerVisibilityPublisher: AnyPublisher<Bool, Never> {
        if let compactMediaPlayer {
            return compactMediaPlayer.$isVisible.eraseToAnyPublisher()
        }
        return Just(false).eraseToAnyPublisher()
    }
    
    private func setVideoNoteExpanded(_ expanded: Bool) {
        guard isVideoNoteExpanded != expanded else { return }
        withAnimation(expanded ? SetkaVideoNoteCircleStyle.expandAnimation : SetkaVideoNoteCircleStyle.collapseAnimation) {
            isVideoNoteExpanded = expanded
        }
    }

    private func updateVideoNoteExpansion(for playbackState: AudioPlayerPlaybackState) {
        guard isVideoNote else { return }
        switch playbackState {
        case .playing, .loading:
            setVideoNoteExpanded(true)
        case .readyToPlay, .stopped, .error:
            break
        }
    }
}

private struct InlineVideoPreviewView: UIViewRepresentable {
    let player: AVPlayer
    
    func makeUIView(context: Context) -> PlayerLayerContainerView {
        let view = PlayerLayerContainerView()
        view.playerLayer.videoGravity = .resizeAspectFill
        view.playerLayer.player = player
        return view
    }
    
    func updateUIView(_ uiView: PlayerLayerContainerView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }
}

private final class PlayerLayerContainerView: UIView {
    override class var layerClass: AnyClass {
        AVPlayerLayer.self
    }

    var playerLayer: AVPlayerLayer {
        guard let playerLayer = layer as? AVPlayerLayer else {
            fatalError("Expected AVPlayerLayer backing layer")
        }
        return playerLayer
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        playerLayer.frame = bounds
    }
}

struct VideoRoomTimelineView_Previews: PreviewProvider, TestablePreview {
    static let viewModel = TimelineViewModel.mock
    
    static var previews: some View {
        ScrollView {
            VStack(spacing: 20.0) {
                VideoRoomTimelineView(timelineItem: makeTimelineItem())
                VideoRoomTimelineView(timelineItem: makeTimelineItem(isEdited: true))
                
                // Blurhash item?
                
                VideoRoomTimelineView(timelineItem: makeTimelineItem(caption: "This is a great video 😎"))
                VideoRoomTimelineView(timelineItem: makeTimelineItem(caption: "This is a great video with a really long multiline caption",
                                                                     isEdited: true))
            }
        }
        .environmentObject(viewModel.context)
        .environment(\.timelineContext, viewModel.context)
        .previewLayout(.fixed(width: 390, height: 975))
        .padding(.bottom, 20)
    }
    
    private static func makeTimelineItem(caption: String? = nil, isEdited: Bool = false) -> VideoRoomTimelineItem {
        VideoRoomTimelineItem(id: .randomEvent,
                              timestamp: .mock,
                              isOutgoing: false,
                              isEditable: false,
                              canBeRepliedTo: true,
                              sender: .init(id: "Bob"),
                              content: .init(filename: "video.mp4",
                                             caption: caption,
                                             videoInfo: .mockVideo,
                                             thumbnailInfo: .mockVideoThumbnail,
                                             blurhash: "L%KUc%kqS$RP?Ks,WEf8OlrqaekW"),
                              properties: .init(isEdited: isEdited))
    }
}
