//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Compound
import Foundation
import GameKit
import MatrixRustSDK
import SwiftUI
import UIKit
import WysiwygComposer

typealias ComposerToolbarViewModelType = StateStoreViewModel<ComposerToolbarViewState, ComposerToolbarViewAction>

final class ComposerToolbarViewModel: ComposerToolbarViewModelType, ComposerToolbarViewModelProtocol {
    private var initialText: String?
    private let wysiwygViewModel: WysiwygComposerViewModel
    private let completionSuggestionService: CompletionSuggestionServiceProtocol
    private let roomProxy: JoinedRoomProxyProtocol
    private let analyticsService: AnalyticsServiceProtocol
    private let draftService: ComposerDraftServiceProtocol
    private var identityPinningViolations = [String: RoomMemberProxyProtocol]()
    
    private let mentionBuilder: MentionBuilderProtocol
    private let attributedStringBuilder: AttributedStringBuilderProtocol
    
    private var hasAppeard = false
    private var pendingPlainTextMigration: (text: NSMutableAttributedString, selection: NSRange)?
    private var pendingComposerFormatAction: ComposerAction?
    
    private let actionsSubject: PassthroughSubject<ComposerToolbarViewModelAction, Never> = .init()
    var actions: AnyPublisher<ComposerToolbarViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    private struct WysiwygLinkData {
        let action: LinkAction
        let range: NSRange
        var url: String
        var text: String
    }
    
    private var currentLinkData: WysiwygLinkData?
    
    private var replyLoadingTask: Task<Void, Never>?
    private var wysiwygFormattingEditMenuDelegate: ComposerTextViewFormattingDelegate?
    
    init(initialText: String? = nil,
         roomProxy: JoinedRoomProxyProtocol,
         wysiwygViewModel: WysiwygComposerViewModel,
         completionSuggestionService: CompletionSuggestionServiceProtocol,
         mediaProvider: MediaProviderProtocol,
         mentionDisplayHelper: MentionDisplayHelper,
         appSettings: AppSettings,
         analyticsService: AnalyticsServiceProtocol,
         composerDraftService: ComposerDraftServiceProtocol) {
        self.initialText = initialText
        self.wysiwygViewModel = wysiwygViewModel
        self.completionSuggestionService = completionSuggestionService
        self.analyticsService = analyticsService
        self.roomProxy = roomProxy
        draftService = composerDraftService
        
        mentionBuilder = MentionBuilder()
        attributedStringBuilder = AttributedStringBuilder(cacheKey: "Composer", mentionBuilder: mentionBuilder)
        
        super.init(initialViewState: ComposerToolbarViewState(wysiwygViewModel: wysiwygViewModel,
                                                              audioPlayerState: .init(id: .recorderPreview, title: L10n.commonVoiceMessage, duration: 0),
                                                              audioRecorderState: .init(),
                                                              isRoomEncrypted: roomProxy.infoPublisher.value.isEncrypted,
                                                              isLocationSharingEnabled: appSettings.mapTilerSettings.publisher.value.isEnabled,
                                                              bindings: .init()),
                   mediaProvider: mediaProvider)
        
        state.keyCommands = [
            .enter { [weak self] in
                self?.process(viewAction: .sendMessage)
            }
        ]
        
        roomProxy.infoPublisher
            .map(\.isEncrypted)
            .receive(on: DispatchQueue.main)
            .removeDuplicates()
            .weakAssign(to: \.state.isRoomEncrypted, on: self)
            .store(in: &cancellables)
        
        context.$viewState
            .map(\.composerMode)
            .removeDuplicates()
            .sink { [weak self] in
                self?.wysiwygViewModel.shouldReplaceText = $0.isTextEditingEnabled
                self?.actionsSubject.send(.composerModeChanged(mode: $0))
            }
            .store(in: &cancellables)
        
        context.$viewState
            .map(\.bindings.composerFocused)
            .removeDuplicates()
            .sink { [weak self] in self?.actionsSubject.send(.composerFocusedChanged(isFocused: $0)) }
            .store(in: &cancellables)
        
        wysiwygViewModel.$isContentEmpty
            .removeDuplicates()
            .sink { [weak self] isEmpty in
                self?.state.composerEmpty = isEmpty
                self?.actionsSubject.send(.contentChanged(isEmpty: isEmpty))
            }
            .store(in: &cancellables)
        
        // Needs to be observable or the placeholder and the dictation state will not be managed correctly.
        wysiwygViewModel.objectWillChange
            .sink { [weak self] _ in
                self?.context.objectWillChange.send()
            }
            .store(in: &cancellables)
        
        context.$viewState
            .map(\.bindings.plainComposerText)
            .removeDuplicates()
            .sink { [weak self] plainComposerText in
                self?.actionsSubject.send(.contentChanged(isEmpty: plainComposerText.string.isEmpty))
            }
            .store(in: &cancellables)
        
        wysiwygViewModel.$actionStates
            .map { actions in
                FormatType
                    .allCases
                    .map { type in
                        FormatItem(type: type,
                                   state: actions[type.composerAction] ?? .disabled)
                    }
            }
            .weakAssign(to: \.state.bindings.formatItems, on: self)
            .store(in: &cancellables)
        
        wysiwygViewModel.$suggestionPattern
            .sink { [weak self] suggestionPattern in
                guard let self, context.composerFormattingEnabled else { return }
                if let trigger = suggestionPattern?.toElementPattern {
                    completionSuggestionService.setSuggestionTrigger(trigger)
                } else {
                    completionSuggestionService.processTextMessage(wysiwygViewModel.content.markdown,
                                                                   selectedRange: context.viewState.bindings.selectedRange)
                }
            }
            .store(in: &cancellables)
        
        completionSuggestionService.suggestionsPublisher
            .weakAssign(to: \.state.suggestions, on: self)
            .store(in: &cancellables)
        
        bindRoomBotCommands()
        setupMentionsHandling(mentionDisplayHelper: mentionDisplayHelper)
        focusComposerIfHardwareKeyboardConnected()
        observeIdentityStatusChanges()
        
        NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification).sink { [weak self] _ in
            self?.saveDraft()
        }
        .store(in: &cancellables)
    }
    
    // MARK: - Public
    
    func start() {
        Task { await loadDraft() }
    }
    
    func stop() {
        saveDraft()
    }
    
    override func process(viewAction: ComposerToolbarViewAction) {
        switch viewAction {
        case .composerAppeared:
            if !hasAppeard {
                hasAppeard = true
                wysiwygViewModel.setup()
            }
            completePendingPlainTextMigrationIfNeeded()
            if let pendingAction = pendingComposerFormatAction {
                pendingComposerFormatAction = nil
                performComposerFormatAction(pendingAction)
            }
            installWysiwygFormattingEditMenuIfNeeded()
        case .composerDisappeared:
            saveDraft()
        case .sendMessage:
            guard !state.sendButtonDisabled else { return }
            
            switch state.composerMode {
            case .previewVoiceMessage:
                actionsSubject.send(.voiceMessage(.send))
            default:
                if context.composerFormattingEnabled {
                    actionsSubject.send(.sendMessage(plain: wysiwygViewModel.content.markdown,
                                                     html: wysiwygViewModel.content.html,
                                                     mode: state.composerMode,
                                                     intentionalMentions: wysiwygViewModel.getMentionsState().toIntentionalMentions()))
                } else {
                    sendPlainComposerText()
                }
            }
        case .editLastMessage:
            actionsSubject.send(.editLastMessage)
        case .cancelReply:
            set(mode: .default)
        case .cancelEdit:
            if let draft = draftService.loadVolatileDraft() {
                handleLoadDraft(draft)
                draftService.clearVolatileDraft()
            } else {
                set(text: "")
                set(mode: .default)
            }
        case .attach(let attachment):
            state.bindings.composerFocused = false
            actionsSubject.send(.attach(attachment))
        case .handlePasteOrDrop(let providers):
            actionsSubject.send(.handlePasteOrDrop(providers: providers))
        case .enableTextFormatting:
            enableRichTextEditing()
            analyticsService.trackInteraction(name: .MobileRoomComposerFormattingEnabled)
        case .applyComposerFormat(let action):
            applyComposerFormat(action)
        case .composerAction(let action):
            if action == .link {
                createLinkAlert()
            } else {
                wysiwygViewModel.apply(action)
            }
        case .selectedSuggestion(let suggestion):
            handleSuggestion(suggestion)
        case .voiceMessage(let voiceMessageAction):
            processVoiceMessageAction(voiceMessageAction)
        case .plainComposerTextChanged:
            completionSuggestionService.processTextMessage(state.bindings.plainComposerText.string, selectedRange: context.viewState.bindings.selectedRange)
        case .selectedTextChanged:
            completionSuggestionService.processTextMessage(state.bindings.plainComposerText.string, selectedRange: context.viewState.bindings.selectedRange)
        case .didToggleFormattingOptions:
            if context.composerFormattingEnabled {
                if pendingPlainTextMigration != nil || pendingComposerFormatAction != nil {
                    installWysiwygFormattingEditMenuIfNeeded()
                    return
                }
                guard wysiwygViewModel.isContentEmpty, !plainComposerTextRestoringCustomEmojiTokens().string.isEmpty else {
                    installWysiwygFormattingEditMenuIfNeeded()
                    return
                }
                DispatchQueue.main.async { [weak self] in
                    self?.beginPlainTextMigrationFromCurrentComposer()
                    self?.installWysiwygFormattingEditMenuIfNeeded()
                }
            } else {
                uninstallWysiwygFormattingEditMenu()
                context.plainComposerText = NSAttributedString(string: wysiwygViewModel.attributedContent.text.string)
            }
        case .insertComposerText, .insertCustomEmoji, .toggleSetkaInlinePicker, .hideSetkaInlinePicker, .toggleSetkaInlinePickerExpanded, .showBotCommandMenu:
            processSetkaComposerAction(viewAction)
        }
    }
    
    func process(timelineAction: TimelineComposerAction) {
        switch timelineAction {
        case .setMode(mode: let mode):
            if state.composerMode.isComposingNewMessage, mode.isEdit {
                handleSaveDraft(isVolatile: true)
            }
            set(mode: mode)
        case .setText(let plainText, let htmlText):
            if let htmlText, context.composerFormattingEnabled {
                set(text: htmlText)
            } else {
                set(text: plainText)
            }
        case .setFocus:
            state.bindings.composerFocused = true
        case .removeFocus:
            state.bindings.composerFocused = false
        case .clear:
            if let draft = draftService.loadVolatileDraft() {
                handleLoadDraft(draft)
                draftService.clearVolatileDraft()
            } else {
                set(mode: .default)
                set(text: "")
            }
        case .insertBotCommand(let command):
            insertBotCommandText(command)
        }
    }
    
    func loadDraft() async {
        if let initialText {
            set(text: initialText)
            set(mode: .default)
            state.bindings.composerFocused = true
        } else {
            guard case let .success(draft) = await draftService.loadDraft(),
                  let draft else {
                return
            }
            handleLoadDraft(draft)
        }
    }
    
    func saveDraft() {
        handleSaveDraft(isVolatile: false)
    }
    
    // MARK: - Private
    
    private func handleLoadDraft(_ draft: ComposerDraftProxy) {
        if let html = draft.htmlText {
            context.composerFormattingEnabled = true
            DispatchQueue.main.async {
                self.set(text: html)
            }
        } else {
            context.composerFormattingEnabled = false
            set(text: draft.plainText)
        }
        
        switch draft.draftType {
        case .newMessage:
            set(mode: .default)
        case .edit(let eventID):
            set(mode: .edit(originalEventOrTransactionID: .eventID(eventID), type: .default))
        case .reply(let eventID):
            set(mode: .reply(eventID: eventID, replyDetails: .loading(eventID: eventID), isThread: false))
            replyLoadingTask = Task {
                let reply = switch await draftService.getReply(eventID: eventID) {
                case .success(let reply):
                    reply
                case .failure:
                    TimelineItemReply(details: .error(eventID: eventID, message: L10n.commonSomethingWentWrong), isThreaded: false)
                }
                
                guard !Task.isCancelled else {
                    return
                }
                
                set(mode: .reply(eventID: eventID, replyDetails: reply.details, isThread: reply.isThreaded))
            }
        }
    }
    
    private func handleSaveDraft(isVolatile: Bool) {
        let plainText: String
        let htmlText: String?
        let type: ComposerDraftProxy.ComposerDraftType
        
        if context.composerFormattingEnabled {
            if wysiwygViewModel.isContentEmpty, state.composerMode == .default {
                if isVolatile {
                    draftService.clearVolatileDraft()
                } else {
                    Task {
                        await draftService.clearDraft()
                    }
                }
                return
            }
            plainText = wysiwygViewModel.content.markdown
            htmlText = wysiwygViewModel.content.html
        } else {
            if context.plainComposerText.string.isEmpty, state.composerMode == .default {
                if isVolatile {
                    draftService.clearVolatileDraft()
                } else {
                    Task {
                        await draftService.clearDraft()
                    }
                }
                return
            }
            plainText = plainComposerContent.text
            htmlText = nil
        }
        
        switch state.composerMode {
        case .default:
            type = .newMessage
        case .edit(.eventID(let originalEventID), .default):
            type = .edit(eventID: originalEventID)
        case .reply(let eventID, _, _):
            type = .reply(eventID: eventID)
        default:
            if isVolatile {
                draftService.clearVolatileDraft()
            } else {
                Task {
                    await draftService.clearDraft()
                }
            }
            return
        }
        
        if isVolatile {
            draftService.saveVolatileDraft(.init(plainText: plainText, htmlText: htmlText, draftType: type))
        } else {
            Task {
                await draftService.saveDraft(.init(plainText: plainText, htmlText: htmlText, draftType: type))
            }
        }
    }
    
    private var plainComposerContent: PlainComposerContent {
        let attributedString = plainComposerTextRestoringCustomEmojiTokens()
        
        var shouldMakeAnotherPass = false
        var userIDs = Set<String>()
        var containsAtRoom = false
        
        repeat { // Don't enumerate and mutate at the same time, big no no
            shouldMakeAnotherPass = false
            attributedString.enumerateAttribute(.link, in: .init(location: 0, length: attributedString.length), options: []) { value, range, stop in
                guard let value else { return }
                shouldMakeAnotherPass = true
                
                // Remove the attribute so it doesn't get inherited by the new string
                attributedString.removeAttribute(.link, range: range)
                
                if let userID = attributedString.attribute(.MatrixUserID, at: range.location, effectiveRange: nil) as? String {
                    let displayName = attributedString.attribute(.MatrixUserDisplayName, at: range.location, effectiveRange: nil)
                    attributedString.replaceCharacters(in: range, with: "[\(displayName ?? userID)](\(value))")
                    userIDs.insert(userID)
                    stop.pointee = true
                } else if let roomAlias = attributedString.attribute(.MatrixRoomAlias, at: range.location, effectiveRange: nil) as? String {
                    let displayName = attributedString.attribute(.MatrixRoomDisplayName, at: range.location, effectiveRange: nil)
                    attributedString.replaceCharacters(in: range, with: "[\(displayName ?? roomAlias)](\(value))")
                    stop.pointee = true
                } else {
                    return
                }
            }
        } while shouldMakeAnotherPass
        
        repeat {
            shouldMakeAnotherPass = false
            attributedString.enumerateAttribute(.MatrixAllUsersMention, in: .init(location: 0, length: attributedString.length), options: []) { value, range, stop in
                guard value != nil else { return }
                
                shouldMakeAnotherPass = true
                
                // Remove the attribute so it doesn't get inherited by the new string
                attributedString.removeAttribute(.MatrixAllUsersMention, range: range)
                
                attributedString.replaceCharacters(in: range, with: PillUtilities.atRoom)
                containsAtRoom = true
                
                stop.pointee = true
            }
        } while shouldMakeAnotherPass
        
        return .init(text: attributedString.string, mentionedUserIDs: userIDs, containsAtRoomMention: containsAtRoom)
    }
    
    private func sendPlainComposerText() {
        let plainComposerContent = plainComposerContent
        actionsSubject.send(.sendMessage(plain: plainComposerContent.text, html: nil,
                                         mode: state.composerMode,
                                         intentionalMentions: .init(userIDs: plainComposerContent.mentionedUserIDs, atRoom: plainComposerContent.containsAtRoomMention)))
    }
    
    private func processVoiceMessageAction(_ action: ComposerToolbarVoiceMessageAction) {
        switch action {
        case .startRecording:
            state.bindings.composerFormattingEnabled = false
            actionsSubject.send(.voiceMessage(.startRecording))
        case .stopRecording:
            actionsSubject.send(.voiceMessage(.stopRecording))
        case .cancelRecording:
            actionsSubject.send(.voiceMessage(.cancelRecording))
        case .deleteRecording:
            actionsSubject.send(.voiceMessage(.deleteRecording))
        case .startPlayback:
            actionsSubject.send(.voiceMessage(.startPlayback))
        case .pausePlayback:
            actionsSubject.send(.voiceMessage(.pausePlayback))
        case .scrubPlayback(let scrubbing):
            actionsSubject.send(.voiceMessage(.scrubPlayback(scrubbing: scrubbing)))
        case .seekPlayback(let progress):
            actionsSubject.send(.voiceMessage(.seekPlayback(progress: progress)))
        case .send:
            break
        }
    }
    
    private func setupMentionsHandling(mentionDisplayHelper: MentionDisplayHelper) {
        wysiwygViewModel.mentionDisplayHelper = mentionDisplayHelper
        
        wysiwygViewModel.mentionReplacer = ComposerMentionReplacer { [weak self] urlString, string in
            guard let self else {
                return NSMutableAttributedString(string: string)
            }
            
            let attributedString: NSMutableAttributedString
            // This is the all room mention special case
            if urlString == PillUtilities.composerAtRoomURLString {
                attributedString = NSMutableAttributedString(string: string, attributes: [.MatrixAllUsersMention: true])
            } else {
                attributedString = NSMutableAttributedString(string: string, attributes: [.link: URL(string: urlString) as Any])
            }
            
            attributedStringBuilder.addMatrixEntityPermalinkAttributesTo(attributedString)
            
            // In RTE mentions don't need to be handled as links
            attributedString.removeAttribute(.link, range: NSRange(location: 0, length: attributedString.length))
            return attributedString
        }
    }
    
    private func handleSuggestion(_ suggestion: SuggestionItem) {
        switch suggestion.suggestionType {
        case let .user(user):
            guard let url = try? URL(string: matrixToUserPermalink(userId: user.id)) else {
                MXLog.error("Could not build user permalink")
                return
            }
            
            if context.composerFormattingEnabled {
                wysiwygViewModel.setMention(url: url.absoluteString, name: user.id, mentionType: .user)
            } else {
                let attributedString = NSMutableAttributedString(attributedString: state.bindings.plainComposerText)
                mentionBuilder.handleUserMention(for: attributedString, in: suggestion.range, url: url, userID: user.id, userDisplayName: user.displayName)
                state.bindings.plainComposerText = attributedString
                
                let newSelectedRange = NSRange(location: state.bindings.selectedRange.location - suggestion.rawSuggestionText.count, length: 0)
                state.bindings.selectedRange = newSelectedRange
            }
        case .allUsers:
            if context.composerFormattingEnabled {
                wysiwygViewModel.setAtRoomMention()
            } else {
                let attributedString = NSMutableAttributedString(attributedString: state.bindings.plainComposerText)
                mentionBuilder.handleAllUsersMention(for: attributedString, in: suggestion.range)
                state.bindings.plainComposerText = attributedString
                
                let newSelectedRange = NSRange(location: state.bindings.selectedRange.location - suggestion.rawSuggestionText.count, length: 0)
                state.bindings.selectedRange = newSelectedRange
            }
        case let .room(room):
            guard let url = try? URL(string: matrixToRoomAliasPermalink(roomAlias: room.canonicalAlias)) else {
                MXLog.error("Could not build alias permalink")
                return
            }
            
            if context.composerFormattingEnabled {
                wysiwygViewModel.setMention(url: url.absoluteString, name: room.name, mentionType: .room)
            } else {
                let attributedString = NSMutableAttributedString(attributedString: state.bindings.plainComposerText)
                mentionBuilder.handleRoomAliasMention(for: attributedString, in: suggestion.range, url: url, roomAlias: room.canonicalAlias, roomDisplayName: room.name)
                state.bindings.plainComposerText = attributedString
                
                let newSelectedRange = NSRange(location: state.bindings.selectedRange.location - suggestion.rawSuggestionText.count, length: 0)
                state.bindings.selectedRange = newSelectedRange
            }
        case let .command(command):
            insertBotCommand(command, replacing: suggestion.range)
        }
    }
    
    private func processIdentityStatusChanges(_ changes: [IdentityStatusChange]) async {
        for change in changes {
            switch change.changedTo {
            case .verificationViolation:
                guard case let .success(member) = await roomProxy.getMember(userID: change.userId) else {
                    MXLog.error("Failed retrieving room member for identity status change: \(change)")
                    continue
                }
                
                identityPinningViolations[change.userId] = member
            default:
                // clear
                identityPinningViolations[change.userId] = nil
            }
        }
        
        state.canSend = identityPinningViolations.isEmpty
    }
    
    private func set(mode: ComposerMode) {
        if state.composerMode.isLoadingReply, state.composerMode.replyEventID != mode.replyEventID {
            replyLoadingTask?.cancel()
        }
        
        guard mode != state.composerMode else { return }
        
        state.composerMode = mode
        switch mode {
        case .default:
            break
        case .recordVoiceMessage(let audioRecorderState):
            state.audioRecorderState = audioRecorderState
        case .previewVoiceMessage(let audioPlayerState, _, _):
            state.audioPlayerState = audioPlayerState
        case .edit, .reply:
            // Focus composer when switching to reply/edit
            state.bindings.composerFocused = true
        }
    }
    
    private func set(text: String) {
        if context.composerFormattingEnabled {
            wysiwygViewModel.textView.flushPills()
            wysiwygViewModel.setHtmlContent(text)
        } else {
            let attributedString = NSMutableAttributedString(string: text)
            
            parseUserMentionsMarkdown(text) { range, url in
                // Call your handleUserMention function here
                attributedString.addAttribute(.link, value: url, range: range)
            }
            
            let matches = MatrixEntityRegex.allUsersRegex.matches(in: attributedString.string)
            for match in matches {
                attributedString.addAttribute(.MatrixAllUsersMention, value: true, range: match.range)
            }
            
            attributedStringBuilder.addMatrixEntityPermalinkAttributesTo(attributedString)
            
            state.bindings.plainComposerText = attributedString
        }
    }
    
    private func parseUserMentionsMarkdown(_ text: String, callback: (NSRange, URL) -> Void) {
        // Define the regex pattern
        let pattern = "\\[(.*?)\\]\\(https://matrix\\.to/#/(@.*?)\\)"
        
        // Create the regex
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return
        }
        
        // Find matches in the input text
        let nsText = text as NSString
        let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: nsText.length))
        
        // Process each match
        for match in matches.sorted(by: { $0.range.length > $1.range.length }) {
            // Extract the display name, user ID, and full URL
            guard match.numberOfRanges == 3 else { continue }
            
            let userIDRange = match.range(at: 2)
            let fullRange = match.range(at: 0)
            
            let userID = nsText.substring(with: userIDRange)
            let fullURLString = "https://matrix.to/#/\(userID)"
            
            if let url = URL(string: fullURLString) {
                callback(fullRange, url)
            }
        }
    }
    
    private func insertCustomEmoji(_ sticker: SetkaSticker) {
        let token = SetkaEmojiHelper.inlineEmojiToken(for: sticker)
        
        guard state.bindings.composerFormattingEnabled else {
            insertCustomEmojiAttachmentInPlainComposer(sticker: sticker, token: token)
            state.bindings.composerFocused = true
            return
        }
        
        let emojiHTML = SetkaEmojiHelper.inlineEmojiHTML(for: sticker, token: token)
        let mergedHTML: String
        let existingHTML = !wysiwygViewModel.content.html.isEmpty ? wysiwygViewModel.content.html : Self.basicHTML(from: wysiwygViewModel.attributedContent.text.string)
        let selection = wysiwygViewModel.attributedContent.selection
        mergedHTML = Self.replacePlainTextRange(in: existingHTML,
                                                range: selection,
                                                with: emojiHTML)
        
        DispatchQueue.main.async {
            self.wysiwygViewModel.textView.flushPills()
            self.wysiwygViewModel.setHtmlContent(mergedHTML)
            self.state.bindings.composerFocused = true
        }
    }
    
    private func insertCustomEmojiAttachmentInPlainComposer(sticker: SetkaSticker, token: String) {
        let attributedString = NSMutableAttributedString(attributedString: state.bindings.plainComposerText)
        let safeRange = Self.clampedRange(state.bindings.selectedRange, in: attributedString.length)
        let font = fontForInsertion(in: attributedString, at: safeRange.location)
        let foregroundColor = colorForInsertion(in: attributedString, at: safeRange.location)
        
        let replacementString: NSAttributedString
        if let attachment = customEmojiAttachment(for: sticker, font: font, image: customEmojiImage(for: sticker)) {
            let attachmentString = NSMutableAttributedString(attachment: attachment)
            attachmentString.addAttributes([.font: font,
                                            .foregroundColor: foregroundColor,
                                            .SetkaCustomEmojiToken: token],
                                           range: NSRange(location: 0, length: attachmentString.length))
            replacementString = attachmentString
            attributedString.replaceCharacters(in: safeRange, with: replacementString)
            state.bindings.plainComposerText = attributedString
            let cursorLocation = safeRange.location + replacementString.length
            state.bindings.selectedRange = NSRange(location: cursorLocation, length: 0)
            return
        }
        
        // Cache miss — insert token, then swap for an inline-sized image attachment when loaded.
        let tokenString = NSAttributedString(string: token, attributes: [.font: font,
                                                                         .foregroundColor: foregroundColor,
                                                                         .SetkaCustomEmojiToken: token])
        attributedString.replaceCharacters(in: safeRange, with: tokenString)
        state.bindings.plainComposerText = attributedString
        let cursorLocation = safeRange.location + tokenString.length
        state.bindings.selectedRange = NSRange(location: cursorLocation, length: 0)
        
        Task { @MainActor in
            guard let image = await loadCustomEmojiImage(for: sticker),
                  let attachment = customEmojiAttachment(for: sticker, font: font, image: image) else {
                return
            }
            
            let current = NSMutableAttributedString(attributedString: state.bindings.plainComposerText)
            var replaced = false
            current.enumerateAttribute(.SetkaCustomEmojiToken, in: NSRange(location: 0, length: current.length), options: []) { value, range, stop in
                guard let value = value as? String, value == token,
                      current.attribute(.attachment, at: range.location, effectiveRange: nil) == nil else {
                    return
                }
                let attachmentString = NSMutableAttributedString(attachment: attachment)
                attachmentString.addAttributes([.font: font,
                                                .foregroundColor: foregroundColor,
                                                .SetkaCustomEmojiToken: token],
                                               range: NSRange(location: 0, length: attachmentString.length))
                current.replaceCharacters(in: range, with: attachmentString)
                replaced = true
                stop.pointee = true
            }
            if replaced {
                state.bindings.plainComposerText = current
            }
        }
    }
    
    private func plainComposerTextRestoringCustomEmojiTokens() -> NSMutableAttributedString {
        let attributedString = NSMutableAttributedString(attributedString: context.plainComposerText)
        
        var shouldMakeAnotherPass = false
        repeat {
            shouldMakeAnotherPass = false
            attributedString.enumerateAttribute(.SetkaCustomEmojiToken, in: NSRange(location: 0, length: attributedString.length), options: []) { value, range, stop in
                guard let token = value as? String else {
                    return
                }
                shouldMakeAnotherPass = true
                attributedString.replaceCharacters(in: range, with: NSAttributedString(string: token))
                stop.pointee = true
            }
        } while shouldMakeAnotherPass
        
        return attributedString
    }
    
    private func customEmojiAttachment(for sticker: SetkaSticker, font: UIFont, image: UIImage?) -> NSTextAttachment? {
        guard let image else {
            return nil
        }
        
        let targetSize = max(font.lineHeight, 18)
        let baselineOffset = font.descender + (font.lineHeight - targetSize) / 2.0
        
        let attachment = NSTextAttachment()
        attachment.image = image
        attachment.bounds = CGRect(x: 0, y: baselineOffset, width: targetSize, height: targetSize)
        return attachment
    }
    
    private func customEmojiImage(for sticker: SetkaSticker) -> UIImage? {
        guard let mediaProvider = context.mediaProvider,
              let url = URL(string: sticker.mxcUrl),
              let mediaSource = try? MediaSourceProxy(url: url, mimeType: sticker.mimeType) else {
            return nil
        }
        
        let pointSize = CGSize(width: 44, height: 44)
        return mediaProvider.imageFromSource(mediaSource, size: pointSize)
            ?? mediaProvider.imageFromSource(mediaSource)
    }
    
    private func loadCustomEmojiImage(for sticker: SetkaSticker) async -> UIImage? {
        guard let mediaProvider = context.mediaProvider,
              let url = URL(string: sticker.mxcUrl),
              let mediaSource = try? MediaSourceProxy(url: url, mimeType: sticker.mimeType) else {
            return nil
        }
        
        let pointSize = CGSize(width: 44, height: 44)
        if let cached = mediaProvider.imageFromSource(mediaSource, size: pointSize)
            ?? mediaProvider.imageFromSource(mediaSource) {
            return cached
        }
        
        switch await mediaProvider.loadImageFromSource(mediaSource, size: pointSize) {
        case .success(let image):
            return image
        case .failure:
            switch await mediaProvider.loadImageFromSource(mediaSource, size: nil) {
            case .success(let image):
                return image
            case .failure:
                return nil
            }
        }
    }
    
    private func fontForInsertion(in attributedString: NSAttributedString, at location: Int) -> UIFont {
        guard attributedString.length > 0 else {
            return .preferredFont(forTextStyle: .body)
        }
        let safeIndex = min(max(location, 0), attributedString.length - 1)
        return attributedString.attribute(.font, at: safeIndex, effectiveRange: nil) as? UIFont ?? .preferredFont(forTextStyle: .body)
    }
    
    private func colorForInsertion(in attributedString: NSAttributedString, at location: Int) -> UIColor {
        guard attributedString.length > 0 else {
            return .compound.textPrimary
        }
        let safeIndex = min(max(location, 0), attributedString.length - 1)
        return attributedString.attribute(.foregroundColor, at: safeIndex, effectiveRange: nil) as? UIColor ?? .compound.textPrimary
    }
    
    private static func basicHTML(from plain: String) -> String {
        plain
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n", with: "<br>")
    }
    
    private static func clampedRange(_ range: NSRange, in length: Int) -> NSRange {
        let safeLocation = max(0, min(range.location, length))
        let safeLength = max(0, min(range.length, length - safeLocation))
        return NSRange(location: safeLocation, length: safeLength)
    }
    
    private static func replacePlainTextRange(in html: String, range: NSRange, with replacementHTML: String) -> String {
        let plainLength = htmlPlainTextLength(html)
        let start = max(0, min(range.location, plainLength))
        let end = max(start, min(range.location + range.length, plainLength))
        
        guard let startHTMLIndex = htmlIndex(forPlainTextOffset: start, in: html),
              let endHTMLIndex = htmlIndex(forPlainTextOffset: end, in: html) else {
            return html + replacementHTML
        }
        
        return String(html[..<startHTMLIndex]) + replacementHTML + String(html[endHTMLIndex...])
    }
    
    private static func htmlPlainTextLength(_ html: String) -> Int {
        var length = 0
        var index = html.startIndex
        while index < html.endIndex {
            let char = html[index]
            if char == "<" {
                if let close = html[index...].firstIndex(of: ">") {
                    index = html.index(after: close)
                } else {
                    index = html.endIndex
                }
                continue
            }
            if char == "&", let semicolon = html[index...].firstIndex(of: ";") {
                length += 1
                index = html.index(after: semicolon)
                continue
            }
            length += 1
            index = html.index(after: index)
        }
        return length
    }
    
    private static func htmlIndex(forPlainTextOffset offset: Int, in html: String) -> String.Index? {
        if offset <= 0 { return html.startIndex }
        
        var plainCount = 0
        var index = html.startIndex
        while index < html.endIndex {
            if plainCount >= offset {
                return index
            }
            
            let char = html[index]
            if char == "<" {
                if let close = html[index...].firstIndex(of: ">") {
                    index = html.index(after: close)
                } else {
                    return html.endIndex
                }
                continue
            }
            if char == "&", let semicolon = html[index...].firstIndex(of: ";") {
                plainCount += 1
                index = html.index(after: semicolon)
                continue
            }
            
            plainCount += 1
            index = html.index(after: index)
        }
        
        return html.endIndex
    }
    
    private func enableRichTextEditing() {
        state.bindings.composerFormattingEnabled = true
        state.bindings.composerFocused = true
    }
    
    private func applyComposerFormat(_ action: ComposerAction) {
        let selection = state.bindings.selectedRange
        
        if !context.composerFormattingEnabled {
            pendingPlainTextMigration = (plainComposerTextRestoringCustomEmojiTokens(), selection)
            pendingComposerFormatAction = action
            enableRichTextEditing()
            installWysiwygFormattingEditMenuIfNeeded()
            analyticsService.trackInteraction(name: .MobileRoomComposerFormattingEnabled)
            
            if hasAppeard {
                completePendingPlainTextMigrationIfNeeded()
                if let pendingAction = pendingComposerFormatAction {
                    pendingComposerFormatAction = nil
                    performComposerFormatAction(pendingAction)
                }
            }
            return
        }
        
        performComposerFormatAction(action)
    }
    
    private func performComposerFormatAction(_ action: ComposerAction) {
        if action == .link {
            createLinkAlert()
        } else {
            wysiwygViewModel.apply(action)
        }
    }
    
    private func beginPlainTextMigrationFromCurrentComposer() {
        pendingPlainTextMigration = (plainComposerTextRestoringCustomEmojiTokens(), state.bindings.selectedRange)
        completePendingPlainTextMigrationIfNeeded()
    }
    
    private func completePendingPlainTextMigrationIfNeeded() {
        guard let pending = pendingPlainTextMigration else { return }
        pendingPlainTextMigration = nil
        
        wysiwygViewModel.textView.flushPills()
        if !pending.text.string.isEmpty {
            wysiwygViewModel.setMarkdownContent(pending.text.string)
        }
        wysiwygViewModel.select(range: pending.selection)
    }
    
    private func migratePlainTextToWysiwyg(preservingSelection selection: NSRange) {
        pendingPlainTextMigration = (plainComposerTextRestoringCustomEmojiTokens(), selection)
        completePendingPlainTextMigrationIfNeeded()
    }
    
    private func installWysiwygFormattingEditMenuIfNeeded() {
        guard context.composerFormattingEnabled else { return }
        
        let textView = wysiwygViewModel.textView
        
        if wysiwygFormattingEditMenuDelegate == nil {
            wysiwygFormattingEditMenuDelegate = ComposerTextViewFormattingDelegate(formatItemsProvider: { [weak self] in
                self?.state.bindings.formatItems ?? []
            }, onFormatAction: { [weak self] action in
                self?.process(viewAction: .applyComposerFormat(action: action))
            })
        }
        
        guard textView.delegate !== wysiwygFormattingEditMenuDelegate else { return }
        wysiwygFormattingEditMenuDelegate?.install(on: textView)
    }
    
    private func uninstallWysiwygFormattingEditMenu() {
        wysiwygFormattingEditMenuDelegate?.uninstall()
        wysiwygFormattingEditMenuDelegate = nil
    }
    
    private func createLinkAlert() {
        let linkAction = wysiwygViewModel.getLinkAction()
        currentLinkData = WysiwygLinkData(action: linkAction,
                                          range: wysiwygViewModel.attributedContent.selection,
                                          url: linkAction.url ?? "",
                                          text: "")
        
        let urlBinding: Binding<String> = .init { [weak self] in
            self?.currentLinkData?.url ?? ""
        } set: { [weak self] value in
            self?.currentLinkData?.url = value
        }
        
        let textBinding: Binding<String> = .init { [weak self] in
            self?.currentLinkData?.text ?? ""
        } set: { [weak self] value in
            self?.currentLinkData?.text = value
        }
        
        switch linkAction {
        case .createWithText:
            state.bindings.alertInfo = makeCreateWithTextAlertInfo(urlBinding: urlBinding, textBinding: textBinding)
        case .create:
            state.bindings.alertInfo = makeSetUrlAlertInfo(urlBinding: urlBinding, isEdit: false)
        case .edit:
            state.bindings.alertInfo = makeEditChoiceAlertInfo(urlBinding: urlBinding)
        case .disabled:
            break
        }
    }
    
    private func makeCreateWithTextAlertInfo(urlBinding: Binding<String>, textBinding: Binding<String>) -> AlertInfo<UUID> {
        AlertInfo(id: UUID(),
                  title: L10n.richTextEditorCreateLink,
                  primaryButton: AlertInfo<UUID>.AlertButton(title: L10n.actionCancel) {
                      self.restoreComposerSelectedRange()
                  },
                  secondaryButton: AlertInfo<UUID>.AlertButton(title: L10n.actionSave) {
                      self.restoreComposerSelectedRange()
                      self.createLinkWithText()
                      
                  },
                  textFields: [AlertInfo<UUID>.AlertTextField(placeholder: L10n.commonText,
                                                              text: textBinding,
                                                              autoCapitalization: .never,
                                                              autoCorrectionDisabled: false),
                               AlertInfo<UUID>.AlertTextField(placeholder: L10n.richTextEditorUrlPlaceholder,
                                                              text: urlBinding,
                                                              autoCapitalization: .never,
                                                              autoCorrectionDisabled: true)])
    }
    
    private func makeSetUrlAlertInfo(urlBinding: Binding<String>, isEdit: Bool) -> AlertInfo<UUID> {
        AlertInfo(id: UUID(),
                  title: isEdit ? L10n.richTextEditorEditLink : L10n.richTextEditorCreateLink,
                  primaryButton: AlertInfo<UUID>.AlertButton(title: L10n.actionCancel) {
                      self.restoreComposerSelectedRange()
                  },
                  secondaryButton: AlertInfo<UUID>.AlertButton(title: L10n.actionSave) {
                      self.restoreComposerSelectedRange()
                      self.setLink()
                      
                  },
                  textFields: [AlertInfo<UUID>.AlertTextField(placeholder: L10n.richTextEditorUrlPlaceholder,
                                                              text: urlBinding,
                                                              autoCapitalization: .never,
                                                              autoCorrectionDisabled: true)])
    }
    
    private func makeEditChoiceAlertInfo(urlBinding: Binding<String>) -> AlertInfo<UUID> {
        AlertInfo(id: UUID(),
                  title: L10n.richTextEditorEditLink,
                  primaryButton: AlertInfo<UUID>.AlertButton(title: L10n.actionRemove, role: .destructive) {
                      self.restoreComposerSelectedRange()
                      self.removeLinks()
                  },
                  verticalButtons: [AlertInfo<UUID>.AlertButton(title: L10n.actionEdit) {
                      self.state.bindings.alertInfo = nil
                      DispatchQueue.main.async {
                          self.state.bindings.alertInfo = self.makeSetUrlAlertInfo(urlBinding: urlBinding, isEdit: true)
                      }
                  }])
    }
    
    private func restoreComposerSelectedRange() {
        guard let currentLinkData else { return }
        wysiwygViewModel.select(range: currentLinkData.range)
    }
    
    private func setLink() {
        guard let currentLinkData else { return }
        wysiwygViewModel.applyLinkOperation(.setLink(urlString: currentLinkData.url))
    }
    
    private func createLinkWithText() {
        guard let currentLinkData else { return }
        wysiwygViewModel.applyLinkOperation(.createLink(urlString: currentLinkData.url,
                                                        text: currentLinkData.text))
    }
    
    private func removeLinks() {
        wysiwygViewModel.applyLinkOperation(.removeLinks)
    }
    
    private func focusComposerIfHardwareKeyboardConnected() {
        // The simulator always detects the hardware keyboard as connected
        #if !targetEnvironment(simulator)
        if GCKeyboard.coalesced != nil {
            MXLog.info("Hardware keyboard is connected")
            state.bindings.composerFocused = true
        }
        
        NotificationCenter.default.addObserver(self, selector: #selector(hardwareKeyboardDidConnect), name: .GCKeyboardDidConnect, object: nil)
        #endif
    }
    
    // periphery:ignore:parameters notification
    @objc private func hardwareKeyboardDidConnect(_ notification: Notification) {
        MXLog.info("Did connect hardware keyboard")
        state.bindings.composerFocused = true
    }
}

private extension ComposerToolbarViewModel {
    func bindRoomBotCommands() {
        SetkaBotCommandService.commandsPublisher(forRoomID: roomProxy.id)
            .map { !$0.isEmpty }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .weakAssign(to: \.state.hasBotCommands, on: self)
            .store(in: &cancellables)
    }
    
    func observeIdentityStatusChanges() {
        let identityStatusChangesPublisher = roomProxy.identityStatusChangesPublisher.receive(on: DispatchQueue.main)
        Task { [weak self] in
            for await changes in identityStatusChangesPublisher.values {
                guard !Task.isCancelled else { return }
                await self?.processIdentityStatusChanges(changes)
            }
        }
        .store(in: &cancellables)
    }
    
    func processSetkaComposerAction(_ viewAction: ComposerToolbarViewAction) {
        switch viewAction {
        case .insertComposerText(let text):
            let updated = NSMutableAttributedString(attributedString: state.bindings.plainComposerText)
            updated.append(NSAttributedString(string: text))
            state.bindings.plainComposerText = updated
            completionSuggestionService.processTextMessage(updated.string, selectedRange: context.viewState.bindings.selectedRange)
        case .insertCustomEmoji(let sticker):
            insertCustomEmoji(sticker)
        case .toggleSetkaInlinePicker:
            state.bindings.showSetkaInlinePicker.toggle()
            if !state.bindings.showSetkaInlinePicker {
                state.bindings.isSetkaInlinePickerExpanded = false
            }
        case .hideSetkaInlinePicker:
            state.bindings.showSetkaInlinePicker = false
            state.bindings.isSetkaInlinePickerExpanded = false
        case .toggleSetkaInlinePickerExpanded:
            guard state.bindings.showSetkaInlinePicker else { return }
            state.bindings.isSetkaInlinePickerExpanded.toggle()
        case .showBotCommandMenu:
            showBotCommandMenu()
        default:
            break
        }
    }
    
    func insertBotCommand(_ command: SetkaBotCommand, replacing range: NSRange) {
        insertBotCommandText(command.slashCommand, replacing: range)
    }
    
    func insertBotCommandText(_ command: String, replacing range: NSRange? = nil) {
        completionSuggestionService.setSuggestionTrigger(nil)
        let insertion = command.hasSuffix(" ") ? command : "\(command) "
        
        if context.composerFormattingEnabled {
            set(text: insertion)
            state.bindings.composerFocused = true
            return
        }
        
        let current = NSMutableAttributedString(attributedString: state.bindings.plainComposerText)
        let fullRange = NSRange(location: 0, length: current.length)
        if let range {
            let replaceRange = NSIntersectionRange(range, fullRange)
            if replaceRange.length > 0 {
                current.replaceCharacters(in: replaceRange, with: insertion)
                state.bindings.plainComposerText = current
                state.bindings.selectedRange = NSRange(location: replaceRange.location + (insertion as NSString).length, length: 0)
                state.bindings.composerFocused = true
                return
            }
        }
        
        set(text: insertion)
        state.bindings.selectedRange = NSRange(location: (insertion as NSString).length, length: 0)
        state.bindings.composerFocused = true
    }
    
    func showBotCommandMenu() {
        if context.composerFormattingEnabled {
            if wysiwygViewModel.isContentEmpty {
                set(text: "/")
            }
            state.bindings.composerFocused = true
            completionSuggestionService.processTextMessage(wysiwygViewModel.content.markdown,
                                                           selectedRange: context.viewState.bindings.selectedRange)
            return
        }
        
        if state.bindings.plainComposerText.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            set(text: "/")
            state.bindings.selectedRange = NSRange(location: 1, length: 0)
        }
        state.bindings.composerFocused = true
        completionSuggestionService.processTextMessage(state.bindings.plainComposerText.string,
                                                       selectedRange: state.bindings.selectedRange)
    }
}

private extension LinkAction {
    var url: String? {
        guard case .edit(let url) = self else {
            return nil
        }
        return url
    }
}

private final class ComposerMentionReplacer: MentionReplacer {
    let replacementForMentionClosure: (_ urlString: String, _ text: String) -> (NSAttributedString?)
    
    init(replacementForMentionClosure: @escaping (String, String) -> (NSAttributedString?)) {
        self.replacementForMentionClosure = replacementForMentionClosure
    }
    
    /// There is no internal Markdown to RTE switch implemented yet in the room so this one is never called
    func postProcessMarkdown(in attributedString: NSAttributedString) -> NSAttributedString {
        attributedString
    }
    
    /// There is no internal RTE to Markdown switch implemented yet in the room so this one is never called
    func restoreMarkdown(in attributedString: NSAttributedString) -> String {
        attributedString.string
    }
    
    func replacementForMention(_ url: String, text: String) -> NSAttributedString? {
        replacementForMentionClosure(url, text)
    }
}

// MARK: - Mocks

extension ComposerToolbarViewModel {
    enum MockMode { case editing, recordVoiceMessage, previewVoiceMessage(isUploading: Bool), reply(isLoading: Bool) }
    
    static func mock(focused: Bool = false,
                     message: String = "",
                     mockMode: MockMode? = nil,
                     hasSuggestions: Bool = false,
                     canSend: Bool = true) -> ComposerToolbarViewModel {
        let suggestions: [SuggestionItem] = if hasSuggestions {
            [.init(suggestionType: .user(.init(id: "@user_mention_1:matrix.org", displayName: "User 1", avatarURL: nil)), range: .init(), rawSuggestionText: ""),
             .init(suggestionType: .user(.init(id: "@user_mention_2:matrix.org", displayName: "User 2", avatarURL: .mockMXCUserAvatar)), range: .init(), rawSuggestionText: "")]
        } else {
            []
        }
        
        let roomProxy = JoinedRoomProxyMock(.init())
        
        if !canSend {
            roomProxy.identityStatusChangesPublisher = .init([.init(userId: RoomMemberProxyMock.mockAlice.userID, changedTo: .verificationViolation)])
        }
        
        let wysiwygViewModel = WysiwygComposerViewModel()
        let viewModel = ComposerToolbarViewModel(roomProxy: roomProxy,
                                                 wysiwygViewModel: wysiwygViewModel,
                                                 completionSuggestionService: CompletionSuggestionServiceMock(configuration: .init(suggestions: suggestions)),
                                                 mediaProvider: MediaProviderMock(.init()),
                                                 mentionDisplayHelper: ComposerMentionDisplayHelper.mock,
                                                 appSettings: .volatile(),
                                                 analyticsService: AnalyticsServiceMock(.init()),
                                                 composerDraftService: ComposerDraftServiceMock(.init()))
        viewModel.state.bindings.composerFocused = focused
        viewModel.state.bindings.plainComposerText = NSAttributedString(string: message)
        
        switch mockMode {
        case .editing:
            viewModel.state.composerMode = .edit(originalEventOrTransactionID: .eventID(""), type: .default)
        case .recordVoiceMessage:
            viewModel.state.composerMode = .recordVoiceMessage(state: AudioRecorderState())
        case .previewVoiceMessage(let isUploading):
            viewModel.state.composerMode = .previewVoiceMessage(state: AudioPlayerState(id: .recorderPreview,
                                                                                        title: L10n.commonVoiceMessage,
                                                                                        duration: 10.0),
                                                                waveform: .data(Array(repeating: 1.0, count: 1000)),
                                                                isUploading: isUploading)
        case .reply(let isLoading):
            let replyDetails: TimelineItemReplyDetails = if isLoading {
                .loading(eventID: "")
            } else {
                .loaded(sender: .init(id: "", displayName: "Test"),
                        eventID: "",
                        eventContent: .message(.text(.init(body: "Hello World!"))))
            }
            viewModel.state.composerMode = .reply(eventID: UUID().uuidString, replyDetails: replyDetails, isThread: false)
        case nil:
            break
        }
        
        return viewModel
    }
}

private struct PlainComposerContent {
    let text: String
    let mentionedUserIDs: Set<String>
    let containsAtRoomMention: Bool
}

extension NSAttributedString.Key {
    static let SetkaCustomEmojiToken: NSAttributedString.Key = .init("SetkaCustomEmojiToken")
}
