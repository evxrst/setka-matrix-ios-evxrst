//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Compound
import SwiftUI
import SwiftUIIntrospect
import UIKit
import WysiwygComposer

struct RoomScreen: View {
    @ObservedObject private var context: RoomScreenViewModelType.Context
    @ObservedObject private var timelineContext: TimelineViewModelType.Context
    let composerToolbar: ComposerToolbar
    @ObservedObject var setkaSharedPackPreviewModel: SetkaSharedPackPreviewModel
    @ObservedObject var setkaRoomUIState: SetkaRoomUIState
    var setkaComposerService: SetkaComposerService
    var clientProxy: ClientProxyProtocol
    var onSendVideoNote: (URL) -> Void

    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverEnabled
    @Environment(\.compactMediaPlayer) private var compactMediaPlayer
    @Environment(\.setkaCustomization) private var setkaCustomization
    @ObservedObject private var setkaCustomizationStore = SetkaCustomizationStore.shared

    @State private var showSetkaPlusPromo = false
    @State private var isCompactPlayerVisible = false
    @State private var navigationGestureController = RoomNavigationGestureController()
    
    enum MarkAsReadSource {
        case up
        case down
    }
    
    /// Which scroll button (if any) currently has the "Mark as read" pill displayed alongside it.
    /// Set when the user long-presses one of the scroll buttons; the pill anchors to that button.
    @State private var markAsReadSource: MarkAsReadSource?
    
    init(context: RoomScreenViewModelType.Context,
         timelineContext: TimelineViewModelType.Context,
         composerToolbar: ComposerToolbar,
         setkaSharedPackPreviewModel: SetkaSharedPackPreviewModel,
         setkaRoomUIState: SetkaRoomUIState,
         setkaComposerService: SetkaComposerService,
         clientProxy: ClientProxyProtocol,
         onSendVideoNote: @escaping (URL) -> Void) {
        self.context = context
        self.timelineContext = timelineContext
        self.composerToolbar = composerToolbar
        self.setkaSharedPackPreviewModel = setkaSharedPackPreviewModel
        self.setkaRoomUIState = setkaRoomUIState
        self.setkaComposerService = setkaComposerService
        self.clientProxy = clientProxy
        self.onSendVideoNote = onSendVideoNote
    }
    
    var body: some View {
        TimelineView(timelineContext: timelineContext)
            .overlay {
                // Sits below the bottom-trailing overlay in z-order, so taps on the pill or
                // buttons still go to them; taps anywhere else dismiss the pill.
                if markAsReadSource != nil {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { dismissMarkAsReadPill() }
                }
            }
            .overlay(alignment: .bottom) {
                // Telegram-style: the panel rises from behind the composer, so clip it at the timeline's bottom edge.
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    if !setkaRoomUIState.overlayCommandSuggestions.isEmpty {
                        CompletionSuggestionView(mediaProvider: context.mediaProvider,
                                                 items: setkaRoomUIState.overlayCommandSuggestions) { suggestion in
                            setkaRoomUIState.onSelectOverlayCommand?(suggestion)
                        }
                        .transition(.move(edge: .bottom))
                    }
                }
                .clipped()
                .animation(.spring(response: 0.3, dampingFraction: 0.9), value: setkaRoomUIState.overlayCommandSuggestions.isEmpty)
            }
            .overlay(alignment: .bottomTrailing) {
                VStack(alignment: .trailing, spacing: 16) {
                    HStack(spacing: 8) {
                        if markAsReadSource == .up {
                            markAsReadPill
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                        jumpToReadMarkerButton
                    }
                    HStack(spacing: 8) {
                        if markAsReadSource == .down {
                            markAsReadPill
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                        TimelineScrollButton(isHidden: !timelineContext.viewState.shouldShowScrollToBottomButton
                                                || !setkaRoomUIState.overlayCommandSuggestions.isEmpty,
                                             showsBadge: scrollToBottomShowsBadge,
                                             onLongPress: scrollToBottomShowsBadge ? { revealMarkAsReadPill(source: .down) } : nil) {
                            dismissMarkAsReadPill()
                            timelineContext.send(viewAction: .scrollToBottom)
                        }
                        .accessibilityIdentifier(A11yIdentifiers.roomScreen.scrollToBottom)
                    }
                }
                .padding()
                .animation(.elementDefault, value: markAsReadSource)
            }
            .background {
                SetkaChatWallpaperView(style: setkaCustomizationStore.wallpaperStyle(for: context.viewState.roomID),
                                       customization: setkaCustomization,
                                       mediaProvider: context.mediaProvider)
            }
            // The player/pinned chrome is a banner (not a separate overlay) so the floating date badge stacks below it.
            .topBanners([
                TopBannerLayer(verticalBanners: [
                    TopBannerItem(roomChatTopChrome, isVisible: isRoomChatTopChromeVisible),
                    TopBannerItem(liveLocationBanner, isVisible: context.viewState.isSharingLiveLocation && !isVoiceOverEnabled)
                ]),
                // This can overlay on top of the stacked banners
                TopBannerLayer(knockRequestsBanner, isVisible: context.viewState.shouldSeeKnockRequests)
            ], footer: dateBadge)
            .safeAreaInset(edge: .top, spacing: 0) {
                if context.viewState.isSharingLiveLocation, isVoiceOverEnabled {
                    liveLocationBanner
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    RoomScreenFooterView(details: context.viewState.footerDetails,
                                         mediaProvider: context.mediaProvider) { action in
                        context.send(viewAction: .footerViewAction(action))
                    }
                    
                    composer
                        .padding(.top, 8)
                        .background(Color.compound.bgCanvasDefault.ignoresSafeArea())
                        .environmentObject(timelineContext)
                        .environment(\.timelineContext, timelineContext)
                        // Make sure the reply header honours the hideTimelineMedia setting too.
                        .environment(\.shouldAutomaticallyLoadImages, !timelineContext.viewState.hideTimelineMedia)
                }
            }
            .toolbarRole(RoomHeaderView.toolbarRole)
            .navigationTitle(L10n.screenRoomTitle) // Hidden but used for back button text.
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .animation(.easeOut(duration: 0.22), value: isCompactPlayerVisible)
            .toolbarBackground(.visible, for: .navigationBar) // Fix the toolbar's background.
            .setkaToolbarBackground(setkaCustomization.topBarBackgroundColor)
            .toolbarBloom(hasSearchBar: false)
            .homeNavigationBarWithoutScrollBlur()
            .overlay { loadingIndicator }
            .overlay { stickerPreviewOverlay }
            .alert(item: $context.alertInfo)
            .timelineMediaPreview(viewModel: $context.mediaPreviewViewModel)
            .onChange(of: pillSourceButtonIsVisible) { _, isVisible in
                if !isVisible { dismissMarkAsReadPill() }
            }
            .onReceive(compactMediaPlayerVisibilityPublisher) { isVisible in
                isCompactPlayerVisible = isVisible
            }
            .onChange(of: setkaRoomUIState.shouldBlockInteractivePop) { _, shouldBlock in
                navigationGestureController.setPreviewGestureActive(shouldBlock)
            }
            .onChange(of: setkaRoomUIState.isInlinePickerVisible) { _, isVisible in
                navigationGestureController.setInlinePickerVisible(isVisible)
            }
            .onAppear {
                Task { @MainActor in
                    await timelineContext.viewState.preloadRoomMedia?()
                }
            }
            .onDisappear {
                // The navigation controller is shared with the screens below, so always restore its gestures.
                navigationGestureController.setInlinePickerVisible(false)
                navigationGestureController.setPreviewGestureActive(false)
                setkaRoomUIState.isInlinePickerVisible = false
                setkaRoomUIState.updateStickerPreview(nil)
                // Keep Telegram-style mini-player alive when leaving the room mid-playback.
                let keepAlive = compactMediaPlayer?.isVisible == true
                if !keepAlive {
                    timelineContext.send(viewAction: .handleAudioPlayerAction(.stopAll))
                    compactMediaPlayer?.dismiss()
                }
            }
            .introspect(.navigationStack, on: .supportedVersions, scope: .ancestor) { navigationController in
                navigationGestureController.attach(navigationController)
                navigationGestureController.setInlinePickerVisible(setkaRoomUIState.isInlinePickerVisible)
                navigationGestureController.setPreviewGestureActive(setkaRoomUIState.shouldBlockInteractivePop)
            }
            .track(screen: .Room)
            .sentryTrace("\(Self.self)")
            .sheet(isPresented: $setkaSharedPackPreviewModel.isPresented) {
                SetkaSharedPackPreviewView(model: setkaSharedPackPreviewModel,
                                           mediaProvider: context.mediaProvider,
                                           onOpenPlus: { showSetkaPlusPromo = true },
                                           onImported: {
                                               Task { await setkaComposerService.refresh() }
                                           })
            }
            .sheet(isPresented: $showSetkaPlusPromo) {
                SetkaPlusPromoView(clientProxy: clientProxy)
            }
            .fullScreenCover(isPresented: $setkaRoomUIState.showVideoNoteComposer) {
                SetkaVideoNoteComposerView(autoStartRecording: setkaRoomUIState.autoStartVideoNoteRecording) { videoURL in
                    setkaRoomUIState.showVideoNoteComposer = false
                    setkaRoomUIState.autoStartVideoNoteRecording = false
                    onSendVideoNote(videoURL)
                } onCancel: {
                    setkaRoomUIState.showVideoNoteComposer = false
                    setkaRoomUIState.autoStartVideoNoteRecording = false
                }
            }
            .onChange(of: setkaRoomUIState.showVideoNoteComposer) { _, isShowing in
                guard isShowing else { return }
                // Playback is already stopped in `prepareForVideoNoteRecording` without
                // deactivating AVAudioSession — do not tear it down again here.
                compactMediaPlayer?.dismiss()
            }
            .sheet(isPresented: $setkaRoomUIState.showPackEditor) {
                SetkaInlinePackEditorView(setkaAPIService: SetkaAPIService(clientProxy: clientProxy),
                                          isPlusActive: setkaComposerService.isPlusActive,
                                          mediaProvider: context.mediaProvider) {
                    Task { await setkaComposerService.refresh() }
                }
            }
            .environment(\.setkaSharedPackImportHandler) { token in
                setkaSharedPackPreviewModel.present(token: token)
            }
    }
    
    private var roomChatTopChrome: some View {
        RoomChatTopChrome(mediaPlayer: compactMediaPlayer,
                          isPlayerVisible: isCompactPlayerVisible,
                          pinnedState: context.viewState.shouldShowPinnedEventsBanner ? context.viewState.pinnedEventsBannerState : nil,
                          onPinnedMainTap: { context.send(viewAction: .tappedPinnedEventsBanner) },
                          onPinnedViewAllTap: { context.send(viewAction: .viewAllPins) })
    }
    
    private var isRoomChatTopChromeVisible: Bool {
        let showsPinned = context.viewState.shouldShowPinnedEventsBanner && !context.viewState.pinnedEventsBannerState.isEmpty
        return isCompactPlayerVisible || showsPinned
    }
    
    private var liveLocationBanner: some View {
        LiveLocationSharingBannerView {
            context.send(viewAction: .tappedOpenLiveLocation)
        } onStop: {
            context.send(viewAction: .tappedStopLiveLocation)
        }
    }
    
    private var pinnedItemsBanner: some View {
        PinnedItemsBannerView(state: context.viewState.pinnedEventsBannerState,
                              onMainButtonTap: { context.send(viewAction: .tappedPinnedEventsBanner) },
                              onViewAllButtonTap: { context.send(viewAction: .viewAllPins) })
    }

    private var knockRequestsBanner: some View {
        KnockRequestsBannerView(requests: context.viewState.displayedKnockRequests,
                                onDismiss: dismissKnockRequestsBanner,
                                onAccept: context.viewState.canAcceptKnocks ? acceptKnockRequest : nil,
                                onViewAll: onViewAllKnockRequests,
                                mediaProvider: context.mediaProvider)
            .padding(.top, 16)
    }
    
    @ViewBuilder
    private var dateBadge: some View {
        if !isVoiceOverEnabled {
            FloatingDateBadge(dateText: timelineContext.floatingDate?.formattedDateSeparator()) {
                timelineContext.send(viewAction: .scrollToFirstItemForCurrentDate)
            }
        }
    }
    
    private func dismissKnockRequestsBanner() {
        context.send(viewAction: .dismissKnockRequests)
    }
    
    private var compactMediaPlayerVisibilityPublisher: AnyPublisher<Bool, Never> {
        if let compactMediaPlayer {
            return compactMediaPlayer.$isVisible.eraseToAnyPublisher()
        }
        return Just(false).eraseToAnyPublisher()
    }
    
    private func acceptKnockRequest(eventID: String) {
        context.send(viewAction: .acceptKnock(eventID: eventID))
    }
    
    private func onViewAllKnockRequests() {
        context.send(viewAction: .viewKnockRequests)
    }
    
    @ViewBuilder
    private var jumpToReadMarkerButton: some View {
        if timelineContext.viewState.shouldShowJumpToReadMarker {
            TimelineScrollButton(direction: .up,
                                 showsBadge: true) {
                revealMarkAsReadPill(source: .up)
            } callback: {
                dismissMarkAsReadPill()
                timelineContext.send(viewAction: .scrollToReadMarker)
            }
        }
    }
    
    private var markAsReadPill: some View {
        Button {
            timelineContext.send(viewAction: .markAllAsRead)
            dismissMarkAsReadPill()
        } label: {
            markAsReadPillLabel
        }
    }
    
    @ViewBuilder
    private var markAsReadPillLabel: some View {
        // Font scales with Dynamic Type via the Compound token; padding is a fixed point value
        // so the pill grows with the text instead of growing twice over.
        let label = Label {
            Text(L10n.screenRoomlistMarkAsRead)
        } icon: {
            CompoundIcon(\.markAsRead, size: .medium, relativeTo: .compound.bodyLG)
        }
        .font(.compound.bodyLG)
        .foregroundStyle(.compound.textPrimary)
        .padding(.horizontal, 20)
        .padding(.vertical, 20)
        if #available(iOS 26, *) {
            label.glassEffect(.regular.interactive(), in: Capsule())
        } else {
            label.background(.regularMaterial, in: Capsule())
        }
    }
    
    private func revealMarkAsReadPill(source: MarkAsReadSource) {
        markAsReadSource = source
    }
    
    private func dismissMarkAsReadPill() {
        markAsReadSource = nil
    }
    
    /// Whether the scroll button that the pill is anchored to is still being rendered.
    /// Used to dismiss an orphaned pill when the source button gets hidden — without
    /// this, the pill can render alongside an invisible button. Returns `true` when no
    /// pill is shown so the `onChange` doesn't fire spuriously when the source clears.
    private var pillSourceButtonIsVisible: Bool {
        switch markAsReadSource {
        case .up: timelineContext.viewState.shouldShowJumpToReadMarker
        case .down: timelineContext.viewState.shouldShowScrollToBottomButton
        case .none: true
        }
    }
    
    /// Hide the new-messages dot when the jump-to-read-marker feature is disabled.
    private var scrollToBottomShowsBadge: Bool {
        timelineContext.viewState.jumpToReadMarkerEnabled
            && timelineContext.viewState.bindings.hasNewMessagesAtBottom
    }
    
    @ViewBuilder
    private var composer: some View {
        if context.viewState.hasSuccessor {
            tombstonedDialogue
        } else if context.viewState.canSendMessage, !ProcessInfo.isRunningAccessibilityTests {
            // We are not sure why but when wrapped in the room screen the composer toolbar breaks the accessibility tests
            composerToolbar
        } else if context.viewState.isSetkaChannel {
            setkaChannelBottomBar
        } else {
            ComposerDisabledView()
        }
    }
    
    private var setkaChannelBottomBar: some View {
        Button {
            context.send(viewAction: .toggleChannelNotifications)
        } label: {
            Group {
                if context.viewState.channelBottomBarInProgress {
                    ProgressView()
                        .tint(.compound.textPrimary)
                } else {
                    Text(context.viewState.channelNotificationsMuted
                        ? UntranslatedL10n.screenSetkaChannelEnableNotifications
                        : UntranslatedL10n.screenSetkaChannelDisableNotifications)
                        .font(.compound.bodyLGSemibold)
                        .foregroundStyle(Color.compound.textPrimary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(Color.compound.bgSubtleSecondary, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(context.viewState.channelBottomBarInProgress)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.compound.bgCanvasDefault.ignoresSafeArea(edges: .bottom))
    }

    private var tombstonedDialogue: some View {
        VStack(spacing: 16) {
            Text(L10n.screenRoomTimelineTombstonedRoomMessage)
                .font(.compound.bodyMD)
                .foregroundStyle(.compound.textPrimary)
            
            Button {
                context.send(viewAction: .displaySuccessorRoom)
            } label: {
                Text(L10n.screenRoomTimelineTombstonedRoomAction)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.compound(.primary, size: .medium))
        }
        .padding(.top, 16)
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
        .highlight(gradient: .compound.info, borderColor: .compound.borderInfoSubtle)
    }
    
    @ViewBuilder
    private var loadingIndicator: some View {
        if timelineContext.viewState.showLoading {
            ProgressView()
                .progressViewStyle(.circular)
                .tint(.compound.textPrimary)
                .padding(16)
                .background(.ultraThickMaterial)
                .cornerRadius(8)
        }
    }

    @ViewBuilder
    private var stickerPreviewOverlay: some View {
        if let previewState = setkaRoomUIState.stickerPreviewState,
           setkaRoomUIState.isStickerPreviewGestureActive {
            ZStack {
                Color.black.opacity(0.42)
                    .ignoresSafeArea()

                stickerPreview(sticker: previewState.sticker)
            }
            .allowsHitTesting(false)
            .transition(.opacity)
            .animation(.easeInOut(duration: 0.16), value: previewState.sticker.id)
        }
    }

    private func stickerPreview(sticker: SetkaSticker) -> some View {
        Group {
            if let url = URL(string: sticker.mxcUrl) {
                LoadableImage(url: url, mediaProvider: context.mediaProvider) {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Color.compound.bgSubtleSecondary)
                }
            } else {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.compound.bgSubtleSecondary)
            }
        }
        .frame(width: 220, height: 220)
        .padding(18)
        .background {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color.compound.bgCanvasDefault.opacity(0.96))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(Color.compound.borderInteractiveSecondary.opacity(0.35), lineWidth: 1)
        }
        .id(sticker.id)
        .transition(.opacity.combined(with: .scale(scale: 0.98)))
    }
    
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        // .principal + .primaryAction works better than .navigation leading + trailing
        // as the latter disables interaction in the action button for rooms with long names
        ToolbarItem(placement: .principal) {
            RoomHeaderView(roomName: context.viewState.roomTitle,
                           roomSubtitle: roomHeaderSubtitle,
                           roomSubtitleColor: roomHeaderSubtitleColor,
                           roomAvatar: context.viewState.roomAvatar,
                           dmRecipientVerificationState: context.viewState.dmRecipientVerificationState,
                           roomHistorySharingState: context.viewState.roomHistorySharingState,
                           titleColor: setkaCustomization.topBarTextColor,
                           statusEmojiMxc: context.viewState.dmStatusEmojiMxc,
                           badgeEmojiMxc: context.viewState.dmBadgeEmojiMxc,
                           mediaProvider: context.mediaProvider) {
                context.send(viewAction: .displayRoomDetails)
            }
        }
        
        if !ProcessInfo.processInfo.isiOSAppOnMac {
            if context.viewState.shouldShowCallButton {
                RoomCallControlsToolbar(viewState: context.viewState) { isVoiceCall in
                    context.send(viewAction: .displayCall(isVoiceCall: isVoiceCall))
                }
            }
        }
        
        if context.viewState.roomThreadListEnabled {
            if #available(iOS 26, *) {
                ToolbarSpacer(.fixed, placement: .primaryAction)
            }
            
            ToolbarItem(placement: .primaryAction) {
                Button {
                    context.send(viewAction: .displayThreadList)
                } label: {
                    CompoundIcon(\.threads)
                }
            }
        }
    }
    
    /// Typing wins over presence (Telegram-style); presence only for direct chats.
    private var roomHeaderSubtitle: String? {
        if let typing = SetkaTypingStatus.headerText(members: context.viewState.typingMembers,
                                                     isDM: context.viewState.isDirect || context.viewState.isDM) {
            return typing
        }
        if context.viewState.isSetkaChannel {
            return context.viewState.channelSubscribersText
        }
        return context.viewState.dmPresenceText
    }
    
    private var roomHeaderSubtitleColor: Color? {
        if SetkaTypingStatus.headerText(members: context.viewState.typingMembers,
                                        isDM: context.viewState.isDirect || context.viewState.isDM) != nil {
            return .compound.textSecondary
        }
        if context.viewState.isSetkaChannel {
            return .compound.textSecondary
        }
        if context.viewState.isDMPresenceLoading {
            return .compound.textSecondary
        }
        if context.viewState.dmPresenceText == UntranslatedL10n.screenRoomDmBotStatus
            || context.viewState.dmPresenceText == UntranslatedL10n.screenRoomDmServiceNotifications {
            return .compound.textSecondary
        }
        if context.viewState.dmPresenceText == "В сети" {
            return .green
        }
        return .compound.textSecondary
    }
}

private extension View {
    /// Applies a custom navigation bar background colour when the user has set one in Setka customization.
    func setkaToolbarBackground(_ color: Color?) -> some View {
        toolbarBackground(color ?? Color.compound.bgCanvasDefault, for: .navigationBar)
    }
}

extension RoomScreen {
    static func previewRoom(context: RoomScreenViewModelType.Context,
                            timelineContext: TimelineViewModelType.Context,
                            composerToolbar: ComposerToolbar) -> RoomScreen {
        let clientProxy = ClientProxyMock(.init())
        let setkaAPI = SetkaAPIService(clientProxy: clientProxy)
        return RoomScreen(context: context,
                          timelineContext: timelineContext,
                          composerToolbar: composerToolbar,
                          setkaSharedPackPreviewModel: SetkaSharedPackPreviewModel(setkaAPIService: setkaAPI),
                          setkaRoomUIState: SetkaRoomUIState(),
                          setkaComposerService: SetkaComposerService(apiService: setkaAPI),
                          clientProxy: clientProxy,
                          onSendVideoNote: { _ in })
    }
}

private final class RoomNavigationGestureController {
    private weak var navigationController: UINavigationController?
    private var isPreviewGestureActive = false
    private var isInlinePickerVisible = false

    func attach(_ navigationController: UINavigationController) {
        self.navigationController = navigationController
        apply()
    }

    func setPreviewGestureActive(_ isActive: Bool) {
        isPreviewGestureActive = isActive
        apply()
    }

    func setInlinePickerVisible(_ isVisible: Bool) {
        isInlinePickerVisible = isVisible
        apply()
    }

    private func apply() {
        navigationController?.interactivePopGestureRecognizer?.isEnabled = !isPreviewGestureActive
        // iOS 26 also pops on a swipe from anywhere, which fired while browsing the sticker panel.
        // The edge swipe keeps working there, like in Telegram.
        if #available(iOS 26, *) {
            navigationController?.interactiveContentPopGestureRecognizer?.isEnabled = !isPreviewGestureActive && !isInlinePickerVisible
        }
    }
}

// MARK: - Previews

struct RoomScreen_Previews: PreviewProvider, TestablePreview {
    static let viewModels = makeViewModels()
    static let readOnlyViewModels = makeViewModels(canSendMessage: false)
    static let tombstonedViewModels = makeViewModels(hasSuccessor: true)
    static let composerViewModel = ComposerToolbarViewModel.mock()
    
    static var previews: some View {
        ElementNavigationStack {
            RoomScreen.previewRoom(context: viewModels.room.context,
                                   timelineContext: viewModels.timeline.context,
                                   composerToolbar: ComposerToolbar(context: composerViewModel.context))
        }
        .previewDisplayName("Normal")

        ElementNavigationStack {
            RoomScreen.previewRoom(context: readOnlyViewModels.room.context,
                                   timelineContext: readOnlyViewModels.timeline.context,
                                   composerToolbar: ComposerToolbar(context: composerViewModel.context))
        }
        .previewDisplayName("Read-only")
        .snapshotPreferences(expect: readOnlyViewModels.room.context.$viewState.map { !$0.canSendMessage })

        ElementNavigationStack {
            RoomScreen.previewRoom(context: tombstonedViewModels.room.context,
                                   timelineContext: tombstonedViewModels.timeline.context,
                                   composerToolbar: ComposerToolbar(context: composerViewModel.context))
        }
        .previewDisplayName("Tombstoned")
        .snapshotPreferences(expect: tombstonedViewModels.room.context.$viewState.map(\.hasSuccessor))
    }
    
    static func makeViewModels(canSendMessage: Bool = true, hasSuccessor: Bool = false) -> ViewModels {
        let roomProxyMock = JoinedRoomProxyMock(.init(id: "stable_id",
                                                      name: "Preview room",
                                                      hasOngoingCall: true,
                                                      successor: hasSuccessor ? .init(roomId: UUID().uuidString, reason: nil) : nil,
                                                      powerLevelsConfiguration: .init(canUserSendMessage: canSendMessage)))
        let roomViewModel = RoomScreenViewModel.mock(roomProxyMock: roomProxyMock)
        
        let appSettings = AppSettings.volatile()
        let timelineViewModel = TimelineViewModel(roomProxy: roomProxyMock,
                                                  timelineController: TimelineControllerMock(.init()),
                                                  userSession: UserSessionMock(.init()),
                                                  mediaPlayerProvider: MediaPlayerProviderMock(),
                                                  userIndicatorController: UserIndicatorControllerMock(),
                                                  appMediator: AppMediatorMock(.init()),
                                                  appSettings: appSettings,
                                                  analyticsService: AnalyticsServiceMock(.init()),
                                                  emojiProvider: EmojiProvider(appSettings: appSettings),
                                                  linkMetadataProvider: LinkMetadataProvider(),
                                                  timelineControllerFactory: TimelineControllerFactoryMock(.init()))
        
        return .init(room: roomViewModel, timeline: timelineViewModel)
    }
    
    struct ViewModels {
        let room: RoomScreenViewModelProtocol
        let timeline: TimelineViewModelProtocol
    }
}
