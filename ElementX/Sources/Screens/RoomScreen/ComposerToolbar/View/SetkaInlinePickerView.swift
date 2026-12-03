//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI
import SwiftUIIntrospect
import UIKit

private enum SetkaPickerPage: Int {
    case gif = 0
    case sticker = 1
    case emoji = 2

    var kind: SetkaPackKind? {
        switch self {
        case .gif:
            nil
        case .sticker:
            .sticker
        case .emoji:
            .emoji
        }
    }
}

/// Keyboard-style sticker/emoji panel shown below the room composer (IME replacement).
struct SetkaInlinePickerView: View {
    @ObservedObject var composerService: SetkaComposerService
    let roomID: String
    var mediaProvider: MediaProviderProtocol?
    var setkaRoomUIState: SetkaRoomUIState?
    let onInsertEmoji: (String) -> Void
    let onInsertCustomEmoji: (SetkaSticker) -> Void
    let onSendSticker: (SetkaSticker) -> Void
    let onOpenPlus: () -> Void
    var isExpanded = false
    var onToggleExpanded: (() -> Void)?
    var onOpenPackEditor: (() -> Void)?
    /// When set, the search field lives above the keyboard and this panel only filters.
    var externalSearch: SetkaComposerInputHost?

    @State private var hostedExpanded = false
    @State private var selectedKind: SetkaPackKind = .sticker
    /// Telegram order: GIF, stickers, emoji. The pages slide horizontally.
    @State private var page: SetkaPickerPage = .sticker
    @State private var selectedPackID: String?
    @State private var searchQuery = ""
    @State private var previewStickerID: String?
    @State private var lastPreviewStickerID: String?
    @State private var stickerFrames: [String: CGRect] = [:]
    @State private var packScrollTask: Task<Void, Never>?
    @State private var pendingPackScrollID: String?
    @State private var isScrubbingStickers = false
    @State private var scrubRecognizer = SetkaStickerScrubRecognizer()
    @FocusState private var searchFocused: Bool

    private let previewFeedback = UIImpactFeedbackGenerator(style: .light)

    private var visiblePacks: [SetkaStickerPack] {
        selectedKind == .sticker ? composerService.stickerPacks : composerService.emojiPacks
    }

    private var recentStickers: [SetkaSticker] {
        composerService.recentStickers().filter { sticker in
            visiblePacks.contains { pack in pack.stickers.contains(where: { $0.id == sticker.id }) }
        }
    }

    private var activeSearchQuery: String {
        externalSearch?.searchQuery ?? searchQuery
    }

    private func clearActiveSearchQuery() {
        searchQuery = ""
        externalSearch?.searchQuery = ""
    }

    private var isSearching: Bool {
        !activeSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var showsExpanded: Bool {
        externalSearch == nil ? isExpanded : hostedExpanded
    }

    private var isStickerPreviewActive: Bool {
        previewStickerID != nil || isScrubbingStickers
    }

    var body: some View {
        VStack(spacing: 0) {
            if externalSearch == nil {
                searchField
            }
            if composerService.isLoading {
                SetkaLoadingView(message: UntranslatedL10n.screenRoomComposerStickersLoading, style: .compact)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                pageStrip
            }

            if let error = composerService.errorMessage {
                Text(error)
                    .font(.compound.bodySM)
                    .foregroundColor(.compound.textCriticalPrimary)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 4)
            }

            tabBar
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.compound.bgCanvasDefault)
        .onReceive(externalSearch?.$searchQuery.eraseToAnyPublisher() ?? Empty<String, Never>().eraseToAnyPublisher()) { _ in }
        .task { await composerService.refresh() }
        .onChange(of: selectedKind) { _, _ in
            selectedPackID = initialPackID
            pendingPackScrollID = initialPackID
            clearActiveSearchQuery()
            searchFocused = false
            clearStickerPreview()
        }
        .onChange(of: page) { _, newPage in
            switch newPage {
            case .sticker:
                selectedKind = .sticker
            case .emoji:
                selectedKind = .emoji
            case .gif:
                clearActiveSearchQuery()
                clearStickerPreview()
            }
        }
        .onAppear {
            selectedPackID = initialPackID
            hostedExpanded = externalSearch?.panelExpanded ?? isExpanded
            previewFeedback.prepare()
        }
        .onReceive(externalSearch?.$panelExpanded.eraseToAnyPublisher() ?? Empty<Bool, Never>().eraseToAnyPublisher()) { expanded in
            withAnimation(.spring(duration: 0.28, bounce: 0.2)) {
                hostedExpanded = expanded
            }
        }
        .onDisappear {
            packScrollTask?.cancel()
            clearStickerPreview()
        }
        .onChange(of: isScrubbingStickers) { _, isScrubbing in
            if !isScrubbing {
                clearStickerPreview()
            }
        }
    }

    private var initialPackID: String? {
        if selectedKind == .emoji {
            return stockEmojiPackID
        }
        if !recentStickers.isEmpty {
            return recentPackID
        }
        return visiblePacks.first?.id
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.compound.iconSecondary)
            TextField(UntranslatedL10n.screenRoomComposerStickersSearch, text: $searchQuery)
                .textFieldStyle(.plain)
                .font(.compound.bodyMD)
                .focused($searchFocused)
                .submitLabel(.search)
            if isSearching {
                Button {
                    clearActiveSearchQuery()
                    searchFocused = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.compound.iconSecondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.compound.bgSubtleSecondary, in: Capsule())
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private var pageStrip: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                gifPage
                    .frame(width: proxy.size.width, height: proxy.size.height)
                kindPage(.sticker)
                    .frame(width: proxy.size.width, height: proxy.size.height)
                kindPage(.emoji)
                    .frame(width: proxy.size.width, height: proxy.size.height)
            }
            .offset(x: -CGFloat(page.rawValue) * proxy.size.width)
            .animation(.spring(duration: 0.35, bounce: 0.05), value: page)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .contentShape(Rectangle())
        .simultaneousGesture(pageDrag)
    }

    private var pageDrag: some Gesture {
        DragGesture(minimumDistance: 18)
            .onEnded { value in
                let horizontal = value.translation.width
                let vertical = value.translation.height
                guard abs(horizontal) > abs(vertical), abs(horizontal) > 48 else { return }
                let next = page.rawValue + (horizontal < 0 ? 1 : -1)
                guard let target = SetkaPickerPage(rawValue: next) else { return }
                page = target
            }
    }

    private var gifPage: some View {
        VStack(spacing: 8) {
            Text("GIF")
                .font(.compound.headingSM)
                .foregroundStyle(Color.compound.textPrimary)
            Text(UntranslatedL10n.screenRoomComposerStickersGifEmpty)
                .font(.compound.bodyMD)
                .foregroundStyle(Color.compound.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func kindPage(_ kind: SetkaPackKind) -> some View {
        VStack(spacing: 0) {
            packRail(for: kind)
            Divider()
            content(for: kind)
        }
    }

    private func packs(for kind: SetkaPackKind) -> [SetkaStickerPack] {
        kind == .sticker ? composerService.stickerPacks : composerService.emojiPacks
    }

    private func recentStickers(for kind: SetkaPackKind) -> [SetkaSticker] {
        let packs = packs(for: kind)
        return composerService.recentStickers().filter { sticker in
            packs.contains { pack in pack.stickers.contains { $0.id == sticker.id } }
        }
    }

    private func packRail(for kind: SetkaPackKind) -> some View {
        let packs = packs(for: kind)
        let recent = recentStickers(for: kind)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if kind == .sticker, !recent.isEmpty {
                    railIcon(packID: recentPackID, isSelected: selectedPackID == recentPackID) {
                        Image(systemName: "clock")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color.compound.iconSecondary)
                    }
                }
                if kind == .emoji {
                    railIcon(packID: stockEmojiPackID, isSelected: selectedPackID == stockEmojiPackID) {
                        Text("😊")
                            .font(.system(size: 22))
                    }
                }
                ForEach(packs) { pack in
                    railIcon(packID: pack.id, isSelected: selectedPackID == pack.id) {
                        if let preview = pack.stickers.first {
                            stickerImage(preview, size: 28)
                        } else {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color.compound.bgSubtleSecondary)
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
    }

    private func railIcon<Content: View>(packID: String, isSelected: Bool, @ViewBuilder content: () -> Content) -> some View {
        Button {
            guard selectedPackID != packID else { return }
            selectedPackID = packID
            pendingPackScrollID = packID
            clearActiveSearchQuery()
            searchFocused = false
        } label: {
            content()
                .frame(width: 36, height: 36)
                .background(isSelected ? Color.compound.bgSubtleSecondary : Color.clear, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func content(for kind: SetkaPackKind) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if isSearching, page.kind == kind {
                        searchResults
                    } else if kind == .emoji {
                        emojiSections
                    } else {
                        stickerSections
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 8)
                .padding(.bottom, 12)
                .coordinateSpace(name: SetkaStickerScrubSpace.name)
                .onPreferenceChange(SetkaStickerFramePreferenceKey.self) { frames in
                    guard kind == .sticker, frames != stickerFrames else { return }
                    stickerFrames = frames
                }
            }
            .scrollDismissesKeyboard(.never)
            // A UIKit recogniser, not SwiftUI gestures: those claimed touches on stickers, so the panel only
            // scrolled from empty space. UIKit lets a quick drag scroll and a held finger browse previews.
            .introspect(.scrollView, on: .supportedVersions) { scrollView in
                guard kind == .sticker else { return }
                scrubRecognizer.attach(to: scrollView)
                scrubRecognizer.isEnabled = page == .sticker
                scrubRecognizer.onChange = { phase, location in
                    handleScrub(phase, at: location)
                }
            }
            .onChange(of: pendingPackScrollID) { _, packID in
                guard page.kind == kind, let packID, !isSearching else { return }
                packScrollTask?.cancel()
                packScrollTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(10))
                    guard !Task.isCancelled else { return }
                    let animation: Animation = kind == .emoji ? .easeOut(duration: 0.14) : .easeOut(duration: 0.2)
                    withAnimation(animation) {
                        proxy.scrollTo(packID, anchor: .top)
                    }
                    pendingPackScrollID = nil
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var stickerSections: some View {
        let recent = recentStickers(for: .sticker)
        if !recent.isEmpty {
            packSection(id: recentPackID, title: UntranslatedL10n.screenRoomComposerStickersRecent, stickers: recent, kind: .sticker)
        }
        ForEach(packs(for: .sticker)) { pack in
            packSection(id: pack.id, title: pack.name, stickers: pack.stickers, kind: pack.kind)
        }
    }

    @ViewBuilder
    private var emojiSections: some View {
        stockEmojiSection
        ForEach(packs(for: .emoji)) { pack in
            packSection(id: pack.id, title: pack.name, stickers: pack.stickers, kind: .emoji)
        }
    }

    @ViewBuilder
    private var searchResults: some View {
        let query = activeSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if selectedKind == .emoji {
            let matchingEmoji = SetkaStockEmojiLibrary.all.filter { $0.localizedStandardContains(query) }
            if !matchingEmoji.isEmpty {
                sectionHeader(UntranslatedL10n.screenRoomComposerStickersStockEmoji)
                stockEmojiGrid(matchingEmoji)
            }
        }
        ForEach(matchingPacks(query: query)) { pack in
            let stickers = pack.stickers.filter { $0.name.localizedStandardContains(query) || pack.name.localizedStandardContains(query) }
            packSection(id: pack.id, title: pack.name, stickers: stickers, kind: pack.kind)
        }
    }

    private func matchingPacks(query: String) -> [SetkaStickerPack] {
        visiblePacks.filter { pack in
            pack.name.localizedStandardContains(query) || pack.stickers.contains { $0.name.localizedStandardContains(query) }
        }
    }

    private func packSection(id: String, title: String, stickers: [SetkaSticker], kind: SetkaPackKind) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(title)
            if kind == .emoji {
                customEmojiGrid(stickers)
            } else {
                stickerGrid(stickers)
            }
        }
        .id(id)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.compound.bodyXS)
            .foregroundColor(.compound.textSecondary)
            .tracking(0.4)
            .padding(.horizontal, 4)
    }

    private func stickerGrid(_ stickers: [SetkaSticker]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
            ForEach(stickers) { sticker in
                Button {
                    sendSticker(sticker)
                } label: {
                    stickerImage(sticker, size: 56)
                        .frame(maxWidth: .infinity)
                        .aspectRatio(1, contentMode: .fit)
                        .contentShape(Rectangle())
                        .background {
                            // Frames are in content coordinates, so they only change on layout, not while scrolling.
                            GeometryReader { geometry in
                                Color.clear.preference(key: SetkaStickerFramePreferenceKey.self,
                                                       value: [sticker.id: geometry.frame(in: .named(SetkaStickerScrubSpace.name))])
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(sticker.name)
            }
        }
    }

    private func customEmojiGrid(_ stickers: [SetkaSticker]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 8), spacing: 6) {
            ForEach(stickers) { sticker in
                Button {
                    insertCustomEmoji(sticker)
                } label: {
                    stickerImage(sticker, size: 32)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private var stockEmojiSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(UntranslatedL10n.screenRoomComposerStickersStockEmoji)
            stockEmojiGrid(SetkaStockEmojiLibrary.all)
        }
        .id(stockEmojiPackID)
    }

    private func stockEmojiGrid(_ emojis: [String]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 8), spacing: 4) {
            ForEach(emojis, id: \.self) { emoji in
                Button {
                    onInsertEmoji(emoji)
                } label: {
                    Text(emoji)
                        .font(.system(size: 28))
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            Button {
                onToggleExpanded?()
            } label: {
                Image(systemName: showsExpanded ? "chevron.down" : "chevron.up")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.compound.iconSecondary)
                    .frame(width: 36, height: 36)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(showsExpanded ? UntranslatedL10n.a11yRoomComposerCollapsePicker : UntranslatedL10n.a11yRoomComposerExpandPicker)
            Spacer(minLength: 0)
            tabButton(title: "GIF", page: .gif)
            tabButton(title: UntranslatedL10n.screenRoomComposerStickers, page: .sticker)
            tabButton(title: UntranslatedL10n.screenRoomComposerEmoji, page: .emoji)
            Spacer(minLength: 0)
            Button {
                onOpenPackEditor?()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Color.compound.iconSecondary)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(UntranslatedL10n.screenRoomComposerStickersEditPacks)
        }
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .background(Color.compound.bgCanvasDefault)
    }

    private func tabButton(title: String, page: SetkaPickerPage) -> some View {
        Button {
            self.page = page
        } label: {
            Text(title)
                .font(.compound.bodyMDSemibold)
                .foregroundStyle(self.page == page ? Color.compound.textPrimary : Color.compound.textSecondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(self.page == page ? .isSelected : [])
    }

    private func sendSticker(_ sticker: SetkaSticker) {
        guard !isStickerPreviewActive else { return }
        previewFeedback.impactOccurred(intensity: 0.72)
        composerService.recordRecentSticker(sticker)
        onSendSticker(sticker)
    }

    private func insertCustomEmoji(_ sticker: SetkaSticker) {
        guard composerService.isPlusActive else {
            onOpenPlus()
            return
        }
        composerService.recordRecentSticker(sticker)
        onInsertCustomEmoji(sticker)
    }

    private func beginStickerPreviewGesture() {
        setkaRoomUIState?.setStickerPreviewGestureActive(true)
    }

    private func handleScrub(_ phase: SetkaStickerScrubRecognizer.Phase, at location: CGPoint) {
        switch phase {
        case .began, .changed:
            if phase == .began {
                isScrubbingStickers = true
                beginStickerPreviewGesture()
            }
            if let sticker = sticker(at: location) {
                updateStickerPreview(sticker)
            }
        case .ended:
            isScrubbingStickers = false
            clearStickerPreview()
        }
    }

    private func sticker(at location: CGPoint) -> SetkaSticker? {
        guard let stickerID = stickerFrames.first(where: { $0.value.contains(location) })?.key else {
            return nil
        }
        return previewableStickers.first { $0.id == stickerID }
    }

    private var previewableStickers: [SetkaSticker] {
        if isSearching {
            let query = activeSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            return matchingPacks(query: query).flatMap { pack in
                pack.stickers.filter { $0.name.localizedStandardContains(query) || pack.name.localizedStandardContains(query) }
            }
        }
        return recentStickers + visiblePacks.flatMap(\.stickers)
    }

    private func updateStickerPreview(_ sticker: SetkaSticker) {
        guard previewStickerID != sticker.id else { return }
        previewStickerID = sticker.id
        setkaRoomUIState?.updateStickerPreview(sticker)
        if lastPreviewStickerID != sticker.id {
            previewFeedback.impactOccurred(intensity: 0.6)
            lastPreviewStickerID = sticker.id
        }
    }

    private func clearStickerPreview() {
        previewStickerID = nil
        lastPreviewStickerID = nil
        setkaRoomUIState?.setStickerPreviewGestureActive(false)
    }

    @ViewBuilder
    private func stickerImage(_ sticker: SetkaSticker, size: CGFloat) -> some View {
        if let url = URL(string: sticker.mxcUrl) {
            LoadableImage(url: url, mediaProvider: mediaProvider) {
                Rectangle().fill(Color.compound.bgSubtleSecondary)
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
            Rectangle()
                .fill(Color.compound.bgSubtleSecondary)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    private var stockEmojiPackID: String {
        "__setka_stock_emoji__"
    }

    private var recentPackID: String {
        "__setka_recent_stickers__"
    }
}

private enum SetkaStockEmojiLibrary {
    static let all: [String] = {
        let ranges: [ClosedRange<Int>] = [
            0x1F300...0x1FAFF,
            0x1F1E6...0x1F1FF,
            0x2600...0x26FF,
            0x2700...0x27BF
        ]

        var seen = Set<String>()
        var result: [String] = []

        for range in ranges {
            for codePoint in range {
                guard let scalar = Unicode.Scalar(codePoint),
                      scalar.properties.isEmoji,
                      scalar.properties.isEmojiPresentation else {
                    continue
                }

                let emoji = String(scalar)
                if seen.insert(emoji).inserted {
                    result.append(emoji)
                }
            }
        }

        return result.isEmpty ? ["😀", "😂", "😍", "👍", "🔥"] : result
    }()
}

private enum SetkaStickerScrubSpace {
    static let name = "setkaStickerScrub"
}

private struct SetkaStickerFramePreferenceKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

/// Long press on the sticker panel's scroll view. While it is active the panel's pan is switched off
/// so the finger browses previews; a quick drag never reaches the press duration and scrolls normally.
@MainActor
private final class SetkaStickerScrubRecognizer: NSObject {
    enum Phase {
        case began
        case changed
        case ended
    }

    var onChange: ((Phase, CGPoint) -> Void)?
    var isEnabled = true {
        didSet { recognizer.isEnabled = isEnabled }
    }

    private weak var scrollView: UIScrollView?
    private lazy var recognizer: UILongPressGestureRecognizer = {
        let recognizer = UILongPressGestureRecognizer(target: self, action: #selector(handle(_:)))
        recognizer.minimumPressDuration = 0.25
        recognizer.allowableMovement = 10
        return recognizer
    }()

    func attach(to scrollView: UIScrollView) {
        guard self.scrollView !== scrollView else { return }
        self.scrollView?.removeGestureRecognizer(recognizer)
        self.scrollView = scrollView
        scrollView.addGestureRecognizer(recognizer)
    }

    @objc private func handle(_ recognizer: UILongPressGestureRecognizer) {
        guard let scrollView else { return }
        // Scroll view bounds are in content coordinates, matching the frames reported by the grid.
        let location = recognizer.location(in: scrollView)
        switch recognizer.state {
        case .began:
            scrollView.panGestureRecognizer.isEnabled = false
            onChange?(.began, location)
        case .changed:
            onChange?(.changed, location)
        case .ended, .cancelled, .failed:
            scrollView.panGestureRecognizer.isEnabled = true
            onChange?(.ended, location)
        default:
            break
        }
    }
}
