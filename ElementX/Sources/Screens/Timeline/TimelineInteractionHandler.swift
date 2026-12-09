//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import AVFoundation
import Combine
import UIKit

enum TimelineInteractionHandlerAction {
    case composer(action: TimelineComposerAction)
    
    case displayEmojiPicker(itemID: TimelineItemIdentifier, selectedEmojis: Set<String>)
    case displayReportContent(itemID: TimelineItemIdentifier, senderID: String)
    case displayMessageForwarding(itemID: TimelineItemIdentifier)
    case displayMediaUploadPreviewScreen(mediaURLs: [URL])
    case displayEditPollForm(eventID: String, poll: Poll)
    
    case showActionMenu(TimelineItemActionMenuInfo)
    case showDebugInfo(TimelineItemDebugInfo)
    
    case displayAudioRecorderPermissionError
    case displayErrorToast(String)
    
    case viewInRoomTimeline(eventID: String)
    case displayThread(itemID: TimelineItemIdentifier)
    case showTranslation(text: String)
}

/// The interaction handler groups logic for dealing with various actions the user can take on a timeline's
/// view that would've normally been part of the ``TimelineViewModel``
@MainActor
class TimelineInteractionHandler {
    private let roomProxy: JoinedRoomProxyProtocol
    private let timelineController: TimelineControllerProtocol
    private let userSession: UserSessionProtocol
    private let mediaPlayerProvider: MediaPlayerProviderProtocol
    private let voiceMessageRecorder: VoiceMessageRecorderProtocol
    private let userIndicatorController: UserIndicatorControllerProtocol
    private let appMediator: AppMediatorProtocol
    private let appSettings: AppSettings
    private let analyticsService: AnalyticsServiceProtocol
    private let emojiProvider: EmojiProviderProtocol
    private let linkMetadataProvider: LinkMetadataProviderProtocol
    private let timelineControllerFactory: TimelineControllerFactoryProtocol
    private let pollInteractionHandler: PollInteractionHandlerProtocol
    
    private let actionsSubject: PassthroughSubject<TimelineInteractionHandlerAction, Never> = .init()
    var actions: AnyPublisher<TimelineInteractionHandlerAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    private var voiceMessageRecorderObserver: AnyCancellable? {
        didSet {
            appMediator.setIdleTimerDisabled(voiceMessageRecorderObserver != nil)
        }
    }
    
    private var resumeVoiceMessagePlaybackAfterScrubbing = false
    private let audioPreloadCache = AudioMediaPreloadCache(capacity: 48)
    private var roomMediaPreloadTask: Task<Void, Never>?
    private var preloadedMediaKeys = Set<String>()
    /// Limits how many playlist media files are fetched at once.
    private static let preloadConcurrency = 4
    private static let visualPreloadConcurrency = 4
    
    init(roomProxy: JoinedRoomProxyProtocol,
         timelineController: TimelineControllerProtocol,
         userSession: UserSessionProtocol,
         mediaPlayerProvider: MediaPlayerProviderProtocol,
         voiceMessageRecorder: VoiceMessageRecorderProtocol,
         userIndicatorController: UserIndicatorControllerProtocol,
         appMediator: AppMediatorProtocol,
         appSettings: AppSettings,
         analyticsService: AnalyticsServiceProtocol,
         emojiProvider: EmojiProviderProtocol,
         linkMetadataProvider: LinkMetadataProviderProtocol,
         timelineControllerFactory: TimelineControllerFactoryProtocol) {
        self.roomProxy = roomProxy
        self.timelineController = timelineController
        self.userSession = userSession
        self.mediaPlayerProvider = mediaPlayerProvider
        self.voiceMessageRecorder = voiceMessageRecorder
        self.userIndicatorController = userIndicatorController
        self.appMediator = appMediator
        self.appSettings = appSettings
        self.analyticsService = analyticsService
        self.emojiProvider = emojiProvider
        self.linkMetadataProvider = linkMetadataProvider
        self.timelineControllerFactory = timelineControllerFactory
        
        pollInteractionHandler = PollInteractionHandler(analyticsService: analyticsService,
                                                        timelineController: timelineController)
    }
    
    // MARK: Timeline Item Action Menu
    
    func displayTimelineItemActionMenu(for itemID: TimelineItemIdentifier) {
        Task {
            guard let timelineItem = timelineController.timelineItems.firstUsingStableID(itemID),
                  let eventTimelineItem = timelineItem as? EventBasedTimelineItemProtocol else {
                // Don't show a menu for non-event based items.
                return
            }
            
            actionsSubject.send(.composer(action: .removeFocus))
            actionsSubject.send(.showActionMenu(.init(item: eventTimelineItem)))
        }
    }
    
    // swiftlint:disable:next cyclomatic_complexity
    func handleTimelineItemMenuAction(_ action: TimelineItemMenuAction, itemID: TimelineItemIdentifier) {
        guard let timelineItem = timelineController.timelineItems.firstUsingStableID(itemID),
              let eventTimelineItem = timelineItem as? EventBasedTimelineItemProtocol else {
            return
        }
        
        switch action {
        case .copy:
            guard let messageTimelineItem = timelineItem as? EventBasedMessageTimelineItemProtocol else { return }
            UIPasteboard.general.string = messageTimelineItem.body
        case .copyCaption:
            guard let messageTimelineItem = timelineItem as? EventBasedMessageTimelineItemProtocol,
                  let caption = messageTimelineItem.mediaCaption else {
                return
            }
            UIPasteboard.general.string = caption
        case .edit, .addCaption, .editCaption, .editPoll:
            switch timelineItem {
            case let messageTimelineItem as EventBasedMessageTimelineItemProtocol:
                processEditMessageEvent(messageTimelineItem)
            case let pollTimelineItem as PollRoomTimelineItem:
                guard let eventID = pollTimelineItem.id.eventID else {
                    MXLog.error("Cannot edit poll with id: \(timelineItem.id)")
                    return
                }
                actionsSubject.send(.displayEditPollForm(eventID: eventID, poll: pollTimelineItem.poll))
            default:
                MXLog.error("Cannot edit item with id: \(timelineItem.id)")
            }
        case .removeCaption:
            guard case let .event(_, eventOrTransactionID) = timelineItem.id else {
                MXLog.error("Failed removing caption, missing event ID")
                return
            }
            Task { await timelineController.removeCaption(eventOrTransactionID) }
        case .copyPermalink:
            guard let eventID = eventTimelineItem.id.eventID else {
                actionsSubject.send(.displayErrorToast(L10n.errorFailedCreatingThePermalink))
                return
            }
            
            Task {
                guard case let .success(permalinkURL) = await roomProxy.matrixToEventPermalink(eventID) else {
                    actionsSubject.send(.displayErrorToast(L10n.errorFailedCreatingThePermalink))
                    return
                }
                
                UIPasteboard.general.url = permalinkURL
                userIndicatorController.submitIndicator(.init(title: L10n.commonLinkCopiedToClipboard, icon: \.check))
            }
        case .redact:
            guard case let .event(_, eventOrTransactionID) = itemID else { fatalError() }
            Task { await timelineController.redact(eventOrTransactionID) }
        case .reply:
            guard let eventID = eventTimelineItem.id.eventID else { return }
            
            let replyInfo = buildReplyInfo(for: eventTimelineItem)
            let replyDetails = TimelineItemReplyDetails.loaded(sender: eventTimelineItem.sender, eventID: eventID, eventContent: replyInfo.type)
            
            actionsSubject.send(.composer(action: .setMode(mode: .reply(eventID: eventID, replyDetails: replyDetails, isThread: replyInfo.isThread))))
        case .replyInThread:
            actionsSubject.send(.displayThread(itemID: eventTimelineItem.id))
        case .forward(let itemID):
            actionsSubject.send(.displayMessageForwarding(itemID: itemID))
        case .viewSource:
            let debugInfo = timelineController.debugInfo(for: eventTimelineItem.id)
            MXLog.info("Showing debug info for \(eventTimelineItem.id)")
            actionsSubject.send(.showDebugInfo(debugInfo))
        case .report:
            actionsSubject.send(.displayReportContent(itemID: itemID, senderID: eventTimelineItem.sender.id))
        case .react:
            displayEmojiPicker(for: itemID)
        case .toggleReaction(let key):
            guard case let .event(_, eventOrTransactionID) = itemID else { fatalError() }
            Task { await timelineController.toggleReaction(key, to: eventOrTransactionID) }
        case .endPoll(let pollStartID):
            endPoll(pollStartID: pollStartID)
        case .pin:
            analyticsService.trackPinUnpinEvent(.init(from: timelineController.timelineKind == .pinned ? .MessagePinningList : .Timeline,
                                                      kind: .Pin))
            guard let eventID = itemID.eventID else { return }
            Task { await timelineController.pin(eventID: eventID) }
        case .unpin:
            analyticsService.trackPinUnpinEvent(.init(from: timelineController.timelineKind == .pinned ? .MessagePinningList : .Timeline,
                                                      kind: .Unpin))
            guard let eventID = itemID.eventID else { return }
            Task { await timelineController.unpin(eventID: eventID) }
        case .viewInRoomTimeline:
            analyticsService.trackInteraction(name: .PinnedMessageListViewTimeline)
            guard let eventID = itemID.eventID else { return }
            actionsSubject.send(.viewInRoomTimeline(eventID: eventID))
        case .downloadMedia:
            break // Handled inline in the media preview screen.
        case .selectMessages:
            break
        case .translate:
            guard let messageTimelineItem = timelineItem as? EventBasedMessageTimelineItemProtocol else { return }
            actionsSubject.send(.showTranslation(text: messageTimelineItem.body))
        }
        
        if action.switchToDefaultComposer {
            actionsSubject.send(.composer(action: .setMode(mode: .default)))
        }
    }
    
    private func processEditMessageEvent(_ messageTimelineItem: EventBasedMessageTimelineItemProtocol) {
        guard case let .event(_, eventOrTransactionID) = messageTimelineItem.id else {
            MXLog.error("Failed editing message, missing event id")
            return
        }
        
        let text: String
        var htmlText: String?
        var editType = ComposerMode.EditType.default
        switch messageTimelineItem.contentType {
        case .text(let content):
            text = content.body
            htmlText = content.formattedBodyHTMLString
        case .emote(let content):
            text = "/me " + content.body
        case .audio(let content):
            text = content.caption ?? ""
            htmlText = content.formattedCaptionHTMLString
            editType = text.isEmpty ? .addCaption : .editCaption
        case .file(let content):
            text = content.caption ?? ""
            htmlText = content.formattedCaptionHTMLString
            editType = text.isEmpty ? .addCaption : .editCaption
        case .image(let content):
            text = content.caption ?? ""
            htmlText = content.formattedCaptionHTMLString
            editType = text.isEmpty ? .addCaption : .editCaption
        case .video(let content):
            text = content.caption ?? ""
            htmlText = content.formattedCaptionHTMLString
            editType = text.isEmpty ? .addCaption : .editCaption
        default:
            text = messageTimelineItem.body
        }
        
        // Always update the mode first and then the text so that the composer has time to save the text draft
        actionsSubject.send(.composer(action: .setMode(mode: .edit(originalEventOrTransactionID: eventOrTransactionID, type: editType))))
        actionsSubject.send(.composer(action: .setText(plainText: text, htmlText: htmlText)))
    }
    
    // MARK: Polls
    
    func sendPollResponse(pollStartID: String, optionID: String) {
        Task {
            let sendPollResponseResult = await pollInteractionHandler.sendPollResponse(pollStartID: pollStartID, optionID: optionID)
            
            switch sendPollResponseResult {
            case .success:
                break
            case .failure:
                actionsSubject.send(.displayErrorToast(L10n.errorUnknown))
            }
        }
    }
    
    func endPoll(pollStartID: String) {
        Task {
            let endPollResult = await pollInteractionHandler.endPoll(pollStartID: pollStartID)
            
            switch endPollResult {
            case .success:
                break
            case .failure:
                actionsSubject.send(.displayErrorToast(L10n.errorUnknown))
            }
        }
    }
    
    // MARK: Pasting and dropping
    
    func handlePasteOrDrop(_ providers: [NSItemProvider]) {
        Task {
            let loadingIndicatorIdentifier = UUID().uuidString
            self.userIndicatorController.submitIndicator(UserIndicator(id: loadingIndicatorIdentifier, type: .modal, title: L10n.commonLoading, persistent: true))
            defer {
                self.userIndicatorController.retractIndicatorWithId(loadingIndicatorIdentifier)
            }
            
            var mediaURLs = [URL]()
            for provider in providers {
                if let fileURL = await provider.storeData() {
                    mediaURLs.append(fileURL)
                } else {
                    MXLog.error("Failed storing NSItemProvider data \(provider)")
                    self.actionsSubject.send(.displayErrorToast(L10n.screenRoomErrorFailedProcessingMedia))
                }
            }
            
            if !mediaURLs.isEmpty {
                self.actionsSubject.send(.displayMediaUploadPreviewScreen(mediaURLs: mediaURLs))
            }
        }
    }
    
    // MARK: Voice messages
    
    private func handleVoiceMessageRecorderAction(_ action: VoiceMessageRecorderAction) {
        MXLog.debug("handling voice recorder action: \(action) - (audio)")
        switch action {
        case .didStartRecording(let audioRecorder):
            let audioRecordState = AudioRecorderState()
            audioRecordState.attachAudioRecorder(audioRecorder)
            actionsSubject.send(.composer(action: .setMode(mode: .recordVoiceMessage(state: audioRecordState))))
        case .didStopRecording(let previewAudioPlayerState, let url):
            actionsSubject.send(.composer(action: .setMode(mode: .previewVoiceMessage(state: previewAudioPlayerState, waveform: .url(url), isUploading: false))))
            voiceMessageRecorderObserver = nil
        case .didFailWithError(let error):
            switch error {
            case .audioRecorderError(.recordPermissionNotGranted):
                MXLog.info("permission to record audio has not been granted.")
                actionsSubject.send(.displayAudioRecorderPermissionError)
            default:
                MXLog.error("failed to start voice message recording. \(error)")
                actionsSubject.send(.composer(action: .setMode(mode: .default)))
            }
        }
    }
    
    func startRecordingVoiceMessage() async {
        voiceMessageRecorderObserver = voiceMessageRecorder.actions
            .receive(on: DispatchQueue.main)
            .sink { [weak self] action in
                self?.handleVoiceMessageRecorderAction(action)
            }
        
        await voiceMessageRecorder.startRecording()
    }
    
    func stopRecordingVoiceMessage() async {
        await voiceMessageRecorder.stopRecording()
    }
    
    func cancelRecordingVoiceMessage() async {
        await voiceMessageRecorder.cancelRecording()
        voiceMessageRecorderObserver = nil
        actionsSubject.send(.composer(action: .setMode(mode: .default)))
    }
    
    func deleteCurrentVoiceMessage() async {
        if voiceMessageRecorder.isRecording {
            await voiceMessageRecorder.cancelRecording()
        } else {
            await voiceMessageRecorder.deleteRecording()
        }
        
        voiceMessageRecorderObserver = nil
        actionsSubject.send(.composer(action: .setMode(mode: .default)))
    }
    
    func sendCurrentVoiceMessage() async {
        guard let audioPlayerState = voiceMessageRecorder.previewAudioPlayerState, let recordingURL = voiceMessageRecorder.recordingURL else {
            actionsSubject.send(.displayErrorToast(L10n.errorFailedUploadingVoiceMessage))
            return
        }
        
        analyticsService.trackComposer(inThread: false,
                                       isEditing: false,
                                       isReply: false,
                                       messageType: .VoiceMessage,
                                       startsThread: nil)
        
        actionsSubject.send(.composer(action: .setMode(mode: .previewVoiceMessage(state: audioPlayerState, waveform: .url(recordingURL), isUploading: true))))
        await voiceMessageRecorder.stopPlayback()
        
        switch await voiceMessageRecorder.sendVoiceMessage(timelineController: timelineController, audioConverter: AudioConverter()) {
        case .success:
            await deleteCurrentVoiceMessage()
        case .failure(let error):
            MXLog.error("failed to send the voice message. \(error)")
            actionsSubject.send(.composer(action: .setMode(mode: .previewVoiceMessage(state: audioPlayerState, waveform: .url(recordingURL), isUploading: false))))
            actionsSubject.send(.displayErrorToast(L10n.errorFailedUploadingVoiceMessage))
        }
    }
    
    func startPlayingRecordedVoiceMessage() async {
        await mediaPlayerProvider.detachAllStates(except: voiceMessageRecorder.previewAudioPlayerState)
        if case .failure(let error) = await voiceMessageRecorder.startPlayback() {
            MXLog.error("failed to play recorded voice message. \(error)")
        }
    }
    
    func pausePlayingRecordedVoiceMessage() {
        voiceMessageRecorder.pausePlayback()
    }
    
    func seekRecordedVoiceMessage(to progress: Double) async {
        await mediaPlayerProvider.detachAllStates(except: voiceMessageRecorder.previewAudioPlayerState)
        await voiceMessageRecorder.seekPlayback(to: progress)
    }
    
    func scrubVoiceMessagePlayback(scrubbing: Bool) async {
        guard let audioPlayerState = voiceMessageRecorder.previewAudioPlayerState else {
            return
        }
        if scrubbing {
            if audioPlayerState.playbackState == .playing {
                resumeVoiceMessagePlaybackAfterScrubbing = true
                pausePlayingRecordedVoiceMessage()
            }
        } else {
            if resumeVoiceMessagePlaybackAfterScrubbing {
                resumeVoiceMessagePlaybackAfterScrubbing = false
                await startPlayingRecordedVoiceMessage()
            }
        }
    }
    
    // MARK: Audio Playback
    
    func changePlaybackSpeed(for itemID: TimelineItemIdentifier) {
        let nextSpeed = appSettings.voiceMessagePlaybackSpeed.next
        appSettings.voiceMessagePlaybackSpeed = nextSpeed
        audioPlayerState(for: itemID)?.setPlaybackSpeed(nextSpeed)
    }
    
    func playPauseAudio(for itemID: TimelineItemIdentifier) async {
        MXLog.info("Toggle play/pause audio for itemID \(itemID)")
        await playPauseAudio(for: itemID, restart: false)
    }
    
    /// Plays the item from the start (used by compact player playlist / auto-next).
    func playAudioFromStart(for itemID: TimelineItemIdentifier) async {
        MXLog.info("Play audio from start for itemID \(itemID)")
        // Clear cached progress only — do not reset the shared player here.
        // `playPauseAudio` detaches other states and loads/seeks as needed.
        audioPlayerState(for: itemID)?.prepareForRestart()
        await playPauseAudio(for: itemID, restart: true)

        // `audioPlayer.load` finishes asynchronously via AVPlayer KVO — wait for play/error
        // so the compact player can bind to a live state instead of a stuck "paused" UI.
        guard let state = audioPlayerState(for: itemID) else { return }
        for _ in 0..<40 {
            switch state.playbackState {
            case .playing, .error:
                return
            case .loading, .readyToPlay, .stopped:
                try? await Task.sleep(for: .milliseconds(25))
            }
        }
    }

    /// Warms media for playlist items without attaching the shared player.
    func preloadAudio(itemIDs: [TimelineItemIdentifier]) async {
        guard !itemIDs.isEmpty else { return }
        MXLog.info("Preloading \(itemIDs.count) audio timeline item(s)")

        var iterator = itemIDs.makeIterator()
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<Self.preloadConcurrency {
                guard let first = iterator.next() else { break }
                group.addTask { @MainActor in
                    await self.preloadAudio(for: first)
                }
            }
            while let next = iterator.next() {
                await group.next()
                group.addTask { @MainActor in
                    await self.preloadAudio(for: next)
                }
            }
        }
    }

    func clearAudioPreloadCache() {
        audioPreloadCache.clear()
    }
    
    /// Preloads visible timeline media into caches (audio files, thumbnails, video notes).
    func preloadRoomMediaIfNeeded() async {
        await preloadPendingRoomMedia()
    }

    /// Incrementally warms caches for newly visible timeline items.
    func preloadPendingRoomMedia() async {
        guard roomMediaPreloadTask == nil else { return }
        // Preloading competes with sync for the single shaped connection and drains battery.
        guard !SetkaTrafficProxyService.isActive, !ProcessInfo.processInfo.isLowPowerModeEnabled else { return }

        let audioItemIDs = pendingAudioItemIDs()
        let visualTargets = pendingVisualPreloadTargets()

        guard !audioItemIDs.isEmpty || !visualTargets.isEmpty else { return }

        roomMediaPreloadTask = Task { [weak self] in
            guard let self else { return }

            if !audioItemIDs.isEmpty {
                await preloadAudio(itemIDs: audioItemIDs)
            }
            if !visualTargets.isEmpty {
                await preloadVisualMedia(targets: visualTargets)
            }

            roomMediaPreloadTask = nil
        }
    }

    /// Hard stop for all audio sessions, used when compact player is dismissed.
    func stopAllAudioPlayback() async {
        await mediaPlayerProvider.stopAllPlaybackForRecording()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Stops timeline/feed playback without deactivating `AVAudioSession`.
    /// Deactivating here races `AVCaptureSession` (FigAudioSession -19224) and yields silent video notes.
    func prepareForVideoNoteRecording() async {
        NotificationCenter.default.post(name: .setkaPrepareVideoNoteRecording, object: nil)
        roomMediaPreloadTask?.cancel()
        roomMediaPreloadTask = nil
        await mediaPlayerProvider.stopAllPlaybackForRecording()
        clearAudioPreloadCache()
        try? await Task.sleep(for: .milliseconds(150))
        MXLog.info("Stopped playback for video note recording (session left for capture)")
    }
    
    private static let preloadThumbnailEdge: CGFloat = 512
    /// Only the newest items are warmed; older ones load on demand when scrolled into view.
    private static let preloadWindow = 40

    private var preloadCandidateItems: ArraySlice<RoomTimelineItemProtocol> {
        timelineController.timelineItems.suffix(Self.preloadWindow)
    }

    private func mediaPreloadKey(for itemID: TimelineItemIdentifier, suffix: String = "") -> String {
        let base = itemID.eventID ?? itemID.uniqueID.value
        return suffix.isEmpty ? base : "\(base)-\(suffix)"
    }

    private func markPreloaded(_ key: String) {
        preloadedMediaKeys.insert(key)
    }

    private func isPreloaded(_ key: String) -> Bool {
        preloadedMediaKeys.contains(key)
    }

    private func pendingAudioItemIDs() -> [TimelineItemIdentifier] {
        preloadCandidateItems.compactMap { item -> TimelineItemIdentifier? in
            let isVideoNote = (item as? VideoRoomTimelineItem).map { SetkaTimelineHelper.isVideoNote(filename: $0.content.filename) } ?? false
            let isAudioFile = (item as? FileRoomTimelineItem).map { file in
                SetkaTimelineHelper.isAudioFile(filename: file.content.filename,
                                                mimeType: file.content.contentType?.preferredMIMEType ?? file.content.source?.mimeType)
            } ?? false
            let isAudio = item is VoiceMessageRoomTimelineItem || item is AudioRoomTimelineItem || isAudioFile
            guard isAudio || isVideoNote else { return nil }

            let trackingKey = isVideoNote
                ? mediaPreloadKey(for: item.id, suffix: "video-note")
                : mediaPreloadKey(for: item.id)
            let cacheKey = item.id.eventID ?? item.id.uniqueID.value
            guard !isPreloaded(trackingKey), !audioPreloadCache.hasEntry(for: cacheKey) else { return nil }
            return item.id
        }
    }

    private func pendingVisualPreloadTargets() -> [VisualPreloadTarget] {
        var targets: [VisualPreloadTarget] = []
        var seenSources = Set<URL>()

        for item in preloadCandidateItems {
            if let imageItem = item as? ImageRoomTimelineItem {
                let preferredSource = imageItem.content.thumbnailInfo?.source ?? imageItem.content.imageInfo.source
                let cacheKey = mediaPreloadKey(for: item.id, suffix: "image")
                guard !isPreloaded(cacheKey), seenSources.insert(preferredSource.url).inserted else { continue }
                targets.append(.init(cacheKey: cacheKey,
                                     source: preferredSource,
                                     size: preloadSize(from: imageItem.content.imageInfo.size),
                                     useImageCache: true))
                continue
            }

            if let stickerItem = item as? StickerRoomTimelineItem {
                let source = stickerItem.imageInfo.source
                let cacheKey = mediaPreloadKey(for: item.id, suffix: "sticker")
                guard !isPreloaded(cacheKey), seenSources.insert(source.url).inserted else { continue }
                targets.append(.init(cacheKey: cacheKey,
                                     source: source,
                                     size: preloadSize(from: stickerItem.imageInfo.size),
                                     useImageCache: true))
                continue
            }

            if let videoItem = item as? VideoRoomTimelineItem,
               !SetkaTimelineHelper.isVideoNote(filename: videoItem.content.filename) {
                let preferredSource = videoItem.content.thumbnailInfo?.source ?? videoItem.content.videoInfo.source
                let cacheKey = mediaPreloadKey(for: item.id, suffix: "video-thumb")
                guard !isPreloaded(cacheKey), seenSources.insert(preferredSource.url).inserted else { continue }
                targets.append(.init(cacheKey: cacheKey,
                                     source: preferredSource,
                                     size: preloadSize(from: videoItem.content.videoInfo.size),
                                     useImageCache: true))
                continue
            }

            if let fileItem = item as? FileRoomTimelineItem,
               let thumbnailSource = fileItem.content.thumbnailSource {
                let cacheKey = mediaPreloadKey(for: item.id, suffix: "file-thumb")
                guard !isPreloaded(cacheKey), seenSources.insert(thumbnailSource.url).inserted else { continue }
                targets.append(.init(cacheKey: cacheKey,
                                     source: thumbnailSource,
                                     size: CGSize(width: 320, height: 320),
                                     useImageCache: true))
            }
        }

        return targets
    }

    private struct VisualPreloadTarget {
        let cacheKey: String
        let source: MediaSourceProxy
        let size: CGSize
        let useImageCache: Bool
    }
    
    private func preloadSize(from original: CGSize?) -> CGSize {
        let edge = Self.preloadThumbnailEdge
        guard let original, original.width > 0, original.height > 0 else {
            return CGSize(width: edge, height: edge)
        }
        
        let ratio = min(edge / original.width, edge / original.height)
        return CGSize(width: max(64, original.width * ratio),
                      height: max(64, original.height * ratio))
    }
    
    private func preloadVisualMedia(targets: [VisualPreloadTarget]) async {
        var iterator = targets.makeIterator()
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<Self.visualPreloadConcurrency {
                guard let first = iterator.next() else { break }
                group.addTask { [weak self] in
                    await self?.preloadVisualMedia(target: first)
                }
            }
            while let next = iterator.next() {
                await group.next()
                group.addTask { [weak self] in
                    await self?.preloadVisualMedia(target: next)
                }
            }
        }
    }
    
    private func preloadVisualMedia(target: VisualPreloadTarget) async {
        if target.useImageCache {
            _ = await userSession.mediaProvider.loadImageFromSource(target.source, size: target.size)
        } else {
            let result = await userSession.mediaProvider.loadThumbnailForSource(source: target.source, size: target.size)
            if case .failure(let error) = result {
                MXLog.error("Failed to preload visual media \(target.source.url): \(error)")
            }
        }
        markPreloaded(target.cacheKey)
    }
    
    private func playPauseAudio(for itemID: TimelineItemIdentifier, restart: Bool) async {
        guard let media = resolveAudioMedia(for: itemID) else {
            return
        }
        let source = media.source
        let body = media.body
        let isVoiceMessage = media.isVoiceMessage
        let contentTypeHint = media.contentTypeHint
        let cacheKey = media.cacheKey
        
        let audioPlayer = mediaPlayerProvider.player
        
        // Stop any recording in progress
        if voiceMessageRecorder.isRecording {
            await voiceMessageRecorder.stopRecording()
        }
        
        guard let audioPlayerState = audioPlayerState(for: itemID) else {
            MXLog.error("Audio player state not found for \(itemID)")
            return
        }
        
        // Ensure this one is attached
        if !audioPlayerState.isAttached {
            audioPlayerState.attachAudioPlayer(audioPlayer)
        }
        
        // Detach all other states
        await mediaPlayerProvider.detachAllStates(except: audioPlayerState)
        
        guard audioPlayer.sourceURL == source.url, audioPlayer.state != .error else {
            // Load content
            do {
                let playbackURL = try await loadPlaybackURL(source: source,
                                                            body: body,
                                                            isVoiceMessage: isVoiceMessage,
                                                            contentTypeHint: contentTypeHint,
                                                            cacheKey: cacheKey,
                                                            retainOn: audioPlayerState)
                
                // Make sure that the player is still attached, as it may have been detached while waiting for the voice message to be loaded.
                if audioPlayerState.isAttached {
                    if restart {
                        audioPlayerState.prepareForRestart()
                    }
                    audioPlayer.load(sourceURL: source.url, playbackURL: playbackURL, autoplay: true)
                } else {
                    MXLog.error("Audio player detached before load completed for itemID \(itemID)")
                    audioPlayerState.reportError()
                }
            } catch {
                MXLog.error("Failed to load audio for itemID \(itemID): \(error)")
                audioPlayerState.reportError()
            }
            
            return
        }
        
        if restart {
            // Same source still loaded — seek to start then play.
            await audioPlayerState.updateState(progress: 0)
            audioPlayer.play()
            return
        }
        
        if audioPlayer.state == .playing {
            audioPlayer.pause()
        } else {
            audioPlayer.play()
        }
    }

    private func preloadAudio(for itemID: TimelineItemIdentifier) async {
        guard let media = resolveAudioMedia(for: itemID) else { return }
        let cacheKey = media.cacheKey
        let trackingKey = media.isVideoNoteFile ? mediaPreloadKey(for: itemID, suffix: "video-note") : cacheKey

        if media.usesVoiceMessageCache {
            do {
                _ = try await userSession.voiceMessageMediaManager.loadVoiceMessageFromSource(media.source, body: media.body)
                markPreloaded(trackingKey)
                MXLog.verbose("Preloaded voice/ogg audio for \(cacheKey)")
            } catch {
                MXLog.error("Failed to preload voice/ogg audio for \(cacheKey): \(error)")
            }
            return
        }

        await audioPreloadCache.ensureLoaded(key: cacheKey) { [userSession] in
            let result = await userSession.mediaProvider.loadFileFromSource(media.source, filename: media.body)
            guard case .success(let fileHandle) = result, let fileURL = fileHandle.url else {
                MXLog.error("Failed to preload file audio for \(cacheKey)")
                return nil
            }
            return (fileHandle, fileURL)
        }
        if audioPreloadCache.hasEntry(for: cacheKey) {
            markPreloaded(trackingKey)
            MXLog.verbose("Preloaded file audio for \(cacheKey)")
        }
    }

    private struct ResolvedAudioMedia {
        let source: MediaSourceProxy
        let body: String?
        let isVoiceMessage: Bool
        let isVideoNoteFile: Bool
        let contentTypeHint: String?
        let cacheKey: String

        var usesVoiceMessageCache: Bool {
            if isVoiceMessage { return true }
            let hint = contentTypeHint ?? ""
            let filename = body ?? ""
            return hint.localizedCaseInsensitiveContains("audio/ogg")
                || hint.localizedCaseInsensitiveContains("audio/opus")
                || filename.lowercased().hasSuffix(".ogg")
        }
    }

    private func resolveAudioMedia(for itemID: TimelineItemIdentifier) -> ResolvedAudioMedia? {
        guard let timelineItem = timelineController.timelineItems.firstUsingStableID(itemID) else {
            MXLog.error("TimelineItem \(itemID) not found for audio (uniqueID=\(itemID.uniqueID.value), eventID=\(itemID.eventID ?? "nil"))")
            return nil
        }

        let cacheKey = itemID.eventID ?? itemID.uniqueID.value

        if let voiceMessageRoomTimelineItem = timelineItem as? VoiceMessageRoomTimelineItem {
            guard let voiceSource = voiceMessageRoomTimelineItem.content.source else {
                MXLog.error("Cannot resolve voice message, source is not defined for itemID \(itemID)")
                return nil
            }
            return ResolvedAudioMedia(source: voiceSource,
                                      body: nil,
                                      isVoiceMessage: true,
                                      isVideoNoteFile: false,
                                      contentTypeHint: voiceMessageRoomTimelineItem.content.contentType?.preferredMIMEType ?? voiceSource.mimeType,
                                      cacheKey: cacheKey)
        }

        if let audioRoomTimelineItem = timelineItem as? AudioRoomTimelineItem {
            guard let audioSource = audioRoomTimelineItem.content.source else {
                MXLog.error("Cannot resolve audio, source is not defined for itemID \(itemID)")
                return nil
            }
            return ResolvedAudioMedia(source: audioSource,
                                      body: audioRoomTimelineItem.content.filename,
                                      isVoiceMessage: false,
                                      isVideoNoteFile: false,
                                      contentTypeHint: audioRoomTimelineItem.content.contentType?.preferredMIMEType ?? audioSource.mimeType,
                                      cacheKey: cacheKey)
        }

        if let fileRoomTimelineItem = timelineItem as? FileRoomTimelineItem,
           SetkaTimelineHelper.isAudioFile(filename: fileRoomTimelineItem.content.filename,
                                           mimeType: fileRoomTimelineItem.content.contentType?.preferredMIMEType ?? fileRoomTimelineItem.content.source?.mimeType),
           let source = fileRoomTimelineItem.content.source {
            return ResolvedAudioMedia(source: source,
                                      body: fileRoomTimelineItem.content.filename,
                                      isVoiceMessage: false,
                                      isVideoNoteFile: false,
                                      contentTypeHint: fileRoomTimelineItem.content.contentType?.preferredMIMEType ?? source.mimeType,
                                      cacheKey: cacheKey)
        }

        if let videoRoomTimelineItem = timelineItem as? VideoRoomTimelineItem,
           SetkaTimelineHelper.isVideoNote(filename: videoRoomTimelineItem.content.filename) {
            let source = videoRoomTimelineItem.content.videoInfo.source
            return ResolvedAudioMedia(source: source,
                                      body: videoRoomTimelineItem.content.filename,
                                      isVoiceMessage: false,
                                      isVideoNoteFile: true,
                                      contentTypeHint: videoRoomTimelineItem.content.videoInfo.mimeType ?? source.mimeType,
                                      cacheKey: cacheKey)
        }

        MXLog.error("Invalid TimelineItem type for audio: \(type(of: timelineItem))")
        return nil
    }

    private func loadPlaybackURL(source: MediaSourceProxy,
                                 body: String?,
                                 isVoiceMessage: Bool,
                                 contentTypeHint: String?,
                                 cacheKey: String,
                                 retainOn audioPlayerState: AudioPlayerState) async throws -> URL {
        let hint = contentTypeHint ?? ""
        let filename = body ?? ""
        let isOGG = isVoiceMessage
            || hint.localizedCaseInsensitiveContains("audio/ogg")
            || hint.localizedCaseInsensitiveContains("audio/opus")
            || filename.lowercased().hasSuffix(".ogg")

        if isOGG {
            MXLog.info("Loading voice/ogg audio content for \(cacheKey)")
            let url = try await userSession.voiceMessageMediaManager.loadVoiceMessageFromSource(source, body: body)
            audioPlayerState.retainMediaFileHandle(nil)
            return url
        }

        if let preloadedHandle = audioPreloadCache.peekHandle(for: cacheKey),
           let preloadedURL = preloadedHandle.url {
            MXLog.info("Using preloaded audio file for \(cacheKey)")
            audioPlayerState.retainMediaFileHandle(preloadedHandle)
            return preloadedURL
        }

        MXLog.info("Loading audio file content from source for \(cacheKey)")
        guard case .success(let fileHandle) = await userSession.mediaProvider.loadFileFromSource(source, filename: body),
              let fileURL = fileHandle.url else {
            throw MediaProviderError.failedRetrievingFile
        }
        audioPlayerState.retainMediaFileHandle(fileHandle)
        audioPreloadCache.store(handle: fileHandle, url: fileURL, for: cacheKey)
        return fileURL
    }
    
    func seekAudio(for itemID: TimelineItemIdentifier, progress: Double) async {
        guard let playerState = mediaPlayerProvider.playerState(for: .timelineItemIdentifier(itemID)) else {
            return
        }
        await mediaPlayerProvider.detachAllStates(except: playerState)
        await playerState.updateState(progress: progress)
    }
    
    func audioPlayerState(for itemID: TimelineItemIdentifier) -> AudioPlayerState? {
        guard let timelineItem = timelineController.timelineItems.firstUsingStableID(itemID) else {
            MXLog.error("TimelineItem \(itemID) not found")
            return nil
        }

        if let playerState = mediaPlayerProvider.playerState(for: .timelineItemIdentifier(itemID)) {
            return playerState
        }

        let title: String
        let duration: TimeInterval
        let waveform: EstimatedWaveform?
        if let voiceMessageRoomTimelineItem = timelineItem as? VoiceMessageRoomTimelineItem {
            title = L10n.commonVoiceMessage
            duration = voiceMessageRoomTimelineItem.content.duration
            waveform = voiceMessageRoomTimelineItem.content.waveform
        } else if let audioRoomTimelineItem = timelineItem as? AudioRoomTimelineItem {
            title = audioRoomTimelineItem.content.filename
            duration = audioRoomTimelineItem.content.duration
            waveform = audioRoomTimelineItem.content.waveform
        } else if let fileRoomTimelineItem = timelineItem as? FileRoomTimelineItem,
                  SetkaTimelineHelper.isAudioFile(filename: fileRoomTimelineItem.content.filename,
                                                  mimeType: fileRoomTimelineItem.content.contentType?.preferredMIMEType ?? fileRoomTimelineItem.content.source?.mimeType) {
            title = fileRoomTimelineItem.content.filename
            duration = 0
            waveform = nil
        } else if let videoRoomTimelineItem = timelineItem as? VideoRoomTimelineItem,
                  SetkaTimelineHelper.isVideoNote(filename: videoRoomTimelineItem.content.filename) {
            title = SetkaTimelineHelper.displayName(filename: videoRoomTimelineItem.content.filename,
                                                    caption: videoRoomTimelineItem.content.caption)
            duration = videoRoomTimelineItem.content.videoInfo.duration
            waveform = nil
        } else {
            MXLog.error("Invalid TimelineItem type for audio player state: \(type(of: timelineItem))")
            return nil
        }

        let playerState = AudioPlayerState(id: .timelineItemIdentifier(itemID),
                                           title: title,
                                           duration: duration,
                                           waveform: waveform,
                                           playbackSpeed: appSettings.voiceMessagePlaybackSpeed,
                                           playbackSpeedPublisher: appSettings.$voiceMessagePlaybackSpeed)
        mediaPlayerProvider.register(audioPlayerState: playerState)
        return playerState
    }
    
    // MARK: Other
    
    func displayEmojiPicker(for itemID: TimelineItemIdentifier) {
        guard let timelineItem = timelineController.timelineItems.firstUsingStableID(itemID),
              timelineItem.isReactable,
              let eventTimelineItem = timelineItem as? EventBasedTimelineItemProtocol else {
            return
        }
        let selectedEmojis = Set(eventTimelineItem.properties.reactions.compactMap { $0.isHighlighted ? $0.key : nil })
        actionsSubject.send(.displayEmojiPicker(itemID: itemID, selectedEmojis: selectedEmojis))
    }
    
    func processGalleryTap(_ itemID: TimelineItemIdentifier, index: Int) async -> TimelineControllerAction {
        guard let gallery = timelineController.timelineItems.firstUsingStableID(itemID) as? GalleryRoomTimelineItem,
              let preview = gallery.previewItem(at: index) else {
            return .none
        }
        return .displayMediaPreview(item: preview, timelineViewModel: .active)
    }

    func processItemTap(_ itemID: TimelineItemIdentifier) async -> TimelineControllerAction {
        guard let timelineItem = timelineController.timelineItems.firstUsingStableID(itemID) as? EventBasedTimelineItemProtocol else {
            return .none
        }
        
        switch timelineItem {
        case let item as LocationRoomTimelineItem:
            guard let geoURI = item.content.geoURI else { return .none }
            return .displayLocation(.init(sender: item.sender,
                                          geoURI: geoURI,
                                          kind: item.content.kind,
                                          timestamp: item.timestamp))
        case let item as LiveLocationRoomTimelineItem:
            guard let geoURI = item.content.lastGeoURI else { return .none }
            let initialLiveLocationShare = LiveLocationShare(userID: item.sender.id,
                                                             geoURI: geoURI,
                                                             timestamp: item.timestamp,
                                                             timeoutDate: item.content.timeoutDate)
            return .displayLiveLocation(sender: item.sender, initialLiveLocationShare: initialLiveLocationShare)
        case let item as ImageRoomTimelineItem:
            return await mediaPreviewAction(for: item, messageTypes: [.image, .video])
        case let item as VideoRoomTimelineItem:
            return await mediaPreviewAction(for: item, messageTypes: [.image, .video])
        case let item as AudioRoomTimelineItem:
            return await mediaPreviewAction(for: item, messageTypes: [.audio, .file])
        case let item as FileRoomTimelineItem:
            return await mediaPreviewAction(for: item, messageTypes: [.audio, .file])
        default:
            return .none
        }
    }
    
    // MARK: - Private
    
    private func buildReplyInfo(for item: EventBasedTimelineItemProtocol) -> ReplyInfo {
        switch item {
        case let messageItem as EventBasedMessageTimelineItemProtocol:
            return .init(type: .message(messageItem.contentType), isThread: messageItem.properties.isThreaded)
        case let pollItem as PollRoomTimelineItem:
            return .init(type: .poll(question: pollItem.poll.question), isThread: false)
        default:
            return .init(type: .message(.text(.init(body: item.body))), isThread: false)
        }
    }
    
    private func mediaPreviewAction(for item: EventBasedMessageTimelineItemProtocol, messageTypes: [TimelineAllowedMessageType]) async -> TimelineControllerAction {
        var newTimelineFocus: TimelineFocus?
        var newTimelinePresentation: TimelineKind.MediaPresentation?
        switch timelineController.timelineKind {
        case .live:
            newTimelineFocus = .live
            newTimelinePresentation = .roomScreenLive
        case .detached:
            guard case let .event(_, eventOrTransactionID: .eventID(eventID)) = item.id else {
                MXLog.error("Unexpected event type on a detached timeline.")
                return .none
            }
            newTimelineFocus = .eventID(eventID)
            newTimelinePresentation = .roomScreenDetached
        case .pinned:
            newTimelineFocus = .pinned
            newTimelinePresentation = .pinnedEventsScreen
        case .media, .thread:
            break // We don't need to create a new timeline as it is already filtered.
        }
        
        if let newTimelineFocus, let newTimelinePresentation {
            let timelineItemFactory = RoomTimelineItemFactory(userID: roomProxy.ownUserID,
                                                              attributedStringBuilder: AttributedStringBuilder(mentionBuilder: MentionBuilder()),
                                                              stateEventStringBuilder: RoomStateEventStringBuilder(userID: roomProxy.ownUserID))
            
            guard case let .success(timelineController) = await timelineControllerFactory.buildMessageFilteredTimelineController(focus: newTimelineFocus,
                                                                                                                                 allowedMessageTypes: messageTypes,
                                                                                                                                 presentation: newTimelinePresentation,
                                                                                                                                 roomProxy: roomProxy,
                                                                                                                                 timelineItemFactory: timelineItemFactory,
                                                                                                                                 mediaProvider: userSession.mediaProvider) else {
                MXLog.error("Failed presenting media timeline")
                return .none
            }
            
            let timelineViewModel = TimelineViewModel(roomProxy: roomProxy,
                                                      timelineController: timelineController,
                                                      userSession: userSession,
                                                      mediaPlayerProvider: mediaPlayerProvider,
                                                      userIndicatorController: userIndicatorController,
                                                      appMediator: appMediator,
                                                      appSettings: appSettings,
                                                      analyticsService: analyticsService,
                                                      emojiProvider: emojiProvider,
                                                      linkMetadataProvider: linkMetadataProvider,
                                                      timelineControllerFactory: timelineControllerFactory)
            
            return .displayMediaPreview(item: item, timelineViewModel: .new(timelineViewModel))
        } else {
            return .displayMediaPreview(item: item, timelineViewModel: .active)
        }
    }
}

private struct ReplyInfo {
    let type: TimelineEventContent
    let isThread: Bool
}
