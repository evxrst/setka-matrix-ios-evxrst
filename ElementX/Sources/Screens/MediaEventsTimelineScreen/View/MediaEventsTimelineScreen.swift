//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct MediaEventsTimelineScreen: View {
    @Bindable var context: MediaEventsTimelineScreenViewModel.Context
    var embedsInRoomDetails = false
    @State private var sheetHeight = CGFloat.zero
    @State private var datePillTitle: String?
    @State private var datePillVisible = false
    @State private var dateScrubbing = false
    @State private var datePillHideTask: Task<Void, Never>?
    
    var body: some View {
        screenBody
            .environmentObject(context.viewState.activeTimelineContext)
            .environment(\.timelineContext, context.viewState.activeTimelineContext)
            .onChange(of: context.screenMode) { _, _ in
                context.send(viewAction: .changedScreenMode)
            }
            .timelineMediaPreview(viewModel: $context.mediaPreviewViewModel)
            .sheet(item: $context.mediaPreviewSheetViewModel) { sheet in
                if case let .media(media) = sheet.state.currentItem {
                    TimelineMediaPreviewDetailsView(item: media,
                                                    context: sheet.context,
                                                    preferredColorScheme: nil,
                                                    sheetHeight: $sheetHeight)
                        .presentationDetents([.height(sheetHeight)])
                }
            }
    }
    
    @ViewBuilder
    private var screenBody: some View {
        if embedsInRoomDetails {
            VStack(spacing: 0) {
                mediaCountHeader
                mainContent
            }
        } else {
            mainContent
                .navigationBarTitleDisplayMode(.inline)
                .background(.compound.bgCanvasDefault)
                // Doesn't play well with the transformed scrollView
                .toolbarBackground(.visible, for: .navigationBar)
                .toolbar { toolbar }
        }
    }

    /// The scale effects do the following:
    /// * flip the scrollView vertically to keep the items
    /// at the bottom and have pagination working properly
    /// * flip the grid vertically to counteract the scroll view
    /// but also horizontally to preserve the correct item order
    /// * flip the items on both axes have them render correctly
    @ViewBuilder
    private var mainContent: some View {
        if context.viewState.shouldShowEmptyState {
            emptyState
        } else {
            scrollView
                // Remove the glass effect of iOS 26+
                // A flipped table view will always trigger it
                // since the nav bar thinks is always at the bottom.
                .backportScrollEdgeEffectHidden()
        }
    }
    
    @ViewBuilder
    private var scrollView: some View {
        if embedsInRoomDetails {
            newestFirstScroll
        } else {
            ScrollView {
                Group {
                    switch context.viewState.bindings.screenMode {
                    case .media:
                        mediaContent
                    case .files:
                        filesContent
                    }
                    header
                }
            }
            .scaleEffect(.init(width: 1, height: -1))
        }
    }

    private var newestFirstScroll: some View {
        ScrollViewReader { proxy in
            ScrollView {
                Group {
                    switch context.viewState.bindings.screenMode {
                    case .media:
                        newestFirstMediaContent
                    case .files:
                        newestFirstFilesContent
                    }
                    oldestPagination
                }
            }
            .coordinateSpace(name: "setkaMediaDates")
            .onPreferenceChange(SetkaMediaDateOffsetKey.self) { updateDatePill($0) }
            .overlay(alignment: .trailing) { datePill }
            .overlay(alignment: .trailing) { dateScrubStrip(proxy: proxy) }
        }
    }

    private var newestFirstMediaContent: some View {
        let columns = [GridItem(.adaptive(minimum: 80, maximum: 150), spacing: 1)]
        return LazyVGrid(columns: columns, alignment: .center, spacing: 1) {
            ForEach(context.viewState.groups) { group in
                Section {
                    ForEach(group.items) { item in
                        Button {
                            tappedItem(item)
                        } label: {
                            viewForTimelineItem(item)
                        }
                        .accessibleLongPress(named: L10n.actionOpenContextMenu) {
                            context.send(viewAction: .longPressedItem(item: item))
                        }
                    }
                } header: {
                    newestDateHeader(group)
                }
            }
        }
    }

    private var newestFirstFilesContent: some View {
        LazyVStack(alignment: .center, spacing: 16) {
            ForEach(context.viewState.groups) { group in
                Section {
                    ForEach(group.items) { item in
                        VStack(spacing: 20) {
                            Divider()
                                .accessibilityHidden(true)
                            Button {
                                tappedItem(item)
                            } label: {
                                viewForTimelineItem(item)
                            }
                            .accessibilityRepresentation {
                                viewForTimelineItem(item)
                            }
                            .accessibleLongPress(named: L10n.actionOpenContextMenu) {
                                context.send(viewAction: .longPressedItem(item: item))
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .padding(.horizontal, 16)
                    }
                } header: {
                    newestDateHeader(group)
                }
            }
        }
    }

    private func newestDateHeader(_ group: MediaEventsTimelineGroup) -> some View {
        SeparatorMediaEventsTimelineView(group: group)
            .id(group.id)
            .background {
                GeometryReader { geo in
                    Color.clear.preference(key: SetkaMediaDateOffsetKey.self,
                                           value: [SetkaMediaDateOffset(id: group.id,
                                                                        title: group.title,
                                                                        minY: geo.frame(in: .named("setkaMediaDates")).minY)])
                }
            }
    }

    private var oldestPagination: some View {
        LazyVStack(spacing: 0) {
            ProgressView()
                .padding()
                .opacity(context.viewState.isBackPaginating ? 1 : 0)
            Rectangle()
                .frame(height: 1)
                .foregroundStyle(.compound.bgCanvasDefault)
                .onAppear {
                    context.send(viewAction: .oldestItemDidAppear)
                }
                .onDisappear {
                    context.send(viewAction: .oldestItemDidDisappear)
                }
        }
    }
    
    @ViewBuilder
    private var mediaContent: some View {
        let columns = [GridItem(.adaptive(minimum: 80, maximum: 150), spacing: 1)]
        LazyVGrid(columns: columns, alignment: .center, spacing: 1) {
            ForEach(context.viewState.groups) { group in
                Section {
                    ForEach(group.items) { item in
                        Button {
                            tappedItem(item)
                        } label: {
                            viewForTimelineItem(item)
                                .scaleEffect(CGSize(width: -1, height: -1))
                        }
                        .accessibleLongPress(named: L10n.actionOpenContextMenu) {
                            context.send(viewAction: .longPressedItem(item: item))
                        }
                    }
                } footer: {
                    // Use a footer as the header because the scrollView is flipped
                    SeparatorMediaEventsTimelineView(group: group)
                        .scaleEffect(.init(width: -1, height: -1))
                }
            }
        }
        .scaleEffect(.init(width: -1, height: 1))
    }
    
    private var filesContent: some View {
        LazyVStack(alignment: .center, spacing: 16) {
            ForEach(context.viewState.groups) { group in
                Section {
                    ForEach(group.items) { item in
                        VStack(spacing: 20) {
                            Divider()
                                .accessibilityHidden(true)
                            
                            Button {
                                tappedItem(item)
                            } label: {
                                viewForTimelineItem(item)
                                    .scaleEffect(CGSize(width: 1, height: -1))
                            }
                            .accessibilityRepresentation {
                                viewForTimelineItem(item)
                            }
                            .accessibleLongPress(named: L10n.actionOpenContextMenu) {
                                context.send(viewAction: .longPressedItem(item: item))
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .padding(.horizontal, 16)
                    }
                } footer: {
                    // Use a footer as the header because the scrollView is flipped
                    SeparatorMediaEventsTimelineView(group: group)
                        .scaleEffect(.init(width: 1, height: -1))
                }
            }
        }
    }
    
    private var header: some View {
        // Needs to be wrapped in a LazyStack otherwise appearance calls don't trigger
        LazyVStack(spacing: 0) {
            ProgressView()
                .padding()
                .opacity(context.viewState.isBackPaginating ? 1 : 0)
                .scaleEffect(.init(width: 1, height: -1)) // Make sure it spins the right way around 🙃
            
            Rectangle()
                .frame(height: 1)
                .foregroundStyle(.compound.bgCanvasDefault)
                .onAppear {
                    context.send(viewAction: .oldestItemDidAppear)
                }
                .onDisappear {
                    context.send(viewAction: .oldestItemDidDisappear)
                }
        }
    }
    
    @ViewBuilder
    private func viewForTimelineItem(_ item: RoomTimelineItemViewState) -> some View {
        switch item.type {
        case .image(let timelineItem):
            ImageMediaEventsTimelineView(timelineItem: timelineItem)
        case .video(let timelineItem):
            VideoMediaEventsTimelineView(timelineItem: timelineItem)
        case .file(let timelineItem):
            FileMediaEventsTimelineView(timelineItem: timelineItem)
        case .audio(let timelineItem):
            AudioMediaEventsTimelineView(timelineItem: timelineItem)
        case .voice(let timelineItem):
            let defaultPlayerState = AudioPlayerState(id: .timelineItemIdentifier(timelineItem.id), title: L10n.commonVoiceMessage, duration: 0)
            let playerState = context.viewState.activeTimelineContext.viewState.audioPlayerStateProvider?(timelineItem.id) ?? defaultPlayerState
            VoiceMessageMediaEventsTimelineView(timelineItem: timelineItem, playerState: playerState)
        default:
            EmptyView()
        }
    }
    
    private var emptyState: some View {
        FullscreenDialog(topPadding: UIConstants.iconTopPaddingToNavigationBar, background: .gradient) {
            VStack(spacing: 16) {
                switch context.screenMode {
                case .media:
                    emptyMedia
                case .files:
                    emptyFiles
                }
            }
            .padding(16)
        } bottomContent: { EmptyView() }
    }
    
    @ViewBuilder
    private var emptyMedia: some View {
        BigIcon(icon: \.image)
        
        Text(L10n.screenMediaBrowserMediaEmptyStateTitle)
            .foregroundColor(.compound.textPrimary)
            .font(.compound.headingMDBold)
            .multilineTextAlignment(.center)
        
        Text(L10n.screenMediaBrowserMediaEmptyStateSubtitle)
            .foregroundColor(.compound.textSecondary)
            .font(.compound.bodyMD)
            .multilineTextAlignment(.center)
    }
    
    @ViewBuilder
    private var emptyFiles: some View {
        BigIcon(icon: \.document)
        
        Text(L10n.screenMediaBrowserFilesEmptyStateTitle)
            .foregroundColor(.compound.textPrimary)
            .font(.compound.headingMDBold)
            .multilineTextAlignment(.center)
        
        Text(L10n.screenMediaBrowserFilesEmptyStateSubtitle)
            .foregroundColor(.compound.textSecondary)
            .font(.compound.bodyMD)
            .multilineTextAlignment(.center)
    }
    
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            if #available(iOS 26, *) {
                screenModePicker
            } else {
                screenModePicker
                    .frame(idealWidth: .greatestFiniteMagnitude)
            }
        }
        
        if #available(iOS 26, *) {
            ToolbarSpacer()
        } else {
            ToolbarItem(placement: .primaryAction) {
                // Reserve the space trailing space to match the back button.
                CompoundIcon(\.search).hidden()
            }
        }
    }
    
    private var screenModePicker: some View {
        Picker("", selection: $context.screenMode) {
            Text(L10n.screenMediaBrowserListModeMedia)
                .padding()
                .tag(MediaEventsTimelineScreenMode.media)
            Text(L10n.screenMediaBrowserListModeFiles)
                .padding()
                .tag(MediaEventsTimelineScreenMode.files)
        }
        .pickerStyle(.segmented)
    }
    
    func tappedItem(_ item: RoomTimelineItemViewState) {
        context.send(viewAction: .tappedItem(item: item))
    }

    @ViewBuilder
    private var mediaCountHeader: some View {
        if embedsInRoomDetails, context.viewState.bindings.screenMode == .media, !mediaCountText.isEmpty {
            Text(mediaCountText)
                .font(.compound.bodySM)
                .foregroundStyle(.compound.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
                .padding(.bottom, 4)
        }
    }

    private var mediaCountText: String {
        var photos = 0
        var videos = 0
        for group in context.viewState.groups {
            for item in group.items {
                switch item.type {
                case .image:
                    photos += 1
                case .video:
                    videos += 1
                default:
                    break
                }
            }
        }
        var parts: [String] = []
        if photos > 0 {
            parts.append("\(photos) фото")
        }
        if videos > 0 {
            parts.append("\(videos) видео")
        }
        return parts.joined(separator: ", ")
    }

    @ViewBuilder
    private var datePill: some View {
        if datePillVisible, let datePillTitle {
            Text(datePillTitle)
                .font(.compound.bodySMSemibold)
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background { Capsule().fill(Color.black.opacity(0.72)) }
                .padding(.trailing, 28)
                .allowsHitTesting(false)
        }
    }

    private func dateScrubStrip(proxy: ScrollViewProxy) -> some View {
        GeometryReader { geo in
            Color.clear
                .contentShape(Rectangle())
                .highPriorityGesture(dateScrubGesture(height: geo.size.height, proxy: proxy))
        }
        .frame(width: 28)
    }

    private func dateScrubGesture(height: CGFloat, proxy: ScrollViewProxy) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                scrubDate(to: value.location.y, height: height, proxy: proxy)
            }
            .onEnded { _ in
                dateScrubbing = false
                revealDatePill()
            }
    }

    private func scrubDate(to y: CGFloat, height: CGFloat, proxy: ScrollViewProxy) {
        let groups = context.viewState.groups
        guard !groups.isEmpty else { return }
        dateScrubbing = true
        let progress = min(max(y / max(height, 1), 0), 1)
        let index = Int(round(progress * CGFloat(groups.count - 1)))
        let group = groups[min(max(index, 0), groups.count - 1)]
        datePillTitle = group.title
        datePillVisible = true
        datePillHideTask?.cancel()
        proxy.scrollTo(group.id, anchor: .top)
    }

    private func updateDatePill(_ offsets: [SetkaMediaDateOffset]) {
        guard !dateScrubbing, !offsets.isEmpty else { return }
        let sorted = offsets.sorted { $0.minY < $1.minY }
        guard let current = sorted.last(where: { $0.minY <= 28 }) ?? sorted.first else { return }
        // Writing the raw offset back into state retriggers layout on every frame and heats the phone.
        guard datePillTitle != current.title else { return }
        datePillTitle = current.title
        revealDatePill()
    }

    private func revealDatePill() {
        datePillVisible = true
        datePillHideTask?.cancel()
        datePillHideTask = Task {
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled, !dateScrubbing else { return }
            datePillVisible = false
        }
    }
}

private struct SetkaMediaDateOffset: Equatable {
    let id: String
    let title: String
    let minY: CGFloat
}

private struct SetkaMediaDateOffsetKey: PreferenceKey {
    static var defaultValue: [SetkaMediaDateOffset] = []

    static func reduce(value: inout [SetkaMediaDateOffset], nextValue: () -> [SetkaMediaDateOffset]) {
        value.append(contentsOf: nextValue())
    }
}

extension TimelineMediaPreviewViewModel: Identifiable {
    var id: UUID {
        instanceID
    }
}

// MARK: - Previews

struct MediaEventsTimelineScreen_Previews: PreviewProvider, TestablePreview {
    static let mediaViewModel = makeViewModel(screenMode: .media)
    static let filesViewModel = makeViewModel(screenMode: .files)
    static let emptyMediaViewModel = makeViewModel(empty: true, screenMode: .media)
    static let emptyFilesViewModel = makeViewModel(empty: true, screenMode: .files)
    
    static var previews: some View {
        ElementNavigationStack {
            MediaEventsTimelineScreen(context: mediaViewModel.context)
        }
        .previewDisplayName("Media")
        
        ElementNavigationStack {
            MediaEventsTimelineScreen(context: filesViewModel.context)
        }
        .previewDisplayName("Files")
        
        ElementNavigationStack {
            MediaEventsTimelineScreen(context: emptyMediaViewModel.context)
        }
        .previewDisplayName("Empty Media")
        
        ElementNavigationStack {
            MediaEventsTimelineScreen(context: emptyFilesViewModel.context)
        }
        .previewDisplayName("Empty Files")
    }
    
    private static func makeViewModel(empty: Bool = false,
                                      screenMode: MediaEventsTimelineScreenMode) -> MediaEventsTimelineScreenViewModel {
        MediaEventsTimelineScreenViewModel(mediaTimelineViewModel: makeTimelineViewModel(empty: empty),
                                           filesTimelineViewModel: makeTimelineViewModel(empty: empty),
                                           initialScreenMode: screenMode,
                                           mediaProvider: MediaProviderMock(.init()),
                                           userIndicatorController: UserIndicatorControllerMock(),
                                           appMediator: AppMediatorMock())
    }
    
    private static func makeTimelineViewModel(empty: Bool) -> TimelineViewModel {
        let timelineController = if empty {
            TimelineControllerMock.emptyMediaGallery
        } else {
            TimelineControllerMock.mediaGallery
        }
        
        let appSettings = AppSettings.volatile()
        return TimelineViewModel(roomProxy: JoinedRoomProxyMock(.init(name: "Preview room")),
                                 timelineController: timelineController,
                                 userSession: UserSessionMock(.init()),
                                 mediaPlayerProvider: MediaPlayerProviderMock(),
                                 userIndicatorController: UserIndicatorControllerMock(),
                                 appMediator: AppMediatorMock(.init()),
                                 appSettings: appSettings,
                                 analyticsService: AnalyticsServiceMock(.init()),
                                 emojiProvider: EmojiProvider(appSettings: appSettings),
                                 linkMetadataProvider: LinkMetadataProvider(),
                                 timelineControllerFactory: TimelineControllerFactoryMock(.init()))
    }
}
