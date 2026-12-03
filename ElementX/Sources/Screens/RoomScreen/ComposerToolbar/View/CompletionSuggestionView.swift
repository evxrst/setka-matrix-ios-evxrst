//
// Copyright 2025 Element Creations Ltd.
// Copyright 2021-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct CompletionSuggestionView: View {
    let mediaProvider: MediaProviderProtocol?
    let items: [SuggestionItem]
    var showBackgroundShadow = true
    let onTap: (SuggestionItem) -> Void
    
    private enum Constants {
        static let topPadding: CGFloat = 8.0
        static let listItemPadding: CGFloat = 6.0
        static let commandRowPadding: CGFloat = 4.0
        // added by the list itself when presenting the divider
        static let listItemSpacing: CGFloat = 4.0
        static let leadingPadding: CGFloat = 16.0
        static let commandLeadingPadding: CGFloat = 12.0
        /// To make the scrolling more apparent we show a factional amount
        static let maxVisibleRows: CGFloat = 4.5
        static let maxVisibleCommandRows: CGFloat = 4.5
        static let commandRowHeight: CGFloat = 48
        /// Separators start under the text, past the bot avatar.
        static let commandSeparatorInset: CGFloat = 58
    }
    
    private var isCommandList: Bool {
        items.contains {
            if case .command = $0.suggestionType { return true }
            return false
        }
    }
    
    // MARK: Public
    
    @State private var prototypeListItemFrame: CGRect = .zero
    
    var body: some View {
        if items.isEmpty {
            EmptyView()
        } else if isCommandList {
            commandList()
        } else {
            ZStack {
                MentionSuggestionItemView(mediaProvider: nil, item: prototypeItem)
                    .readFrame($prototypeListItemFrame)
                    .hidden()
                if showBackgroundShadow {
                    BackgroundView {
                        list()
                    }
                } else {
                    list()
                }
            }
            .padding(.bottom, Constants.listItemPadding)
        }
    }
    
    private func list() -> some View {
        Group {
            if isCommandList {
                commandList()
            } else {
                mentionList()
            }
        }
    }

    private func mentionList() -> some View {
        List(items) { item in
            Button {
                onTap(item)
            } label: {
                MentionSuggestionItemView(mediaProvider: mediaProvider, item: item)
            }
            .modifier(ListItemPaddingModifier(isFirst: items.first?.id == item.id, compact: false))
            .listRowInsets(.init(top: 0,
                                 leading: Constants.leadingPadding,
                                 bottom: 0,
                                 trailing: 8))
        }
        .listStyle(PlainListStyle())
        .frame(height: contentHeightForRowCount(min(CGFloat(items.count), Constants.maxVisibleRows)))
        .background(Color.compound.bgCanvasDefault)
    }

    /// One solid sheet attached to the composer's top edge, like Telegram's bot command list.
    private func commandList() -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(items) { item in
                    Button {
                        onTap(item)
                    } label: {
                        MentionSuggestionItemView(mediaProvider: mediaProvider, item: item)
                            .padding(.horizontal, Constants.leadingPadding)
                            .frame(height: Constants.commandRowHeight)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(CommandRowButtonStyle())
                    .overlay(alignment: .bottom) {
                        if item.id != items.last?.id {
                            Rectangle()
                                .fill(Color.compound.separatorPrimary)
                                .frame(height: 1 / UIScreen.main.scale)
                                .padding(.leading, Constants.commandSeparatorInset)
                        }
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: commandListHeight)
        .background(Color.compound.bgCanvasDefault)
        .clipShape(RoundedCornerShape(radius: 14, corners: [.topLeft, .topRight]))
        .shadow(color: .black.opacity(0.12), radius: 10, x: 0, y: -2)
    }

    private var commandListHeight: CGFloat {
        min(CGFloat(items.count), Constants.maxVisibleCommandRows) * Constants.commandRowHeight
    }

    private struct CommandRowButtonStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .background(configuration.isPressed ? Color.compound.bgSubtleSecondary : Color.clear)
        }
    }
    
    private var prototypeItem: SuggestionItem {
        if isCommandList {
            return .init(suggestionType: .command(.init(botUserID: "@bot:server",
                                                        botDisplayName: "Bot",
                                                        command: "help",
                                                        description: "Справка")),
                         range: .init(),
                         rawSuggestionText: "")
        }
        return .init(suggestionType: .user(.init(id: "", displayName: nil, avatarURL: nil)), range: .init(), rawSuggestionText: "")
    }
    
    private func contentHeightForRowCount(_ count: CGFloat) -> CGFloat {
        (prototypeListItemFrame.height + Constants.listItemPadding * 2 + Constants.listItemSpacing) * count - Constants.listItemSpacing / 2 + Constants.topPadding - Constants.listItemPadding
    }
    
    private struct ListItemPaddingModifier: ViewModifier {
        private let isFirst: Bool
        private let compact: Bool
        
        init(isFirst: Bool, compact: Bool = false) {
            self.isFirst = isFirst
            self.compact = compact
        }
        
        func body(content: Content) -> some View {
            let itemPadding = compact ? Constants.commandRowPadding : Constants.listItemPadding
            let topPadding: CGFloat = isFirst ? Constants.topPadding : itemPadding
            let bottomPadding: CGFloat = itemPadding
            
            return content
                .padding(.top, topPadding)
                .padding(.bottom, bottomPadding)
        }
    }
}

private struct BackgroundView<Content: View>: View {
    @ViewBuilder var content: () -> Content
    
    private let shadowRadius: CGFloat = 20.0
    
    var body: some View {
        content()
            .background(Color.compound.bgSubtlePrimary)
            .clipShape(RoundedCornerShape(radius: shadowRadius, corners: [.topLeft, .topRight]))
            .shadow(color: .black.opacity(0.20), radius: 20.0, x: 0.0, y: 3.0)
            .mask(Rectangle().padding(.init(top: -(shadowRadius * 2), leading: 0.0, bottom: 0.0, trailing: 0.0)))
    }
}

// MARK: - Previews

struct CompletionSuggestion_Previews: PreviewProvider, TestablePreview {
    static let multipleItems: [SuggestionItem] = (0...10).map { index in
        .init(suggestionType: .user(.init(id: "\(index)", displayName: "\(index)", avatarURL: nil)), range: .init(), rawSuggestionText: "")
    }
    
    static var previews: some View {
        // Putting them is VStack allows the preview to work properly in tests
        VStack(spacing: 8) {
            CompletionSuggestionView(mediaProvider: MediaProviderMock(.init()),
                                     items: [.init(suggestionType: .user(.init(id: "@user_mention_1:matrix.org", displayName: "User 1", avatarURL: nil)), range: .init(), rawSuggestionText: ""),
                                             .init(suggestionType: .user(.init(id: "@user_mention_2:matrix.org", displayName: "User 2", avatarURL: .mockMXCUserAvatar)), range: .init(), rawSuggestionText: "")]) { _ in }
        }
        
        VStack(spacing: 8) {
            CompletionSuggestionView(mediaProvider: MediaProviderMock(.init()),
                                     items: [
                                        .init(suggestionType: .command(.init(botUserID: "@fenik_bot:matrix.org",
                                                                             botDisplayName: "Fenik",
                                                                             command: "animation",
                                                                             description: "получить случайную анимацию")),
                                              range: .init(),
                                              rawSuggestionText: ""),
                                        .init(suggestionType: .command(.init(botUserID: "@fenik_bot:matrix.org",
                                                                             botDisplayName: "Fenik",
                                                                             command: "dice",
                                                                             description: "отправить случайное число")),
                                              range: .init(),
                                              rawSuggestionText: "")
                                     ]) { _ in }
        }
        .padding()
        .background(Color.compound.bgCanvasDefault)
        .previewDisplayName("Commands")
    }
}
