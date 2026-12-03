//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Compound
import MatrixRustSDK
import SwiftUI
import SwiftUIIntrospect
import WysiwygComposer

struct ComposerToolbar: View {
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.setkaCustomization) private var setkaCustomization
    
    @ObservedObject var context: ComposerToolbarViewModel.Context
    
    var setkaComposerService: SetkaComposerService?
    var setkaRoomUIState: SetkaRoomUIState?
    var roomID: String?
    var clientProxy: ClientProxyProtocol?
    var onSendSticker: ((SetkaSticker) -> Void)?
    var onStartVideoNote: (() async -> Void)?

    @FocusState private var composerFocused: Bool
    @State private var frame: CGRect = .zero
    @State private var showSetkaPlusPromo = false
    @State private var setkaRecordMode: SetkaComposerRecordMode = .voice
    @State private var lastKeyboardHeight: CGFloat = 336
    /// Keyboard height captured when the panel opens, so expanding it cannot inflate the next collapse.
    @State private var panelBaseKeyboardHeight: CGFloat = 336
    @StateObject private var setkaInputHost = SetkaComposerInputHost()
    @FocusState private var stickerSearchFocused: Bool
    /// Sits above the sticker grid so the grid can stay the keyboard and this field can take focus.
    private let stickerSearchRowHeight: CGFloat = 44
    
    /// - When Liquid Glass is available, the buttons and composer are all 44pt x 44pt.
    /// - On iOS 18 and below, the main buttons are 30pt x 30pt and the composer is 42pt high, so some
    ///   additional padding is required to centre the buttons vertically when there's a single line of text,
    ///   but preserve their position (using bottom alignment) when there's 2 or more lines of text.
    private var buttonVerticalPadding: CGFloat {
        Compound.supportsGlass ? 0 : 6
    }
    
    /// - When Liquid Glass is available, the buttons and composer are all 44pt x 44pt.
    /// - On iOS 18 and below, the trailing button is 36pt x 36pt and the composer is 42pt high, so some
    ///   additional padding is required to centre the button (and maintain alignment as described above).
    private var trailingButtonVerticalPadding: CGFloat {
        Compound.supportsGlass ? 0 : 3
    }
    
    var body: some View {
        VStack(spacing: 0) {
            if shouldShowInlineSuggestions, !isCommandSuggestionList {
                suggestionView
                    .padding(.horizontal, 8)
                    .padding(.bottom, 4)
                    .allowsHitTesting(true)
            }

            toolbarContent
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
                .readFrame($frame)
                .zIndex(1)
                .disabled(!context.viewState.canSend)
                .animation(nil, value: context.showSetkaInlinePicker)

            // Same 44pt as the amount taken out of the keyboard slot, so the composer block does not move.
            stickerSearchRow
                .background(Color.compound.bgCanvasDefault)
                .opacity(context.showSetkaInlinePicker ? 1 : 0)
                .animation(.spring(duration: 0.4, bounce: 0.12), value: context.showSetkaInlinePicker)
                .frame(height: stickerSearchRowHeight)
                .frame(height: context.showSetkaInlinePicker ? stickerSearchRowHeight : 0)
                .clipped()
                .allowsHitTesting(context.showSetkaInlinePicker)
        }
        .padding(.bottom, setkaInputHost.expansionInset)
        .animation(.spring(duration: 0.4, bounce: 0.12), value: setkaInputHost.expansionInset)
        .environment(\.setkaComposerInputHost, setkaInputHost)
        .animation(.easeOut(duration: 0.15), value: context.viewState.suggestions)
        .safeAreaInset(edge: .top) {
            if !context.viewState.isRoomEncrypted, setkaCustomization.showEncryptionStatus {
                Label {
                    Text(L10n.commonNotEncrypted)
                        .font(.compound.bodySM)
                        .foregroundStyle(.compound.textSecondary)
                } icon: {
                    CompoundIcon(\.lockOff, size: .xSmall, relativeTo: .compound.bodyMD)
                        .foregroundStyle(.compound.iconInfoPrimary)
                }
                .padding(4.0)
            }
        }
        .alert(item: $context.alertInfo)
        .sheet(isPresented: $showSetkaPlusPromo) {
            if let clientProxy {
                SetkaPlusPromoView(clientProxy: clientProxy)
            }
        }
    }

    @ViewBuilder
    private var toolbarContent: some View {
        if context.composerFormattingEnabled,
           verticalSizeClass != .compact,
           context.composerExpanded {
            suggestionView
                .padding(.leading, -5)
                .padding(.trailing, -8)
        }

        topBar
    }
    
    private var suggestionView: some View {
        CompletionSuggestionView(mediaProvider: context.mediaProvider,
                                 items: context.viewState.suggestions,
                                 showBackgroundShadow: !context.composerExpanded) { suggestion in
            context.send(viewAction: .selectedSuggestion(suggestion))
        }
    }
    
    private var topBar: some View {
        topBarLayout {
            mainTopBarContent
            
            if context.viewState.isUploading {
                ProgressView()
                    .scaledFrame(size: Compound.supportsGlass ? 44 : 36, relativeTo: .compound.headingLG)
                    .scaledPadding(.vertical, trailingButtonVerticalPadding, relativeTo: .compound.headingLG)
            } else if context.viewState.isVoiceMessageModeActivated, context.viewState.showSendButton {
                // The text composer (which hosts the regular send button) is hidden while previewing a recording.
                sendButton
                    .scaledFrame(size: Compound.supportsGlass ? 44 : 36, relativeTo: .compound.headingLG)
                    .scaledPadding(.vertical, trailingButtonVerticalPadding, relativeTo: .compound.headingLG)
            } else if !context.viewState.showSendButton {
                voiceMessageRecordingButton(mode: context.viewState.isVoiceMessageModeActivated ? .recording : .idle)
                    .scaledPadding(.vertical, trailingButtonVerticalPadding, relativeTo: .compound.headingLG)
            }
        }
        .animation(.linear(duration: 0.15), value: context.viewState.composerMode)
    }
    
    private var topBarLayout: some Layout {
        HStackLayout(alignment: .bottom, spacing: 6)
    }
    
    private var mainTopBarContent: some View {
        ZStack(alignment: .bottom) {
            topBarLayout {
                RoomAttachmentPicker(context: context)
                    .scaledPadding(.vertical, buttonVerticalPadding, relativeTo: .compound.headingLG)
                messageComposer
            }
            .opacity(context.viewState.isVoiceMessageModeActivated ? 0 : 1)
            
            if context.viewState.isVoiceMessageModeActivated {
                voiceMessageContent
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    
    private var sendButton: some View {
        Button(action: sendMessage) {
            CompoundIcon(sendButtonIcon, size: .small, relativeTo: .compound.headingLG)
                .foregroundStyle(Color.white)
                .frame(width: 32, height: 32)
                .background(sendButtonBackground, in: Circle())
        }
        .accessibilityLabel(context.viewState.sendButtonAccessibilityLabel)
        .disabled(context.viewState.sendButtonDisabled)
        .animation(.linear(duration: 0.1).disabledDuringTests(), value: context.viewState.sendButtonDisabled)
        .keyboardShortcut(.return, modifiers: [.command])
        .accessibilityIdentifier(A11yIdentifiers.roomScreen.sendButton)
        .buttonStyle(.plain)
    }

    private var sendButtonIcon: KeyPath<CompoundIcons, Image> {
        switch context.viewState.sendButtonMode {
        case .send: \.sendSolid
        case .edit: \.check
        }
    }

    private var sendButtonBackground: Color {
        guard !context.viewState.sendButtonDisabled else { return .clear }
        return setkaCustomization.accentColor ?? Color.compound.bgActionPrimaryRest
    }

    private var shouldShowInlineSuggestions: Bool {
        verticalSizeClass != .compact
            && !context.composerExpanded
            && !context.showSetkaInlinePicker
            && !context.viewState.suggestions.isEmpty
    }

    private var isCommandSuggestionList: Bool {
        context.viewState.suggestions.contains {
            if case .command = $0.suggestionType { return true }
            return false
        }
    }

    private func publishOverlayCommandSuggestions() {
        if context.showSetkaInlinePicker || context.composerExpanded {
            setkaRoomUIState?.clearOverlayCommandSuggestions()
            return
        }
        setkaRoomUIState?.updateOverlayCommandSuggestions(context.viewState.suggestions) { [context] suggestion in
            context.send(viewAction: .selectedSuggestion(suggestion))
        }
    }
    
    private var messageComposer: some View {
        MessageComposer(plainComposerText: $context.plainComposerText,
                        presendCallback: $context.presendCallback,
                        selectedRange: $context.selectedRange,
                        composerView: composerView,
                        mode: context.viewState.composerMode,
                        placeholder: placeholder,
                        composerFormattingEnabled: context.composerFormattingEnabled,
                        showResizeGrabber: false,
                        plainTextTrailingInset: composerTrailingTextInset,
                        trailingInputAccessory: setkaComposerTrailingInputAccessory,
                        isExpanded: $context.composerExpanded,
                        formatItemsProvider: { context.formatItems },
                        onFormatAction: { action in
                            context.send(viewAction: .applyComposerFormat(action: action))
                        }) {
            sendMessage()
        } editAction: {
            context.send(viewAction: .editLastMessage)
        } pasteAction: { providers in
            context.send(viewAction: .handlePasteOrDrop(providers: providers))
        } cancellationAction: {
            switch context.viewState.composerMode {
            case .edit:
                context.send(viewAction: .cancelEdit)
            case .reply:
                context.send(viewAction: .cancelReply)
            default:
                break
            }
        } onAppearAction: {
            context.send(viewAction: .composerAppeared)
        }
        .onDisappear {
            context.send(viewAction: .composerDisappeared)
        }
        .environmentObject(context)
        .focused($composerFocused)
        .accessibilityIdentifier(A11yIdentifiers.roomScreen.messageComposer)
        .onTapGesture {
            if context.showSetkaInlinePicker {
                stickerSearchFocused = false
                setkaInputHost.hide()
                context.send(viewAction: .hideSetkaInlinePicker)
                composerFocused = true
                return
            }
            guard !composerFocused else { return }
            composerFocused = true
        }
        .onChange(of: context.composerFocused) { _, newValue in
            guard composerFocused != newValue else { return }
            
            composerFocused = newValue
        }
        .onChange(of: composerFocused) { _, newValue in
            context.composerFocused = newValue
            guard !newValue else { return }
            // Search lives outside the keyboard. Losing composer focus for that field must keep the panel.
            DispatchQueue.main.async {
                guard !stickerSearchFocused, context.showSetkaInlinePicker else { return }
                setkaInputHost.hide()
                context.send(viewAction: .hideSetkaInlinePicker)
            }
        }
        .onChange(of: context.plainComposerText) {
            context.send(viewAction: .plainComposerTextChanged)
        }
        .onChange(of: context.composerFormattingEnabled) {
            context.send(viewAction: .didToggleFormattingOptions)
        }
        .onChange(of: context.selectedRange) {
            context.send(viewAction: .selectedTextChanged)
        }
        .onChange(of: context.showSetkaInlinePicker) { _, isVisible in
            setkaRoomUIState?.isInlinePickerVisible = isVisible
            if !isVisible {
                setkaRoomUIState?.setStickerPreviewGestureActive(false)
                stickerSearchFocused = false
                setkaInputHost.searchQuery = ""
                setkaInputHost.hide()
            }
            publishOverlayCommandSuggestions()
        }
        .onChange(of: stickerSearchFocused) { _, focused in
            setkaInputHost.focusSearch(focused)
        }
        .onReceive(keyboardHeightPublisher) { height, _ in
            // Ignore the panel's own frame, or the next open would shrink by another search row.
            guard height > 0,
                  !context.showSetkaInlinePicker,
                  !setkaInputHost.isShowingPanel,
                  !stickerSearchFocused else { return }
            lastKeyboardHeight = height
        }
        .onAppear {
            composerFocused = context.composerFocused
            setkaRoomUIState?.isInlinePickerVisible = context.showSetkaInlinePicker
            publishOverlayCommandSuggestions()
        }
        .onDisappear {
            setkaRoomUIState?.isInlinePickerVisible = false
            setkaRoomUIState?.setStickerPreviewGestureActive(false)
            setkaRoomUIState?.clearOverlayCommandSuggestions()
        }
        .onChange(of: context.viewState.suggestions) { _, _ in
            publishOverlayCommandSuggestions()
        }
    }
    
    private var composerTrailingTextInset: CGFloat {
        var inset: CGFloat = 0
        if context.viewState.showBotCommandButton {
            inset += 28
        }
        if setkaComposerService != nil {
            inset += 34
        }
        if context.viewState.showSendButton {
            inset += 38
        }
        return inset
    }
    
    private var setkaComposerTrailingInputAccessory: AnyView? {
        guard !context.viewState.isVoiceMessageModeActivated else { return nil }
        let showSlash = context.viewState.showBotCommandButton
        let showEmoji = setkaComposerService != nil
        let showSend = context.viewState.showSendButton
        guard showSlash || showEmoji || showSend else { return nil }
        
        return AnyView(HStack(spacing: 2) {
            if showSlash {
                botCommandMenuButton
            }
            if showEmoji {
                setkaInlinePickerButton
            }
            if showSend {
                sendButton
            }
        }
        .animation(.easeOut(duration: 0.15), value: showSend)
        .animation(.easeOut(duration: 0.15), value: showSlash))
    }
    
    private func sendMessage() {
        // Allow the inner TextField do apply any final processing before
        // sending e.g. accepting current autocorrection.
        // Fixes https://github.com/element-hq/element-x-ios/issues/3216
        context.presendCallback?()
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            context.send(viewAction: .sendMessage)
        }
    }
    
    private var placeholder: String {
        switch context.viewState.composerMode {
        case .reply(_, _, let isThread):
            return isThread ? L10n.actionReplyInThread : composerPlaceholder
        default:
            return composerPlaceholder
        }
    }
    
    private var composerPlaceholder: String {
        L10n.richTextEditorComposerPlaceholder
    }
    
    private func toggleSetkaInlinePickerFromButton() {
        let willShow = !context.showSetkaInlinePicker
        if willShow {
            setkaInputHost.searchQuery = ""
            stickerSearchFocused = false
            panelBaseKeyboardHeight = lastKeyboardHeight
            setkaInputHost.show(stickerPanel, height: stickerGridHeight(expanded: false))
            composerFocused = true
        } else {
            stickerSearchFocused = false
            setkaInputHost.hide()
        }
        context.send(viewAction: .toggleSetkaInlinePicker)
    }
    
    private var setkaInlinePickerButton: some View {
        Button {
            toggleSetkaInlinePickerFromButton()
        } label: {
            // Same frame for both glyphs so swapping them never shifts the neighbours.
            Image(systemName: context.showSetkaInlinePicker ? "keyboard" : "face.smiling")
                .font(.system(size: Compound.supportsGlass ? 20 : 18, weight: .medium))
                .frame(width: Compound.supportsGlass ? 32 : 28, height: Compound.supportsGlass ? 32 : 28)
                .foregroundStyle(Color.compound.iconSecondary)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, options: .speed(1.35), value: context.showSetkaInlinePicker)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: context.showSetkaInlinePicker)
        .accessibilityLabel(UntranslatedL10n.a11yRoomComposerStickers)
    }

    private var stickerSearchRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.compound.iconSecondary)
            TextField(UntranslatedL10n.screenRoomComposerStickersSearch, text: $setkaInputHost.searchQuery)
                .textFieldStyle(.plain)
                .font(.compound.bodyMD)
                .focused($stickerSearchFocused)
                .submitLabel(.search)
                .introspect(.textField, on: .supportedVersions) { textField in
                    setkaInputHost.registerSearchField(textField)
                }
            if !setkaInputHost.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button {
                    setkaInputHost.searchQuery = ""
                    stickerSearchFocused = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.compound.iconSecondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.compound.bgSubtleSecondary, in: Capsule())
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
    }

    private var stickerPanel: AnyView {
        guard let setkaComposerService, let roomID else {
            return AnyView(EmptyView())
        }
        return AnyView(SetkaInlinePickerView(composerService: setkaComposerService,
                                             roomID: roomID,
                                             mediaProvider: context.mediaProvider,
                                             setkaRoomUIState: setkaRoomUIState,
                                             onInsertEmoji: { token in
                                                 context.send(viewAction: .insertComposerText(token))
                                             },
                                             onInsertCustomEmoji: { sticker in
                                                 context.send(viewAction: .insertCustomEmoji(sticker))
                                             },
                                             onSendSticker: { sticker in
                                                 onSendSticker?(sticker)
                                             },
                                             onOpenPlus: {
                                                 showSetkaPlusPromo = true
                                             },
                                             isExpanded: context.isSetkaInlinePickerExpanded,
                                             onToggleExpanded: {
                                                 let expanded = !setkaInputHost.panelExpanded
                                                 setkaInputHost.setExpanded(expanded, height: stickerGridHeight(expanded: expanded))
                                                 context.send(viewAction: .toggleSetkaInlinePickerExpanded)
                                             },
                                             onOpenPackEditor: {
                                                 if setkaComposerService.isPlusActive {
                                                     setkaRoomUIState?.showPackEditor = true
                                                 } else {
                                                     showSetkaPlusPromo = true
                                                 }
                                             },
                                             externalSearch: setkaInputHost))
    }
    
    private var botCommandMenuButton: some View {
        Button {
            context.send(viewAction: .showBotCommandMenu)
        } label: {
            Text("/")
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .frame(width: 28, height: 28)
                .foregroundStyle(Color.compound.iconSecondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(UntranslatedL10n.a11yRoomComposerBotCommands)
    }
    
    /// Grid fills the keyboard slot minus the search row, so the composer stays put when the two swap.
    private func stickerGridHeight(expanded: Bool) -> CGFloat {
        let keyboard = max(setkaInputHost.isShowingPanel ? panelBaseKeyboardHeight : lastKeyboardHeight, 280)
        let compact = max(keyboard - stickerSearchRowHeight, 240)
        guard expanded else { return compact }
        let screenHeight = UIScreen.main.bounds.height
        return min(max(compact + 220, screenHeight * 0.62), screenHeight - 220)
    }
    
    private var keyboardHeightPublisher: AnyPublisher<(CGFloat, Double), Never> {
        let willChange = NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)
        let willHide = NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)
        
        return Publishers.Merge(willChange, willHide)
            .map { notification -> (CGFloat, Double) in
                let duration = notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0
                if notification.name == UIResponder.keyboardWillHideNotification {
                    return (0, duration)
                }
                guard let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else {
                    return (0, duration)
                }
                return (max(0, UIScreen.main.bounds.height - frame.minY), duration)
            }
            .eraseToAnyPublisher()
    }
    
    private var composerView: WysiwygComposerView {
        WysiwygComposerView(placeholder: placeholder,
                            placeholderColor: .compound.textSecondary,
                            viewModel: context.viewState.wysiwygViewModel,
                            itemProviderHelper: ItemProviderHelper(),
                            keyCommands: context.viewState.keyCommands) { provider in
            context.send(viewAction: .handlePasteOrDrop(providers: [provider]))
        }
    }
    
    private class ItemProviderHelper: WysiwygItemProviderHelper {
        func isPasteSupported(for itemProvider: NSItemProvider) -> Bool {
            itemProvider.isSupportedForPasteOrDrop
        }
    }
    
    // MARK: - Voice message
    
    @ViewBuilder
    private var voiceMessageContent: some View {
        // Display the voice message composer above to keep the focus and keep the keyboard open if it's already open.
        switch context.viewState.composerMode {
        case .recordVoiceMessage(let state):
            topBarLayout {
                voiceMessageTrashButton
                    .scaledPadding(.vertical, buttonVerticalPadding, relativeTo: .compound.headingLG)
                VoiceMessageRecordingComposer(recorderState: state)
            }
        case .previewVoiceMessage(let state, let waveform, let isUploading):
            topBarLayout {
                voiceMessageTrashButton
                    .scaledPadding(.vertical, buttonVerticalPadding, relativeTo: .compound.headingLG)
                voiceMessagePreviewComposer(audioPlayerState: state, waveform: waveform)
            }
            .disabled(isUploading)
        default:
            EmptyView()
        }
    }
    
    private func voiceMessageRecordingButton(mode: VoiceMessageRecordingButtonMode) -> some View {
        SetkaVoiceMessageRecordingButton(mode: mode,
                                         recordMode: setkaRecordMode,
                                         onToggleRecordMode: {
                                             setkaRecordMode = setkaRecordMode == .voice ? .video : .voice
                                         },
                                         onStartVoiceRecording: {
                                             context.send(viewAction: .voiceMessage(.startRecording))
                                         },
                                         onStopVoiceRecording: {
                                             context.send(viewAction: .voiceMessage(.stopRecording))
                                         },
                                         onStartVideoNote: {
                                             Task {
                                                 await onStartVideoNote?()
                                             }
                                         })
    }
    
    private var voiceMessageTrashButton: some View {
        VoiceMessageTrashButton {
            context.send(viewAction: .voiceMessage(.deleteRecording))
        }
        .accessibilityLabel(L10n.a11yDelete)
    }
    
    private func voiceMessagePreviewComposer(audioPlayerState: AudioPlayerState, waveform: WaveformSource) -> some View {
        VoiceMessagePreviewComposer(playerState: audioPlayerState, waveform: waveform) {
            context.send(viewAction: .voiceMessage(.startPlayback))
        } onPause: {
            context.send(viewAction: .voiceMessage(.pausePlayback))
        } onSeek: { progress in
            context.send(viewAction: .voiceMessage(.seekPlayback(progress: progress)))
        } onScrubbing: { isScrubbing in
            context.send(viewAction: .voiceMessage(.scrubPlayback(scrubbing: isScrubbing)))
        }
    }
}

struct ComposerToolbarButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        if #available(iOS 26, *) {
            configuration.label
                .modifier(GlassStyle())
        } else {
            configuration.label
                .modifier(FlatStyle(isPressed: configuration.isPressed))
        }
    }
    
    @available(iOS 26, *)
    private struct GlassStyle: ViewModifier {
        @Environment(\.isEnabled) private var isEnabled
        
        func body(content: Content) -> some View {
            if isEnabled {
                label(content: content)
                    .snapshotableGlassEffect(.regular.interactive(),
                                             snapshotBackground: .compound.bgSubtleSecondary,
                                             in: .circle)
            } else {
                label(content: content)
                    .background(.compound.bgSubtlePrimary, in: .circle)
            }
        }
        
        func label(content: Content) -> some View {
            content
                .foregroundStyle(isEnabled ? .compound.iconPrimary : .compound.iconDisabled)
                .scaledPadding(10, relativeTo: .compound.headingLG)
        }
    }
    
    private struct FlatStyle: ViewModifier {
        @Environment(\.isEnabled) private var isEnabled
        
        let isPressed: Bool
        
        func body(content: Content) -> some View {
            content
                .foregroundStyle(.compound.iconOnSolidPrimary)
                .scaledPadding(5, relativeTo: .compound.headingLG)
                .background(backgroundColor(isPressed: isPressed), in: .circle)
        }
        
        private func backgroundColor(isPressed: Bool) -> Color {
            guard isEnabled else { return .compound.bgActionPrimaryDisabled }
            return isPressed ? .compound.bgActionPrimaryPressed : .compound.bgActionPrimaryRest
        }
    }
}

// MARK: - Previews

struct ComposerToolbar_Previews: PreviewProvider, TestablePreview {
    static let timelineViewModel = TimelineViewModel.mock
    
    static let viewModel = ComposerToolbarViewModel.mock()
    static let editingViewModel = ComposerToolbarViewModel.mock(message: "Hello, Wrold!", mockMode: .editing)
    static let multiLineViewModel = ComposerToolbarViewModel.mock(message: "Hello, World! This is a loooong message that wraps onto multiple lines.")
    static let voiceMessageRecordingViewModel = ComposerToolbarViewModel.mock(mockMode: .recordVoiceMessage)
    static let voiceMessagePreviewViewModel = ComposerToolbarViewModel.mock(mockMode: .previewVoiceMessage(isUploading: false))
    static let voiceMessageUploadingViewModel = ComposerToolbarViewModel.mock(mockMode: .previewVoiceMessage(isUploading: true))
    static let replyLoadingViewModel = ComposerToolbarViewModel.mock(mockMode: .reply(isLoading: true))
    static let replyLoadedViewModel = ComposerToolbarViewModel.mock(mockMode: .reply(isLoading: false))
    static let suggestionsViewModel = ComposerToolbarViewModel.mock(hasSuggestions: true)
    static let disabledViewModel = ComposerToolbarViewModel.mock(canSend: false)
    
    static var previews: some View {
        VStack(spacing: 8) {
            ComposerToolbar(context: viewModel.context)
            ComposerToolbar(context: editingViewModel.context)
            ComposerToolbar(context: multiLineViewModel.context)
                .padding(.bottom)
            
            ComposerToolbar(context: voiceMessageRecordingViewModel.context)
            ComposerToolbar(context: voiceMessagePreviewViewModel.context)
            ComposerToolbar(context: voiceMessageUploadingViewModel.context)
                .padding(.bottom)
            
            ComposerToolbar(context: disabledViewModel.context)
        }
        
        // Putting them in a VStack allows the completion suggestion preview to work properly in tests
        VStack(spacing: 8) {
            ComposerToolbar(context: suggestionsViewModel.context)
        }
        .previewDisplayName("With Suggestions")
        
        VStack(spacing: 8) {
            ComposerToolbar(context: replyLoadingViewModel.context)
            ComposerToolbar(context: replyLoadedViewModel.context)
        }
        .environmentObject(timelineViewModel.context)
        .previewDisplayName("Reply")
    }
}
