//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Compound
import SentrySwiftUI
import SwiftUI
import UIKit

private final class HomeBackgroundSampleClock {
    var last: TimeInterval = 0
}

struct HomeScreen: View {
    @Environment(\.setkaCustomization) private var setkaCustomization
    @Environment(\.compactMediaPlayer) private var compactMediaPlayer
    @ObservedObject var context: HomeScreenViewModel.Context
    @ObservedObject private var foldersStore = SetkaChatFoldersStore.shared
    
    @State private var scrollViewAdapter = ScrollViewAdapter()
    @State private var showSetkaPlusPromo = false
    @State private var showFoldersEditor = false
    @State private var showThreePIDPrompt = false
    @State private var threePIDViewModel: SetkaThreePIDSettingsScreenViewModel?
    @State private var homeBackgroundOffsetY: CGFloat = 0
    /// Not observed: writing the timestamp must not rebuild the list.
    @State private var backgroundSampleClock = HomeBackgroundSampleClock()
    @State private var playerChrome: HomeCompactPlayerChrome = .header
    @State private var isPlayerExpanded = false
    @State private var playerMorphProgress: CGFloat = 0
    /// 0 = collapsed stack in title, 1 = expanded stories row (Telegram-style).
    @State private var storiesExpansion: CGFloat = 0
    /// Committed open/closed — scrolling back to top alone must not reopen stories.
    @State private var storiesAreExpanded = false
    /// Cancels the UIKit nav-bar jump when the dock button is inserted/removed (pre-iOS 26).
    @State private var principalDockCompensation: CGFloat = 0
    
    @Namespace private var navigationTransitionNamespace
    private enum NavigationTransitionSourceID {
        case spaceFilters
    }
    
    /// How far to pull past the top before stories commit open (deliberate pull).
    private let storiesPullToExpandThreshold: CGFloat = 110
    /// How far to scroll the list before expanded stories fully collapse.
    private let storiesCollapseDistance: CGFloat = 72
    
    private var storiesExpandAnimation: Animation {
        .spring(response: 0.78, dampingFraction: 0.88)
    }
    
    private var storiesCollapseAnimation: Animation {
        .spring(response: 0.55, dampingFraction: 0.9)
    }
    
    var body: some View {
        ZStack(alignment: .topLeading) {
            homeFullscreenBackground
            HomeScreenContent(context: context,
                              scrollViewAdapter: scrollViewAdapter,
                              playerChrome: $playerChrome,
                              isPlayerExpanded: $isPlayerExpanded,
                              storiesExpansion: $storiesExpansion,
                              storiesAreExpanded: $storiesAreExpanded,
                              principalDockCompensation: $principalDockCompensation,
                              morphProgress: $playerMorphProgress,
                              toolbarChromeAnimation: toolbarChromeAnimation)
        }
        .alert(item: $context.alertInfo)
        .alert(item: $context.leaveRoomAlertItem,
               actions: leaveRoomAlertActions,
               message: leaveRoomAlertMessage)
        .navigationTitle(selectedSpaceTitle ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if selectedSpaceTitle == nil {
                ToolbarItem(placement: .principal) {
                    homePrincipalTitle
                        // Counteracts the instant UIKit shift when the dock button appears/disappears.
                        .offset(x: principalDockCompensation)
                }
            }
        }
        .toolbar { toolbar }
        .background {
            Color.clear.ignoresSafeArea()
        }
        .track(screen: .Home)
        .homeScreenScrollEdgeChrome()
        .toolbarBloom(hasSearchBar: context.viewState.isRoomListSearchEnabled)
        .onReceive(scrollViewAdapter.didScroll) { _ in
            updateHomeBackgroundOffset()
            updateStoriesExpansionFromScroll()
        }
        .onReceive(scrollViewAdapter.isScrolling) { isScrolling in
            SetkaScrollMotion.setScrolling(isScrolling)
            if !isScrolling {
                snapStoriesExpansion()
            }
        }
        .onChange(of: setkaCustomization.homeBackgroundMotionEnabled) {
            updateHomeBackgroundOffset()
        }
        .onChange(of: isPlayerExpanded) { _, expanded in
            if !expanded {
                compactMediaPlayer?.isExpanded = false
                compactMediaPlayer?.isShowingRoomPlaylist = false
            }
        }
        .onAppear {
            updateHomeBackgroundOffset()
        }
        .sentryTrace("\(Self.self)")
        .sheet(item: $context.spaceFiltersViewModel) { vm in
            ChatsSpaceFiltersScreen(context: vm.context)
                .navigationTransition(.zoom(sourceID: NavigationTransitionSourceID.spaceFilters,
                                            in: navigationTransitionNamespace))
        }
        .overlay {
            statusEmojiPickerOverlay
                // Empty ZStack still fills the screen and steals taps (esp. iOS 26).
                .allowsHitTesting(context.showStatusEmojiPicker)
        }
        .sheet(isPresented: $showSetkaPlusPromo) {
            if let clientProxy = context.viewState.clientProxy {
                SetkaPlusPromoView(clientProxy: clientProxy)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .setkaShowChatFoldersEditor)) { _ in
            showFoldersEditor = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .setkaPromptThreePID)) { note in
            guard let clientProxy = context.viewState.clientProxy else { return }
            let suggested = note.userInfo?["email"] as? String
            threePIDViewModel = SetkaThreePIDSettingsScreenViewModel(setkaAPIService: SetkaAPIService(clientProxy: clientProxy),
                                                                     allowsSkip: true,
                                                                     suggestedEmail: suggested)
            showThreePIDPrompt = true
        }
        .sheet(isPresented: $showThreePIDPrompt) {
            if let threePIDViewModel {
                ElementNavigationStack {
                    SetkaThreePIDSettingsScreenView(context: threePIDViewModel.context)
                }
            }
        }
        .sheet(isPresented: $showFoldersEditor) {
            SetkaChatFoldersEditorView(store: foldersStore,
                                       availableRooms: context.viewState.visibleRooms) { folder in
                foldersStore.select(folderID: folder.id)
            }
        }
    }
    
    // MARK: - Private
    
    private var selectedSpaceTitle: String? {
        context.viewState.selectedSpaceFilter?.room.name
    }
    
    private var statusEmojiPickerSpring: Animation {
        .spring(response: 0.42, dampingFraction: 0.78, blendDuration: 0.1)
    }
    
    private var statusEmojiPickerOverlay: some View {
        ZStack(alignment: .top) {
            if context.showStatusEmojiPicker {
                Color.black.opacity(0.38)
                    .ignoresSafeArea()
                    .onTapGesture {
                        dismissStatusEmojiPicker()
                    }
                    .transition(.opacity)
                
                VStack(spacing: 0) {
                    SetkaBubbleCaret()
                        .fill(Color.compound.bgCanvasDefault)
                        .frame(width: 18, height: 10)
                        .shadow(color: Color.black.opacity(0.12), radius: 2, y: 1)
                    
                    SetkaStatusEmojiBubblePicker(emojiPacks: context.viewState.statusEmojiPacks,
                                                 mediaProvider: context.mediaProvider,
                                                 currentMxc: context.viewState.ownStatusEmojiMxc,
                                                 onSelect: { mxc in
                                                     dismissStatusEmojiPicker {
                                                         context.send(viewAction: .setOwnStatusEmoji(mxc))
                                                     }
                                                 },
                                                 onDismiss: {
                                                     dismissStatusEmojiPicker()
                                                 })
                                                 .frame(maxWidth: 340)
                                                 .padding(.horizontal, 16)
                }
                .padding(.top, 4)
                .transition(.asymmetric(insertion: .opacity
                        .combined(with: .scale(scale: 0.82, anchor: .top))
                        .combined(with: .offset(y: -12)),
                    removal: .opacity
                        .combined(with: .scale(scale: 0.9, anchor: .top))
                        .combined(with: .offset(y: -6))))
            }
        }
        .animation(statusEmojiPickerSpring, value: context.showStatusEmojiPicker)
    }
    
    private func openStatusEmojiPicker() {
        withAnimation(statusEmojiPickerSpring) {
            context.send(viewAction: .openStatusEmojiPicker)
        }
    }
    
    private func dismissStatusEmojiPicker(then action: (() -> Void)? = nil) {
        withAnimation(statusEmojiPickerSpring) {
            context.showStatusEmojiPicker = false
        }
        // Let the close animation start before applying selection side-effects.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            action?()
        }
    }
    
    private var homePrincipalTitle: some View {
        HStack(spacing: 8) {
            if context.viewState.shouldShowStoriesStub, !context.viewState.onlineStories.isEmpty {
                HomeScreenStoriesCollapsedStack(stories: context.viewState.onlineStories,
                                                ownAvatarURL: context.viewState.userAvatarURL,
                                                ownDisplayName: context.viewState.userDisplayName,
                                                ownUserID: context.viewState.userID,
                                                mediaProvider: context.mediaProvider,
                                                expansion: storiesExpansion,
                                                onTap: toggleStoriesFromStack)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.86)),
                                            removal: .opacity))
            }

            HStack(spacing: 6) {
                if context.viewState.showsConnectionActivityIndicator {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.compound.iconSecondary)
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }

                Group {
                    if context.viewState.connectionStatus.usesAnimatedEllipsis {
                        AnimatedEllipsisText(text: context.viewState.connectionStatus.title)
                    } else {
                        Text(context.viewState.connectionStatus.title)
                            .font(.headline)
                            .foregroundStyle(.compound.textPrimary)
                            .lineLimit(1)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                .contentTransition(.interpolate)
                .animation(.easeInOut(duration: 0.28), value: context.viewState.connectionStatus)

                if context.viewState.isPlusActive {
                    Button {
                        openStatusEmojiPicker()
                    } label: {
                        statusEmojiBadge
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Эмодзи-статус")
                    .scaleEffect(context.showStatusEmojiPicker ? 0.88 : 1)
                    .animation(statusEmojiPickerSpring, value: context.showStatusEmojiPicker)
                }
            }
        }
        .animation(.easeInOut(duration: 0.32), value: context.viewState.shouldShowStoriesStub)
        .animation(.easeInOut(duration: 0.28), value: context.viewState.showsConnectionActivityIndicator)
        .id(context.viewState.connectionStatus)
    }
    
    private func toggleStoriesFromStack() {
        if storiesAreExpanded {
            collapseStories()
        } else {
            openStories()
        }
    }
    
    private func openStories() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred(intensity: 0.85)
        withAnimation(storiesExpandAnimation) {
            storiesAreExpanded = true
            storiesExpansion = 1
        }
    }
    
    private func collapseStories() {
        withAnimation(storiesCollapseAnimation) {
            storiesAreExpanded = false
            storiesExpansion = 0
        }
    }
    
    /// Telegram rules:
    /// - Default collapsed (header stack only).
    /// - Scrolling back to top does **not** expand.
    /// - Expand only by a deliberate rubber-band pull past the top.
    /// - While expanded, scrolling the list (swipe up) collapses stories again.
    private func updateStoriesExpansionFromScroll() {
        guard context.viewState.shouldShowStoriesStub,
              let scrollView = scrollViewAdapter.scrollView else { return }
        
        // Ensure scrolling stays enabled (was briefly locked in an earlier iteration).
        if scrollView.isScrollEnabled == false {
            scrollView.isScrollEnabled = true
        }
        
        let offset = scrollView.contentOffset.y + scrollView.adjustedContentInset.top
        
        if storiesAreExpanded {
            if offset <= 0 {
                setStoriesExpansionIfNeeded(1)
            } else {
                // Swipe up / scroll into the list → shrink stories toward the header stack.
                setStoriesExpansionIfNeeded(1 - min(1, offset / storiesCollapseDistance))
            }
            return
        }
        
        if offset < 0 {
            let pull = -offset
            setStoriesExpansionIfNeeded(min(1, pull / storiesPullToExpandThreshold))
        } else {
            setStoriesExpansionIfNeeded(0)
        }
    }
    
    private func snapStoriesExpansion() {
        guard context.viewState.shouldShowStoriesStub,
              let scrollView = scrollViewAdapter.scrollView else { return }
        
        let offset = scrollView.contentOffset.y + scrollView.adjustedContentInset.top
        
        if storiesAreExpanded {
            let shouldCollapse = offset > storiesCollapseDistance * 0.35
            if shouldCollapse {
                collapseStories()
            } else {
                withAnimation(storiesCollapseAnimation) {
                    storiesExpansion = 1
                }
            }
            return
        }
        
        // Require a long pull before committing open.
        let shouldExpand = offset <= -storiesPullToExpandThreshold * 0.95
        if shouldExpand {
            openStories()
        } else {
            withAnimation(storiesCollapseAnimation) {
                storiesExpansion = 0
            }
        }
    }
    
    @ViewBuilder
    private var statusEmojiBadge: some View {
        if let mxc = context.viewState.ownStatusEmojiMxc, let url = URL(string: mxc) {
            LoadableImage(url: url, mediaProvider: context.mediaProvider) {
                statusEmojiPlaceholder
            }
            .frame(width: 22, height: 22)
            .clipShape(Circle())
        } else {
            statusEmojiPlaceholder
        }
    }
    
    private var statusEmojiPlaceholder: some View {
        Image(systemName: "face.smiling")
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(.compound.iconSecondary)
            .frame(width: 22, height: 22)
    }

    @ViewBuilder
    private var homeFullscreenBackground: some View {
        if setkaCustomization.homeBackgroundImageURL != nil || setkaCustomization.homeBackgroundColor != nil {
            GeometryReader { geometry in
                let screenBounds = UIScreen.main.bounds
                let viewportWidth = max(geometry.size.width, screenBounds.width)
                let viewportHeight = max(geometry.size.height, screenBounds.height)
                let motionEnabled = setkaCustomization.homeBackgroundMotionEnabled
                let imageScale: CGFloat = motionEnabled ? 1.08 : 1.0
                
                ZStack {
                    if let color = setkaCustomization.homeBackgroundColor {
                        color
                    }
                    
                    if let url = setkaCustomization.homeBackgroundImageURL {
                        SetkaRenderedBackgroundImage(url: url, mediaProvider: context.mediaProvider)
                            .frame(width: viewportWidth * imageScale, height: viewportHeight * imageScale)
                            .offset(y: motionEnabled ? homeBackgroundOffsetY : 0)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
            }
            .allowsHitTesting(false)
        }
    }
    
    private func updateHomeBackgroundOffset() {
        guard setkaCustomization.homeBackgroundMotionEnabled,
              let scrollView = scrollViewAdapter.scrollView else {
            if homeBackgroundOffsetY != 0 {
                homeBackgroundOffsetY = 0
            }
            return
        }
        
        let now = CACurrentMediaTime()
        guard now - backgroundSampleClock.last >= 1.0 / 20 else { return }
        let rawOffset = scrollView.contentOffset.y + scrollView.adjustedContentInset.top
        let clampedOffset = max(-120, min(120, rawOffset))
        let targetOffset = -clampedOffset * 0.12
        guard abs(targetOffset - homeBackgroundOffsetY) > 1.5 else { return }
        backgroundSampleClock.last = now
        homeBackgroundOffsetY = targetOffset
    }

    private func setStoriesExpansionIfNeeded(_ value: CGFloat) {
        if abs(storiesExpansion - value) > 0.01 {
            storiesExpansion = value
        }
    }
    
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigationBarLeading) {
            settingsButton
        }
        
        // Mini-player stays in the list chrome — do not dock a control into the nav bar.
        
        ToolbarItem(placement: .primaryAction) {
            Menu {
                if let userID = context.viewState.clientProxy?.userID {
                    MatrixUserShareLink(userID: userID) {
                        Label(L10n.actionInvitePeopleToApp(InfoPlistReader.main.bundleDisplayName),
                              systemImage: "person.badge.plus")
                    }
                }

                Button {
                    showSetkaPlusPromo = true
                } label: {
                    Label("Сетка Плюс", systemImage: "star.circle")
                }
                
                if #available(iOS 26, *) {
                    newRoomButton
                } else {
                    Button {
                        context.send(viewAction: .startChat)
                    } label: {
                        Label(L10n.actionStartChat, systemImage: "plus")
                    }
                    .accessibilityIdentifier(A11yIdentifiers.homeScreen.startChat)
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
            }
        }
        
        if context.viewState.shouldShowSpaceFilters {
            if #available(iOS 26, *) {
                ToolbarSpacer(.fixed, placement: .primaryAction)
            }
            
            ToolbarItem(placement: .primaryAction) {
                SpaceFiltersButton(selected: context.viewState.selectedSpaceFilter != nil) {
                    context.send(viewAction: .spaceFilters)
                }
                .matchedTransitionSource(id: NavigationTransitionSourceID.spaceFilters,
                                         in: navigationTransitionNamespace)
            }
        }
    }
    
    private var settingsButton: some View {
        SetkaSettingsAvatarButton(isBadged: context.viewState.requiresExtraAccountSetup) {
            context.send(viewAction: .showSettings)
        } avatar: {
            LoadableAvatarImage(url: context.viewState.userAvatarURL,
                                name: context.viewState.userDisplayName,
                                contentID: context.viewState.userID,
                                avatarSize: .user(on: .chats),
                                mediaProvider: context.mediaProvider)
        }
    }
    
    private var dockedCompactPlayerButton: some View {
        Button {
            revealExpandedHeaderPlayer()
        } label: {
            ZStack {
                Circle()
                    .fill(Color.compound.bgSubtleSecondary)
                
                Image(systemName: dockedPlayerSymbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.compound.iconPrimary)
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(width: 32, height: 32)
            .clipShape(Circle())
            .overlay {
                Circle()
                    .strokeBorder(Color.compound.borderInteractiveSecondary.opacity(0.5), lineWidth: 1)
            }
            .overlay(alignment: .bottomTrailing) {
                if compactMediaPlayer?.isPlaying == true {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 8, height: 8)
                        .overlay(Circle().stroke(Color.compound.bgCanvasDefault, lineWidth: 1.5))
                        .offset(x: 1, y: 1)
                }
            }
        }
        .accessibilityLabel("Сейчас играет")
    }
    
    private var isDockPlayerChromeVisible: Bool {
        // Keep the toolbar slot while morphing / docked so removal can animate (droplet).
        switch playerChrome {
        case .docked, .morphingToDock, .morphingToHeader:
            return compactMediaPlayer?.isVisible == true
        case .header, .floating:
            return false
        }
    }
    
    private var toolbarChromeAnimation: Animation {
        .spring(response: 0.48, dampingFraction: 0.86)
    }
    
    private var dockedPlayerOpacity: Double {
        switch playerChrome {
        case .docked:
            return 1
        case .morphingToDock:
            // Grow from droplet as morphProgress goes 0 → 1.
            return Double(playerMorphProgress)
        case .morphingToHeader:
            // Shrink into droplet as morphProgress goes 1 → 0.
            return Double(playerMorphProgress)
        case .header, .floating:
            return 0
        }
    }
    
    private var dockedPlayerScale: CGFloat {
        switch playerChrome {
        case .docked:
            return 1
        case .morphingToDock:
            return 0.08 + playerMorphProgress * 0.92
        case .morphingToHeader:
            // Droplet retract toward the nav-bar center.
            return 0.08 + playerMorphProgress * 0.92
        case .header, .floating:
            return 0.01
        }
    }
    
    private var dockedPlayerBlur: CGFloat {
        switch playerChrome {
        case .morphingToHeader:
            return (1 - playerMorphProgress) * 3.5
        case .morphingToDock:
            return (1 - playerMorphProgress) * 2.5
        default:
            return 0
        }
    }
    
    private var dockedPlayerSymbol: String {
        switch compactMediaPlayer?.currentItem?.type {
        case .videoNote:
            return "video.fill"
        case .voiceMessage:
            return "waveform"
        default:
            return "music.note"
        }
    }
    
    /// Scrolls to top and expands the header player in place (no floating overlay).
    private func revealExpandedHeaderPlayer() {
        guard let scrollView = scrollViewAdapter.scrollView else {
            withAnimation(toolbarChromeAnimation) {
                playerChrome = .header
                isPlayerExpanded = true
                playerMorphProgress = 0
                principalDockCompensation = 0
            }
            withAnimation(.spring(response: 0.34, dampingFraction: 0.92)) {
                compactMediaPlayer?.isExpanded = true
            }
            return
        }
        
        let topOffset = -scrollView.adjustedContentInset.top
        scrollView.setContentOffset(CGPoint(x: 0, y: topOffset), animated: true)
        
        withAnimation(toolbarChromeAnimation) {
            playerChrome = .header
            isPlayerExpanded = true
            playerMorphProgress = 0
            principalDockCompensation = 0
        }
        withAnimation(.spring(response: 0.34, dampingFraction: 0.92)) {
            compactMediaPlayer?.isExpanded = true
        }
    }
    
    @ViewBuilder
    private var newRoomButton: some View {
        switch context.viewState.roomListMode {
        case .empty, .rooms:
            Button {
                context.send(viewAction: .startChat)
            } label: {
                Label(L10n.actionStartChat, systemImage: "plus")
            }
            .accessibilityIdentifier(A11yIdentifiers.homeScreen.startChat)
        default:
            EmptyView()
        }
    }
    
    @ViewBuilder
    private func leaveRoomAlertActions(_ item: LeaveRoomAlertItem) -> some View {
        Button(item.cancelTitle, role: .cancel) { }
        Button(item.confirmationTitle, role: .destructive) {
            context.send(viewAction: .confirmLeaveRoom(roomIdentifier: item.roomID))
        }
    }
    
    private func leaveRoomAlertMessage(_ item: LeaveRoomAlertItem) -> some View {
        Text(item.subtitle)
    }
    
    private struct SpaceFiltersButton: View {
        @Environment(\.isInSidebar) private var isInSidebar
        
        var selected = false
        var action: () -> Void
        
        /// Design prefers the custom style over the system's styling of a Toggle within a toolbar,
        /// however Glass isn't supported for toolbar buttons in the sidebar on iPadOS 26 (likely due
        /// to glass on glass being discouraged by Apple), so we need to handle our styling accordingly.
        var shouldUseGlassButtonStyle: Bool {
            !isInSidebar
        }
        
        var body: some View {
            if #available(iOS 26, *), shouldUseGlassButtonStyle {
                if selected {
                    content
                        .backportButtonStyleGlassProminent()
                        .tint(.compound.bgActionPrimaryRest)
                } else {
                    content
                }
            } else {
                if selected {
                    content
                        .buttonStyle(.compound(.primary, size: .toolbarIcon))
                } else {
                    content
                        .buttonStyle(.compound(.tertiary, size: .toolbarIcon))
                }
            }
        }
        
        private var content: some View {
            Button {
                action()
            } label: {
                CompoundIcon(\.filter)
            }
            .accessibilityLabel(L10n.screenRoomlistYourSpaces)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier(A11yIdentifiers.homeScreen.spaceFilters)
        }
    }
}

// MARK: - Previews

struct HomeScreen_Previews: PreviewProvider, TestablePreview {
    static let loadingViewModel = viewModel(.skeletons)
    static let emptyViewModel = viewModel(.empty)
    static let loadedViewModel = viewModel(.rooms)
    
    static var previews: some View {
        ElementNavigationStack {
            HomeScreen(context: loadingViewModel.context)
        }
        .snapshotPreferences(expect: loadedViewModel.context.$viewState.map { state in
            state.roomListMode == .skeletons
        })
        .previewDisplayName("Loading")
        
        ElementNavigationStack {
            HomeScreen(context: emptyViewModel.context)
        }
        .snapshotPreferences(expect: emptyViewModel.context.$viewState.map { state in
            state.roomListMode == .empty
        })
        .previewDisplayName("Empty")
        
        ElementNavigationStack {
            HomeScreen(context: loadedViewModel.context)
        }
        .snapshotPreferences(expect: loadedViewModel.context.$viewState.map { state in
            state.roomListMode == .rooms
        })
        .previewDisplayName("Loaded")
    }
    
    static func viewModel(_ mode: HomeScreenRoomListMode) -> HomeScreenViewModel {
        let userID = "@alice:example.com"
        
        let roomSummaryProviderState: RoomSummaryProviderMockConfigurationState = switch mode {
        case .skeletons:
            .loading
        case .empty:
            .loaded([])
        case .rooms:
            .loaded(.mockRooms)
        }
        
        let clientProxy = ClientProxyMock(.init(userID: userID,
                                                roomSummaryProvider: RoomSummaryProviderMock(.init(state: roomSummaryProviderState))))
        
        let userSession = UserSessionMock(.init(clientProxy: clientProxy))
        
        return HomeScreenViewModel(userSession: userSession,
                                   selectedRoomPublisher: CurrentValueSubject<String?, Never>(nil).asCurrentValuePublisher(),
                                   appSettings: .volatile(),
                                   analyticsService: AnalyticsServiceMock(.init()),
                                   notificationManager: NotificationManagerMock(),
                                   userIndicatorController: UserIndicatorControllerMock())
    }
}

// MARK: - Status emoji bubble picker

/// Compact Telegram-style status emoji bubble (no NavigationStack — safe for overlays).
struct SetkaStatusEmojiBubblePicker: View {
    let emojiPacks: [SetkaStickerPack]
    var mediaProvider: MediaProviderProtocol?
    var currentMxc: String?
    let onSelect: (String?) -> Void
    let onDismiss: () -> Void
    
    @State private var selectedPackID: String?
    
    private var selectedPack: SetkaStickerPack? {
        if let selectedPackID {
            return emojiPacks.first { $0.id == selectedPackID }
        }
        return emojiPacks.first
    }
    
    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if emojiPacks.isEmpty {
                ContentUnavailableView("Нет эмодзи",
                                       systemImage: "face.smiling",
                                       description: Text("Добавьте пак эмодзи в настройках"))
                    .frame(maxWidth: .infinity, minHeight: 180)
                    .padding()
            } else {
                packSelector
                Divider()
                stickerGrid
            }
        }
        .background(Color.compound.bgCanvasDefault, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.compound.borderInteractiveSecondary.opacity(0.35), lineWidth: 0.5)
        }
        .shadow(color: Color.black.opacity(0.28), radius: 24, y: 10)
        .onAppear {
            if selectedPackID == nil {
                selectedPackID = emojiPacks.first?.id
            }
        }
    }
    
    private var header: some View {
        HStack {
            Text("Эмодзи-статус")
                .font(.compound.bodyLGSemibold)
                .foregroundStyle(.compound.textPrimary)
            Spacer()
            if currentMxc?.isEmpty == false {
                Button("Убрать") {
                    onSelect(nil)
                }
                .font(.compound.bodyMD)
                .foregroundStyle(.compound.textCriticalPrimary)
            }
            Button {
                onDismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.compound.iconSecondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.actionCancel)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
    
    private var packSelector: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(emojiPacks) { pack in
                    Button {
                        selectedPackID = pack.id
                    } label: {
                        Group {
                            if let preview = pack.stickers.first {
                                stickerThumb(preview, size: 36)
                            } else {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color.compound.bgSubtleSecondary)
                                    .frame(width: 36, height: 36)
                            }
                        }
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(selectedPack?.id == pack.id
                                ? Color.compound.bgSubtlePrimary
                                : Color.clear))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(pack.name)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }
    
    private var stickerGrid: some View {
        ScrollView {
            if let pack = selectedPack, !pack.stickers.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                    ForEach(pack.stickers, id: \.mxcUrl) { sticker in
                        Button {
                            onSelect(sticker.mxcUrl)
                        } label: {
                            stickerThumb(sticker, size: 48)
                                .overlay {
                                    if sticker.mxcUrl == currentMxc {
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .strokeBorder(Color.compound.borderInteractivePrimary, lineWidth: 2)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)
            } else {
                Text("Пак пуст")
                    .font(.compound.bodyMD)
                    .foregroundStyle(.compound.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            }
        }
        .frame(maxHeight: 320)
    }
    
    @ViewBuilder
    private func stickerThumb(_ sticker: SetkaSticker, size: CGFloat) -> some View {
        if let url = URL(string: sticker.mxcUrl) {
            LoadableImage(url: url, mediaProvider: mediaProvider) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.compound.bgSubtleSecondary)
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        } else {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.compound.bgSubtleSecondary)
                .frame(width: size, height: size)
        }
    }
}

/// Small upward-pointing caret for the status bubble.
struct SetkaBubbleCaret: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

// MARK: - Collapsed stories stack (next to «Чаты»)

/// Overlapping avatar stack shown beside the Chats title when stories are collapsed.
struct HomeScreenStoriesCollapsedStack: View {
    let stories: [HomeScreenOnlineStory]
    var ownAvatarURL: URL?
    var ownDisplayName: String?
    var ownUserID: String
    var mediaProvider: MediaProviderProtocol?
    var expansion: CGFloat
    let onTap: () -> Void
    
    private let avatarSize: CGFloat = 26
    private let ringSize: CGFloat = 32
    private let overlap: CGFloat = 18
    
    private var visibleStories: [HomeScreenOnlineStory] {
        // Collapsed stack: only other online users — own story lives in the expanded row.
        Array(stories.prefix(3))
    }
    
    var body: some View {
        Button(action: onTap) {
            ZStack(alignment: .leading) {
                if visibleStories.isEmpty {
                    // Keep a tap target while empty, but don't show the own avatar here.
                    Color.clear
                        .frame(width: ringSize, height: ringSize)
                } else {
                    ForEach(Array(visibleStories.enumerated()), id: \.element.id) { index, story in
                        stackRoomAvatar(story, ring: .online)
                            .offset(x: CGFloat(index) * overlap)
                            .zIndex(Double(visibleStories.count - index))
                    }
                }
            }
            .frame(width: stackWidth, height: ringSize, alignment: .leading)
        }
        .buttonStyle(.plain)
        .opacity(visibleStories.isEmpty ? 0 : pow(max(0, 1 - Double(expansion)), 1.35))
        .scaleEffect(0.88 + 0.12 * (1 - expansion), anchor: .leading)
        .allowsHitTesting(!visibleStories.isEmpty && expansion < 0.45)
        .accessibilityLabel(UntranslatedL10n.screenHomeStoriesA11y)
        .accessibilityHidden(visibleStories.isEmpty)
    }
    
    private var stackWidth: CGFloat {
        Self.layoutWidth(for: stories)
    }

    static func layoutWidth(for stories: [HomeScreenOnlineStory]) -> CGFloat {
        let visible = Array(stories.prefix(3))
        guard !visible.isEmpty else { return 0 }
        let ringSize: CGFloat = 32
        let overlap: CGFloat = 18
        return ringSize + CGFloat(visible.count - 1) * overlap
    }
    
    private func stackRoomAvatar(_ story: HomeScreenOnlineStory, ring: StoryRingStyle) -> some View {
        ZStack {
            StoryRingView(style: ring)
                .frame(width: ringSize, height: ringSize)
            RoomAvatarImage(avatar: story.avatar,
                            avatarSize: .custom(avatarSize),
                            mediaProvider: mediaProvider)
                .clipShape(Circle())
                .overlay {
                    Circle()
                        .strokeBorder(Color.compound.bgCanvasDefault, lineWidth: 1.5)
                }
        }
        .frame(width: ringSize, height: ringSize)
    }
}

// MARK: - Expanded stories row

/// Full stories strip (Telegram expanded state).
struct HomeScreenStoriesExpandedRow: View {
    let stories: [HomeScreenOnlineStory]
    var ownAvatarURL: URL?
    var ownDisplayName: String?
    var ownUserID: String
    var mediaProvider: MediaProviderProtocol?
    var expansion: CGFloat
    let onSelectStory: (HomeScreenOnlineStory) -> Void
    let onSelectOwnStory: () -> Void
    
    private let ringSize: CGFloat = 68
    private let avatarSize: CGFloat = 56
    private let rowHeight: CGFloat = 96
    
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                ownStoryCell
                
                ForEach(stories) { story in
                    Button {
                        onSelectStory(story)
                    } label: {
                        storyCell(story)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 2)
        }
        .frame(height: max(0, rowHeight * expansion), alignment: .top)
        .opacity(Double(max(0, min(1, expansion))))
        .clipped()
        .allowsHitTesting(expansion > 0.55)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(UntranslatedL10n.screenHomeStoriesA11y)
    }
    
    private var ownStoryCell: some View {
        Button(action: onSelectOwnStory) {
            VStack(spacing: 6) {
                ZStack(alignment: .bottomTrailing) {
                    ZStack {
                        StoryRingView(style: .own)
                            .frame(width: ringSize, height: ringSize)
                        LoadableAvatarImage(url: ownAvatarURL,
                                            name: ownDisplayName,
                                            contentID: ownUserID,
                                            avatarSize: .custom(avatarSize),
                                            mediaProvider: mediaProvider)
                            .clipShape(Circle())
                    }
                    .frame(width: ringSize, height: ringSize)
                    
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 20))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Color.white, Color.compound.bgActionPrimaryRest)
                        .background(Circle().fill(Color.compound.bgCanvasDefault).padding(-2))
                        .offset(x: 2, y: 2)
                }
                
                Text(UntranslatedL10n.screenHomeStoriesMyStory)
                    .font(.compound.bodyXS)
                    .foregroundStyle(.compound.textSecondary)
                    .lineLimit(1)
                    .frame(width: ringSize)
            }
        }
        .buttonStyle(.plain)
    }
    
    private func storyCell(_ story: HomeScreenOnlineStory) -> some View {
        VStack(spacing: 6) {
            ZStack {
                StoryRingView(style: .online)
                    .frame(width: ringSize, height: ringSize)
                RoomAvatarImage(avatar: story.avatar,
                                avatarSize: .custom(avatarSize),
                                mediaProvider: mediaProvider)
                    .clipShape(Circle())
            }
            .frame(width: ringSize, height: ringSize)
            
            Text(story.name)
                .font(.compound.bodyXS)
                .foregroundStyle(.compound.textPrimary)
                .lineLimit(1)
                .frame(width: ringSize)
        }
    }
}

// MARK: - Ring

enum StoryRingStyle {
    case own
    case online
}

struct StoryRingView: View {
    let style: StoryRingStyle
    
    var body: some View {
        switch style {
        case .own:
            Circle()
                .strokeBorder(Color.compound.borderInteractiveSecondary, lineWidth: 2)
        case .online:
            Circle()
                .strokeBorder(AngularGradient(colors: [
                    Color(red: 0.15, green: 0.85, blue: 0.45),
                    Color(red: 0.25, green: 0.55, blue: 1.0),
                    Color(red: 1.0, green: 0.55, blue: 0.2),
                    Color(red: 0.15, green: 0.85, blue: 0.45)
                ], center: .center),
                lineWidth: 2.5)
        }
    }
}
