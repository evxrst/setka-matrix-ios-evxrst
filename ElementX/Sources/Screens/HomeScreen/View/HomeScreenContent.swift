//
// Copyright 2025 Element Creations Ltd.
// Copyright 2024-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Compound
import SentrySwiftUI
import SwiftUI
import SwiftUIIntrospect
import UIKit

enum HomeCompactPlayerChrome: Equatable {
    /// Full player under the search bar (list scrolled near top).
    case header
    case morphingToDock
    /// Collapsed to the toolbar circular button.
    case docked
    /// Expanded popup while the list stays scrolled — opened from the dock button.
    case floating
    case morphingToHeader
}

struct HomeScreenContent: View {
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.compactMediaPlayer) private var compactMediaPlayer
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    
    @ObservedObject var context: HomeScreenViewModel.Context
    @ObservedObject private var setkaAppServices = SetkaAppServices.shared
    @ObservedObject private var foldersStore = SetkaChatFoldersStore.shared
    let scrollViewAdapter: ScrollViewAdapter
    
    @Binding var playerChrome: HomeCompactPlayerChrome
    @Binding var isPlayerExpanded: Bool
    @Binding var storiesExpansion: CGFloat
    @Binding var storiesAreExpanded: Bool
    @Binding var principalDockCompensation: CGFloat
    @Binding var morphProgress: CGFloat
    var toolbarChromeAnimation: Animation = .spring(response: 0.48, dampingFraction: 0.86)
    
    @State private var pinnedFiltersChromeHeight: CGFloat = 0
    @State private var isCompactPlayerVisible = false
    /// Telegram-style horizontal page selection (magnetic snap via TabView).
    @State private var pagedFolderID: UUID?
    @State private var listViewportHeight: CGFloat = 0
    /// Tab bar + home indicator height, used to inset the full-height folder pages on iOS 26.
    @State private var listBottomSafeAreaInset: CGFloat = 0
    @State private var roomSelectionGate = HomeScreenRoomSelectionGate()
    /// A reference box, not `@State`: reassigning the task on every scroll frame invalidated the whole list.
    @State private var visibleRangeDebouncer = HomeScreenVisibleRangeDebouncer()
    
    private let dockScrollThreshold: CGFloat = 72
    private let dockTrailingShift: CGFloat = 22
    private let filterChipAnimation = Animation.spring(response: 0.42, dampingFraction: 0.82)
    
    var body: some View {
        roomList
            .onReceive(compactMediaPlayerVisibilityPublisher) { isVisible in
                isCompactPlayerVisible = isVisible
                if !isVisible {
                    withAnimation(toolbarChromeAnimation) {
                        playerChrome = .header
                        isPlayerExpanded = false
                        morphProgress = 0
                        principalDockCompensation = 0
                    }
                }
            }
            .sentryTrace("\(Self.self)")
            .onDisappear {
                visibleRangeDebouncer.cancel()
            }
            .onAppear {
                pagedFolderID = foldersStore.selectedFolderID
            }
            .onChange(of: foldersStore.selectedFolderID) { _, newValue in
                guard pagedFolderID != newValue else { return }
                withAnimation(filterChipAnimation) {
                    pagedFolderID = newValue
                }
            }
    }
    
    private var roomList: some View {
        Group {
            switch context.viewState.roomListMode {
            case .skeletons:
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(context.viewState.visibleRooms) { room in
                            HomeScreenRoomCell(room: room, isSelected: false, mediaProvider: context.mediaProvider, action: context.send)
                                .redacted(reason: .placeholder)
                                .shimmer()
                        }
                    }
                    .disabled(true)
                    .accessibilityRepresentation {
                        Text(L10n.commonLoading)
                    }
                }
                .scrollDisabled(true)
            case .empty:
                roomsScrollView {
                    scrollableBanners
                    HomeScreenEmptyStateLayout(minHeight: 160) {
                        HomeScreenEmptyStateView(context: context)
                            .layoutPriority(1)
                    }
                }
            case .rooms:
                TabView(selection: pagedFolderIDBinding) {
                    ForEach(orderedFolders) { folder in
                        filterRoomsPage(folder: folder)
                            .tag(Optional(folder.id))
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .homeFilterTabViewScrollEdgeIsolation()
                .homeFolderPagesUnderTabBar()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            GeometryReader { geometry in
                Color.clear
                    .onAppear {
                        listViewportHeight = geometry.size.height
                        listBottomSafeAreaInset = geometry.safeAreaInsets.bottom
                    }
                    .onChange(of: geometry.size.height) { _, height in
                        guard height > 0 else { return }
                        listViewportHeight = height
                    }
                    .onChange(of: geometry.safeAreaInsets.bottom) { _, inset in
                        // The tab bar inset flickers while the list is moving and that shake
                        // shows up as the folders and the chats jumping against each other.
                        guard scrollViewAdapter.isScrolling.value == false else { return }
                        let rounded = inset.rounded()
                        guard abs(listBottomSafeAreaInset - rounded) > 1 else { return }
                        listBottomSafeAreaInset = rounded
                    }
            }
        }
        .overlay(alignment: .top) {
            if context.viewState.roomListMode != .skeletons {
                pinnedHomeChrome
            }
        }
        .onReceive(scrollViewAdapter.didScroll) { _ in
            updateVisibleRange()
            updatePlayerChromeForScroll()
        }
        .onReceive(scrollViewAdapter.isScrolling) { _ in
            updateVisibleRange()
        }
        .onChange(of: context.searchQuery) {
            updateVisibleRange()
        }
        .onChange(of: context.viewState.visibleRooms) {
            updateVisibleRange()
        }
        .scrollDismissesKeyboard(.immediately)
        .animation(.elementDefault, value: context.viewState.roomListMode)
        .animation(.none, value: context.viewState.visibleRooms)
    }

    private var pagedFolderIDBinding: Binding<UUID?> {
        Binding(get: { pagedFolderID ?? foldersStore.selectedFolderID },
                set: { newValue in
                    guard let newValue, pagedFolderID != newValue else { return }
                    pagedFolderID = newValue
                    foldersStore.select(folderID: newValue)
                })
    }

    private var orderedFolders: [SetkaChatFolder] {
        foldersStore.folders
    }

    @ViewBuilder
    private func filterRoomsPage(folder: SetkaChatFolder) -> some View {
        let isActivePage = folder.id == foldersStore.selectedFolderID
        let filteredRooms = foldersStore.rooms(in: folder, from: context.viewState.visibleRooms)
        let emptyMinHeight = max(160, listViewportHeight - homeChromeScrollSpacerHeight)
        ScrollView {
            LazyVStack(spacing: 0) {
                homeChromeScrollSpacer
                scrollableBanners

                if filteredRooms.isEmpty {
                    Text(UntranslatedL10n.tr("Untranslated", "screen_home_folder_empty"))
                        .font(.compound.bodyMD)
                        .foregroundStyle(Color.compound.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: emptyMinHeight)
                } else {
                    roomRows(filteredRooms)
                }
            }
            .environment(\.homeScreenRoomSelectionGate, roomSelectionGate)
        }
        .homeRoomListScrollChrome()
        .homeChromeSafeAreaBar(height: homeChromeScrollSpacerHeight, bottomInset: listBottomSafeAreaInset)
        .introspect(.scrollView, on: .supportedVersions) { scrollView in
            guard isActivePage else { return }
            HomeScrollEdgeCoordinator.shared.attachVerticalScrollView(scrollView, adapter: scrollViewAdapter)
        }
    }

    /// One vertical ScrollView (Contacts/Spaces pattern) so iOS 26 can bind nav fade + tab minimize.
    private func roomsScrollView<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                homeChromeScrollSpacer
                content()
            }
            .environment(\.homeScreenRoomSelectionGate, roomSelectionGate)
        }
        .homeRoomListScrollChrome()
        .introspect(.scrollView, on: .supportedVersions) { scrollView in
            HomeScrollEdgeCoordinator.shared.attachVerticalScrollView(scrollView, adapter: scrollViewAdapter)
        }
    }

    private func roomRows(_ rooms: [HomeScreenRoom]) -> some View {
        ForEach(rooms) { room in
            switch room.type {
            case .placeholder:
                HomeScreenRoomCell(room: room, isSelected: false, mediaProvider: context.mediaProvider, action: context.send)
                    .redacted(reason: .placeholder)
            case .invite:
                HomeScreenInviteCell(room: room, context: context, hideInviteAvatars: context.viewState.hideInviteAvatars)
            case .knock:
                HomeScreenKnockedCell(room: room, context: context)
            case .room:
                let isSelected = context.viewState.selectedRoomID == room.id
                HomeScreenRoomCell(room: room,
                                   setkaMetadata: context.viewState.setkaRoomMetadata[room.id],
                                   typingMembers: context.viewState.typingMembersByRoomID[room.id] ?? [],
                                   knownSetkaEmojisByToken: context.viewState.setkaKnownEmojisByToken,
                                   roomListActivityVisibility: context.viewState.roomListActivityVisibility,
                                   isSelected: isSelected,
                                   mediaProvider: context.mediaProvider,
                                   action: context.send)
                    .simultaneousGesture(TapGesture(count: 2).onEnded {
                        context.send(viewAction: .detachRoom(roomIdentifier: room.id))
                    })
                    .contextMenu {
                        if room.badges.isDotShown {
                            Button {
                                context.send(viewAction: .markRoomAsRead(roomIdentifier: room.id))
                            } label: {
                                Label(L10n.screenRoomlistMarkAsRead, icon: \.markAsRead)
                            }
                        } else {
                            Button {
                                context.send(viewAction: .markRoomAsUnread(roomIdentifier: room.id))
                            } label: {
                                Label(L10n.screenRoomlistMarkAsUnread, icon: \.markAsUnread)
                            }
                        }

                        if supportsMultipleWindows {
                            Button {
                                context.send(viewAction: .detachRoom(roomIdentifier: room.id))
                            } label: {
                                Label("Открыть в новом окне", icon: \.spotlight)
                            }
                        }

                        if room.isPinned {
                            Button {
                                context.send(viewAction: .markRoomAsFavourite(roomIdentifier: room.id, isFavourite: false))
                            } label: {
                                Label(UntranslatedL10n.actionUnpinChat, icon: \.pinSolid)
                            }
                        } else {
                            Button {
                                context.send(viewAction: .markRoomAsFavourite(roomIdentifier: room.id, isFavourite: true))
                            } label: {
                                Label(UntranslatedL10n.actionPinChat, icon: \.pin)
                            }
                        }

                        Button {
                            context.send(viewAction: .showRoomDetails(roomIdentifier: room.id))
                        } label: {
                            Label(L10n.commonSettings, icon: \.settings)
                        }

                        if context.viewState.reportRoomEnabled {
                            Button(role: .destructive) {
                                context.send(viewAction: .reportRoom(roomIdentifier: room.id))
                            } label: {
                                Label(L10n.actionReportRoom, icon: \.chatProblem)
                            }
                        }

                        Button(role: .destructive) {
                            context.send(viewAction: .leaveRoom(roomIdentifier: room.id))
                        } label: {
                            Label(L10n.actionLeaveRoom, icon: \.leave)
                        }
                    }
            }
        }
    }

    /// Reserves space for pinned chrome. Stories height is included so filters never cover the list.
    @ViewBuilder
    private var homeChromeScrollSpacer: some View {
        let height = homeChromeScrollSpacerHeight
        if height > 0 {
            Color.clear
                .frame(height: height)
                .accessibilityHidden(true)
        }
    }

    private let storiesExpandedRowHeight: CGFloat = 96
    private let homeSearchRowHeight: CGFloat = 60

    private var homeSearchReserve: CGFloat {
        context.viewState.isRoomListSearchEnabled ? homeSearchRowHeight : 0
    }

    private var homeChromeScrollSpacerHeight: CGFloat {
        let filtersHeight: CGFloat = {
            if pinnedFiltersChromeHeight > 1 { return pinnedFiltersChromeHeight }
            var estimate: CGFloat = 0
            if context.viewState.shouldShowFilters { estimate += 44 }
            if isCompactPlayerVisible { estimate += 44 }
            return estimate
        }()

        let storiesHeight: CGFloat = {
            // Only the committed open state reserves space. Tracking the rubber-band
            // value here resizes the list on every frame and the chats shake.
            guard context.viewState.shouldShowStoriesStub, storiesAreExpanded, !context.isSearchFieldFocused else { return 0 }
            return storiesExpandedRowHeight + 8
        }()

        return homeSearchReserve + filtersHeight + storiesHeight
    }

    /// Stories sit above search, like Telegram. Folders stay pinned under the search.
    @ViewBuilder
    private var pinnedHomeChrome: some View {
        let showHeaderPlayer = isCompactPlayerVisible
            && (playerChrome == .header || playerChrome == .morphingToHeader || playerChrome == .morphingToDock)
        let showFilters = context.viewState.shouldShowFilters
        let showStories = context.viewState.shouldShowStoriesStub && !context.isSearchFieldFocused
        let showSearch = context.viewState.isRoomListSearchEnabled

        if showStories || showFilters || showHeaderPlayer || showSearch {
            VStack(spacing: 0) {
                if showStories {
                    HomeScreenStoriesExpandedRow(stories: context.viewState.onlineStories,
                                                 ownAvatarURL: context.viewState.userAvatarURL,
                                                 ownDisplayName: context.viewState.userDisplayName,
                                                 ownUserID: context.viewState.userID,
                                                 mediaProvider: context.mediaProvider,
                                                 expansion: storiesExpansion,
                                                 onSelectStory: { story in
                                                     context.send(viewAction: .selectOnlineStory(roomIdentifier: story.roomID))
                                                 },
                                                 onSelectOwnStory: {
                                                     context.send(viewAction: .openOwnStoryStub)
                                                 })
                                                 .animation(.spring(response: 0.55, dampingFraction: 0.92), value: storiesExpansion)
                                                 .padding(.bottom, storiesExpansion > 0.05 ? 8 : 0)
                }
                SetkaHomeCollapsingSearch(scrollEvents: scrollViewAdapter.didScroll,
                                          scrollView: { scrollViewAdapter.scrollView },
                                          searchRowHeight: homeSearchRowHeight,
                                          showsSearch: showSearch,
                                          collapsePaused: context.isSearchFieldFocused,
                                          activePageID: foldersStore.selectedFolderID,
                                          search: {
                                              SetkaHomeSearchField(query: $context.searchQuery,
                                                                   isFocused: $context.isSearchFieldFocused)
                                          },
                                          pinned: {
                                              if showFilters || showHeaderPlayer {
                                                  filtersAndPlayerChrome(showFilters: showFilters, showHeaderPlayer: showHeaderPlayer)
                                                      .onGeometryChange(for: CGFloat.self) { geometry in
                                                          geometry.size.height.rounded()
                                                      } action: { newValue in
                                                          guard abs(newValue - pinnedFiltersChromeHeight) > 1 else { return }
                                                          pinnedFiltersChromeHeight = newValue
                                                      }
                                              }
                                          })
            }
            .background(Color.clear)
            .onChange(of: showFilters || showHeaderPlayer) { _, shown in
                if !shown {
                    pinnedFiltersChromeHeight = 0
                }
            }
        }
    }

    /// Banners scroll away with the room list.
    @ViewBuilder
    private var scrollableBanners: some View {
        let showPlusPaymentBanner = setkaAppServices.plusPaymentCoordinator?.flowState != .idle
        if showPlusPaymentBanner || context.viewState.shouldShowBanner {
            VStack(spacing: 8) {
                if let paymentCoordinator = setkaAppServices.plusPaymentCoordinator,
                   paymentCoordinator.flowState != .idle {
                    SetkaPlusPaymentFlowBanner(coordinator: paymentCoordinator) {
                        paymentCoordinator.dismissResult()
                    }
                }

                if case let .show(state) = context.viewState.securityBannerMode {
                    HomeScreenRecoveryKeyConfirmationBanner(state: state, context: context)
                } else if context.viewState.shouldShowNewSoundBanner {
                    HomeScreenNewSoundBanner { context.send(viewAction: .dismissNewSoundBanner) }
                }
            }
            .padding(.top, 4)
        }
    }

    private func filtersAndPlayerChrome(showFilters: Bool, showHeaderPlayer: Bool) -> some View {
        VStack(spacing: 0) {
            if showFilters {
                RoomListFiltersView(store: foldersStore,
                                    embedded: true,
                                    selectionAnimation: filterChipAnimation)
            }

            if let compactMediaPlayer, showHeaderPlayer {
                if showFilters {
                    Rectangle()
                        .fill(Color.compound.borderInteractivePrimary.opacity(0.45))
                        .frame(height: 1.5)
                        .padding(.horizontal, 10)
                }

                headerCompactPlayer(model: compactMediaPlayer)
            }
        }
        .background { filtersBarBackground }
        .clipShape(RoundedRectangle(cornerRadius: filtersBarCornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: filtersBarCornerRadius, style: .continuous)
                .strokeBorder(Color.compound.borderInteractiveSecondary.opacity(filtersBarBorderOpacity), lineWidth: 1)
        }
        .padding(.horizontal, filtersBarHorizontalInset)
        .padding(.top, 1)
        .padding(.bottom, 3)
    }

    private let filtersBarCornerRadius: CGFloat = 18
    private let filtersBarBorderOpacity: CGFloat = 0.22
    private let filtersBarHorizontalInset: CGFloat = 8

    @ViewBuilder
    private var filtersBarBackground: some View {
        let shape = RoundedRectangle(cornerRadius: filtersBarCornerRadius, style: .continuous)
        if #available(iOS 26, *), !ProcessInfo.isRunningUnitTests {
            shape
                .fill(.clear)
                .glassEffect(.regular, in: shape)
        } else {
            shape.fill(.ultraThinMaterial)
        }
    }

    @ViewBuilder
    private func headerCompactPlayer(model: CompactMediaPlayerModel) -> some View {
        let player = CompactMediaPlayerView(model: model, placement: .homeHeader)
            .onChange(of: model.isExpanded) { _, expanded in
                isPlayerExpanded = expanded
            }

        switch playerChrome {
        case .header:
            player
        case .morphingToHeader, .morphingToDock:
            player
                .opacity(headerPlayerOpacity)
                .scaleEffect(headerPlayerScale, anchor: .top)
                .offset(y: headerPlayerOffsetY)
        case .docked, .floating:
            EmptyView()
        }
    }
    
    private var headerPlayerOpacity: Double {
        switch playerChrome {
        case .header:
            return 1
        case .morphingToHeader:
            return Double(1 - morphProgress)
        case .morphingToDock:
            return max(0, 1 - Double(morphProgress))
        case .docked, .floating:
            return 0
        }
    }
    
    private var headerPlayerScale: CGFloat {
        switch playerChrome {
        case .header:
            return 1
        case .morphingToHeader:
            return 0.92 + CGFloat(1 - morphProgress) * 0.08
        case .morphingToDock:
            return max(0.18, 1 - morphProgress * 0.82)
        case .docked, .floating:
            return 0.18
        }
    }
    
    private var headerPlayerOffsetY: CGFloat {
        switch playerChrome {
        case .morphingToDock:
            return morphProgress * 28
        case .morphingToHeader:
            return morphProgress * 14
        default:
            return 0
        }
    }
    
    private func updatePlayerChromeForScroll() {
        // Keep the compact player in the scrolling list chrome (Telegram home style).
        // Docking into the navigation bar broke title centering and felt like a sticky header control.
        guard isCompactPlayerVisible else { return }
        if playerChrome != .header {
            withAnimation(toolbarChromeAnimation) {
                playerChrome = .header
                morphProgress = 0
                principalDockCompensation = 0
                isPlayerExpanded = false
            }
        }
    }

    private func beginDockMorph() {
        // Intentionally no-op: player no longer docks into the toolbar.
    }

    private func beginUndockMorph() {
        // Intentionally no-op: player no longer docks into the toolbar.
    }
    
    private var compactMediaPlayerVisibilityPublisher: AnyPublisher<Bool, Never> {
        guard let compactMediaPlayer else {
            return Just(false).eraseToAnyPublisher()
        }
        return compactMediaPlayer.$isVisible
            .removeDuplicates()
            .eraseToAnyPublisher()
    }
    
    private func updateVisibleRange() {
        visibleRangeDebouncer.schedule {
            delayedUpdateVisibleRange()
        }
    }

    private func delayedUpdateVisibleRange() {
        guard let scrollView = scrollViewAdapter.scrollView,
              scrollViewAdapter.isScrolling.value == false,
              context.searchQuery.isEmpty,
              !context.viewState.visibleRooms.isEmpty else {
            return
        }

        let roomCount = max(context.viewState.visibleRooms.count, 1)
        let adjustedContentSize = max(scrollView.contentSize.height - scrollView.contentInset.top - scrollView.contentInset.bottom,
                                      scrollView.bounds.height)
        let cellHeight = max(adjustedContentSize / Double(roomCount), 1)

        let firstIndex = Int(max(0.0, scrollView.contentOffset.y + scrollView.contentInset.top) / cellHeight)
        let lastIndex = min(roomCount, Int(max(0.0, scrollView.contentOffset.y + scrollView.bounds.height) / cellHeight) + 1)

        guard lastIndex > firstIndex else {
            context.send(viewAction: .updateVisibleItemRange(0..<min(roomCount, SlidingSyncConstants.maximumVisibleRangeSize)))
            return
        }

        context.send(viewAction: .updateVisibleItemRange(firstIndex..<lastIndex))
    }
}

private extension View {
    /// Each folder page gets its own clear top bar matching the shared pinned chrome, which stays a single
    /// overlay so swiping between folders is untouched. The bottom margin keeps rows clear of the tab bar
    /// now that the pages run underneath it.
    @ViewBuilder
    func homeChromeSafeAreaBar(height _: CGFloat, bottomInset: CGFloat) -> some View {
        // The folder reserve is a row inside the list. A top safe-area bar fought the collapsing
        // search and left the folders covering the first chat.
        if #available(iOS 26, *) {
            contentMargins(.bottom, bottomInset, for: .scrollContent)
                .contentMargins(.bottom, bottomInset, for: .scrollIndicators)
        } else {
            self
        }
    }

    /// Lets the folder pages extend below the floating tab bar so lists fade out under its glass.
    @ViewBuilder
    func homeFolderPagesUnderTabBar() -> some View {
        if #available(iOS 26, *) {
            ignoresSafeArea(.container, edges: .bottom)
        } else {
            self
        }
    }
}

/// Search row that slides up with the list. Folders and the player stay in `pinned` and pin under the title.
private struct SetkaHomeCollapsingSearch<Search: View, Pinned: View>: View {
    let scrollEvents: AnyPublisher<Void, Never>
    let scrollView: () -> UIScrollView?
    let searchRowHeight: CGFloat
    let showsSearch: Bool
    let collapsePaused: Bool
    /// Folder page currently on screen. A freshly swiped page rests at offset 0, which would reopen search and leave a gap under the folders.
    let activePageID: UUID?
    @ViewBuilder var search: () -> Search
    @ViewBuilder var pinned: () -> Pinned
    @State private var collapse: CGFloat = 0
    /// Collapse to keep until the new page has been scrolled up to match it.
    @State private var heldCollapse: CGFloat?

    var body: some View {
        VStack(spacing: 0) {
            if showsSearch {
                search()
                    .frame(height: searchRowHeight)
                    .offset(y: -searchRowHeight * collapse)
                    .frame(height: searchRowHeight * (1 - collapse), alignment: .top)
                    .clipped()
                    .allowsHitTesting(collapse < 0.92)
                    .animation(nil, value: collapse)
            }
            pinned()
        }
        .onReceive(scrollEvents) { _ in
            updateCollapse()
        }
        .onChange(of: collapsePaused) { _, paused in
            if paused {
                heldCollapse = nil
                collapse = 0
                if let scrollView = scrollView() {
                    let top = -scrollView.adjustedContentInset.top
                    scrollView.setContentOffset(CGPoint(x: 0, y: top), animated: false)
                }
            }
            updateCollapse()
        }
        .onChange(of: activePageID) { _, _ in
            heldCollapse = collapse
            DispatchQueue.main.async {
                alignActivePageToCollapse()
                DispatchQueue.main.async {
                    alignActivePageToCollapse()
                }
            }
        }
    }

    /// Puts the newly shown folder list under the already-collapsed search, so the spacer does not appear as a gap.
    private func alignActivePageToCollapse() {
        guard showsSearch, collapse > 0.02, let scrollView = scrollView() else { return }
        let top = -scrollView.adjustedContentInset.top
        let targetY = top + searchRowHeight * collapse
        guard scrollView.contentOffset.y < targetY - 0.5 else { return }
        scrollView.setContentOffset(CGPoint(x: 0, y: targetY), animated: false)
    }

    private func updateCollapse() {
        guard showsSearch else {
            if collapse != 0 { collapse = 0 }
            return
        }
        guard !collapsePaused, let scrollView = scrollView() else { return }
        let offset = scrollView.contentOffset.y + scrollView.adjustedContentInset.top
        let next = min(max(offset / searchRowHeight, 0), 1)
        if let held = heldCollapse {
            if abs(next - held) < 0.08 {
                heldCollapse = nil
            } else if next + 0.05 < held, !scrollView.isDragging, !scrollView.isDecelerating {
                // The new page is still at the top. Don't treat that as "open the search".
                return
            } else {
                heldCollapse = nil
            }
        }
        if abs(next - collapse) > 0.004 {
            collapse = next
        }
    }
}

private struct SetkaHomeSearchField: View {
    @Binding var query: String
    @Binding var isFocused: Bool
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.compound.textSecondary)
                TextField(L10n.actionSearch, text: $query)
                    .textFieldStyle(.plain)
                    .font(.compound.bodyMD)
                    .focused($focused)
                    .id("setka-home-search-field")
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                if focused {
                    Button {
                        query = ""
                        focused = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Color.compound.textSecondary)
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.actionCancel)
                } else if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Color.compound.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .frame(maxWidth: .infinity)
            .background { homeSearchFieldBackground }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .onChange(of: focused) { _, newValue in
            if isFocused != newValue {
                isFocused = newValue
            }
        }
        .onChange(of: isFocused) { _, newValue in
            if focused != newValue {
                focused = newValue
            }
        }
    }

    @ViewBuilder
    private var homeSearchFieldBackground: some View {
        if #available(iOS 26, *), !ProcessInfo.isRunningUnitTests {
            Capsule().fill(.clear).glassEffect(.regular, in: Capsule())
        } else {
            Capsule().fill(Color.compound.bgSubtleSecondary)
        }
    }
}

@MainActor
final class HomeScreenVisibleRangeDebouncer {
    private var task: Task<Void, Never>?
    
    func schedule(_ action: @escaping @MainActor () -> Void) {
        task?.cancel()
        task = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            action()
        }
    }
    
    func cancel() {
        task?.cancel()
        task = nil
    }
}
