//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI
import UIKit

struct TimelineItemBubbledStylerView<Content: View>: View {
    @EnvironmentObject private var context: TimelineViewModel.Context
    @Environment(\.timelineGroupStyle) private var timelineGroupStyle
    @Environment(\.focussedEventID) private var focussedEventID
    @ObservedObject private var setkaCustomizationStore = SetkaCustomizationStore.shared
    
    let timelineItem: EventBasedTimelineItemProtocol
    let adjustedDeliveryStatus: TimelineItemDeliveryStatus?
    @ViewBuilder let content: () -> Content
    
    private var isDM: Bool {
        context.viewState.isDM
    }
    
    private var isFocussed: Bool {
        focussedEventID != nil && timelineItem.id.eventID == focussedEventID
    }
    
    private var isPinned: Bool {
        guard context.viewState.timelineKind != .pinned,
              let eventID = timelineItem.id.eventID else {
            return false
        }
        return context.viewState.pinnedEventIDs.contains(eventID)
    }

    /// Main channel feed — used for the inline comments row only.
    private var isChannelMainFeed: Bool {
        context.viewState.isSetkaChannel && !context.viewState.timelineKind.isThread
    }

    /// Original channel post shown at the top of a discussion thread.
    private var isChannelDiscussionRoot: Bool {
        guard context.viewState.isSetkaChannel,
              context.viewState.timelineKind.isThread,
              let rootEventID = context.viewState.timelineKind.threadRootEventID else {
            return false
        }
        return timelineItem.id.eventID == rootEventID
    }

    private var usesChannelPostLayout: Bool {
        isChannelMainFeed || isChannelDiscussionRoot
    }

    private var isChannelVideoNotePost: Bool {
        guard isChannelMainFeed,
              let videoItem = timelineItem as? VideoRoomTimelineItem else { return false }
        return SetkaTimelineHelper.isVideoNote(filename: videoItem.content.filename)
    }

    /// Photo / video-note posts on the channel feed need content-hugging width.
    private var isChannelMediaPost: Bool {
        guard isChannelMainFeed else { return false }
        if timelineItem is ImageRoomTimelineItem {
            return true
        }
        return isChannelVideoNotePost
    }

    private var effectiveIsOutgoing: Bool {
        usesChannelPostLayout ? false : timelineItem.isOutgoing
    }

    private var showsChannelNameInBubble: Bool {
        guard usesChannelPostLayout,
              !isChannelVideoNotePost,
              timelineItem.properties.forwardedFrom == nil,
              let channelName = context.viewState.channelDisplayName,
              !channelName.isEmpty else {
            return false
        }
        return true
    }
    
    /// The base padding applied to bubbles on either side.
    ///
    /// **Note:** This is on top of the insets applied to the cells by the table view.
    private let bubbleHorizontalPadding: CGFloat = 8
    /// Additional padding applied to outgoing bubbles when the avatar is shown
    private var bubbleAvatarPadding: CGFloat {
        guard !timelineItem.isOutgoing, !isDM else { return 0 }
        return 8
    }
    
    var body: some View {
        if usesChannelPostLayout {
            channelPostBody
        } else {
            standardChatBody
        }
    }

    private var standardChatBody: some View {
        ZStack(alignment: .trailingFirstTextBaseline) {
            VStack(alignment: alignment, spacing: -12) {
                if !timelineItem.isOutgoing, !isDM {
                    header
                        .zIndex(1)
                }
                
                VStack(alignment: alignment, spacing: 0) {
                    HStack(spacing: 0) {
                        if timelineItem.isOutgoing {
                            Spacer()
                        }
                        
                        messageBubbleWithReactions
                    }
                    .padding(timelineItem.isOutgoing ? .leading : .trailing, bubbleSideInset)
                    
                    HStack(spacing: 0) {
                        if !timelineItem.isOutgoing {
                            Spacer()
                        }
                        TimelineItemStatusView(timelineItem: timelineItem, adjustedDeliveryStatus: adjustedDeliveryStatus)
                            .environmentObject(context)
                            .padding(.top, 8)
                            .padding(.bottom, 3)
                    }
                }
                .padding(.horizontal, bubbleHorizontalPadding)
                .padding(.leading, bubbleAvatarPadding)
            }
        }
        .padding(EdgeInsets(top: 1, leading: 8, bottom: 1, trailing: 8))
        .highlightedTimelineItem(isFocussed)
    }

    private var channelPostBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let forwardedFrom = timelineItem.properties.forwardedFrom {
                SetkaForwardedMessageHeaderView(source: forwardedFrom,
                                                mediaProvider: context.mediaProvider)
                    .padding(.horizontal, 4)
                    .padding(.bottom, 6)
            }

            HStack(alignment: .top, spacing: 0) {
                messageBubbleWithReactions
            }
            .padding(.trailing, bubbleSideInset)

            if showsChannelDiscussionEmptyHint {
                SetkaChannelDiscussionEmptyHint()
                    .padding(.top, 4)
            }
        }
        .padding(.horizontal, bubbleHorizontalPadding)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .highlightedTimelineItem(isFocussed)
    }

    /// Empty discussion: only the root post remains in the thread timeline.
    private var showsChannelDiscussionEmptyHint: Bool {
        guard isChannelDiscussionRoot else { return false }
        let eventItems = context.viewState.timelineState.itemViewStates.filter { viewState in
            switch viewState.type {
            case .separator, .readMarker, .paginationIndicator, .timelineStart:
                false
            default:
                true
            }
        }
        return eventItems.count <= 1
    }
    
    @ViewBuilder
    private var header: some View {
        if shouldShowSenderDetails {
            HStack(alignment: .top, spacing: 4) {
                TimelineSenderAvatarView(timelineItem: timelineItem)
                HStack(alignment: .center, spacing: 4) {
                    Text(timelineItem.sender.displayName ?? timelineItem.sender.id)
                        .font(.compound.bodySMSemibold)
                        .foregroundColor(.compound.decorativeColor(for: timelineItem.sender.id).text)
                    
                    if timelineItem.sender.displayName != nil, timelineItem.sender.isDisplayNameAmbiguous {
                        Text(timelineItem.sender.id)
                            .font(.compound.bodyXS)
                            .foregroundColor(.compound.textSecondary)
                    }
                }
                .lineLimit(1)
                .scaledPadding(.vertical, 3)
            }
            // sender info are read inside the `TimelineAccessibilityModifier`
            .accessibilityHidden(true)
            .onTapGesture {
                context.send(viewAction: .tappedOnSenderDetails(sender: timelineItem.sender))
            }
            .padding(.top, 8)
        }
    }
    
    private var showsBubbleReactions: Bool {
        context.viewState.timelineKind != .pinned && !timelineItem.properties.reactions.isEmpty
    }

    private var messageBubbleWithReactions: some View {
        VStack(alignment: alignment, spacing: 0) {
            messageBubbleWithActions
                .timelineItemAccessibility(timelineItem) {
                    context.send(viewAction: .displayTimelineItemMenu(itemID: timelineItem.id))
                }

            legacyThreadSummaryRow
        }
    }
    
    var messageBubbleWithActions: some View {
        messageBubble
            .onDoubleTap {
                guard timelineItem.isReactable, context.viewState.canCurrentUserSendMessage else { return }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                context.send(viewAction: .toggleReaction(key: AppSettings.currentSetkaQuickReaction(),
                                                         itemID: timelineItem.id))
            }
            .onTapGesture {
                if context.viewState.selectingMessageIDs != nil {
                    context.send(viewAction: .toggleMessageSelection(itemID: timelineItem.id))
                    return
                }
                // A single-tap recognizer has to sit here, otherwise iOS 17 hijacks the long press
                // and the context menu never appears. The double tap above makes this one wait.
            }
            .overlay(alignment: timelineItem.isOutgoing ? .topLeading : .topTrailing) {
                if let ids = context.viewState.selectingMessageIDs {
                    Image(systemName: ids.contains(timelineItem.id) ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(ids.contains(timelineItem.id) ? Color.white : Color.white.opacity(0.85),
                                         Color.compound.iconAccentPrimary)
                        .padding(4)
                        .allowsHitTesting(false)
                }
            }
            .longPressWithFeedback {
                context.send(viewAction: .displayTimelineItemMenu(itemID: timelineItem.id))
            }
            .swipeRightAction {
                SwipeToReplyView(timelineItem: timelineItem)
            } shouldStartAction: {
                timelineItem.canBeRepliedTo
            } action: {
                context.send(viewAction: .handleTimelineItemMenuAction(itemID: timelineItem.id,
                                                                       action: .reply(isThread: timelineItem.properties.isThreaded)))
            }
            .contextMenu {
                let provider = TimelineItemMenuActionProvider(timelineItem: timelineItem,
                                                              canCurrentUserSendMessage: context.viewState.canCurrentUserSendMessage,
                                                              canCurrentUserRedactSelf: context.viewState.canCurrentUserRedactSelf,
                                                              canCurrentUserRedactOthers: context.viewState.canCurrentUserRedactOthers,
                                                              canCurrentUserPin: context.viewState.canCurrentUserPin,
                                                              pinnedEventIDs: context.viewState.pinnedEventIDs,
                                                              isDM: context.viewState.isDM,
                                                              isViewSourceEnabled: context.viewState.isViewSourceEnabled,
                                                              areThreadsEnabled: context.viewState.areThreadsEnabled,
                                                              timelineKind: context.viewState.timelineKind,
                                                              emojiProvider: context.viewState.emojiProvider)
                TimelineItemMacContextMenu(item: timelineItem, actionProvider: provider) { action in
                    context.send(viewAction: .handleTimelineItemMenuAction(itemID: timelineItem.id, action: action))
                }
            }
            .pinnedIndicator(isPinned: isPinned, isOutgoing: timelineItem.isOutgoing)
            .padding(.top, messageBubbleTopPadding)
    }
    
    var messageBubble: some View {
        postBubbleContent
            .bubbleBackground(isOutgoing: effectiveIsOutgoing,
                              insets: effectiveBubbleInsets,
                              cornerRadius: resolvedChannelBubbleCornerRadius,
                              color: resolvedBubbleColor,
                              gradientColors: resolvedBubbleGradientColors)
            // Cap where text wraps. The bubble stays as wide as its text or media
            // and the row above keeps it on the leading edge.
            .frame(maxWidth: usesChannelPostLayout ? channelBubbleMaxWidth : nil, alignment: .leading)
    }

    private var channelBubbleMaxWidth: CGFloat {
        UIScreen.main.bounds.width - (bubbleHorizontalPadding * 2) - bubbleSideInset
    }

    @ViewBuilder
    private var postBubbleContent: some View {
        if usesChannelPostLayout, !isChannelVideoNotePost {
            channelPostBubble
        } else if usesChannelPostLayout {
            VStack(alignment: .leading, spacing: 0) {
                contentWithReply
                channelPostMetaSection
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                contentWithReply
                    .timelineItemSendInfo(timelineItem: timelineItem, adjustedDeliveryStatus: adjustedDeliveryStatus, context: context)

                // Below the message (Telegram-style); beside it the buttons squeezed the text and overflowed the bubble.
                botInlineKeyboard
                    .padding(.top, 6)

                bubbleReactionsSection
            }
        }
    }

    /// Width comes from the text and media. The name, time and comment row fill that
    /// width afterwards, so a short post stays narrow and still sits on the leading edge.
    private var channelPostBubble: some View {
        TimelineBubbleLayout(spacing: 0) {
            channelPostBubbleHeader
                .timelineBubbleLayoutSize(.natural)

            if showsChannelNameInBubble {
                SetkaChannelBubbleDivider()
                    .padding(.bottom, 8)
                    .hidden()
                    .timelineBubbleLayoutSize(.bubbleWidth(mode: .layout))
                SetkaChannelBubbleDivider()
                    .padding(.bottom, 8)
                    .timelineBubbleLayoutSize(.bubbleWidth(mode: .rendering))
            }

            contentWithReply
                .timelineBubbleLayoutSize(.natural)

            botInlineKeyboard
                .timelineBubbleLayoutSize(.bubbleWidth(mode: .rendering))

            standardChannelPostMetaSection(fillsWidth: false)
                .hidden()
                .timelineBubbleLayoutSize(.bubbleWidth(mode: .layout))
            standardChannelPostMetaSection(fillsWidth: true)
                .timelineBubbleLayoutSize(.bubbleWidth(mode: .rendering))

            if isChannelMainFeed {
                SetkaChannelBubbleDivider(opacity: 0.92, height: 1)
                    .padding(.top, 4)
                    .padding(.bottom, 2)
                    .hidden()
                    .timelineBubbleLayoutSize(.bubbleWidth(mode: .layout))
                SetkaChannelBubbleDivider(opacity: 0.92, height: 1)
                    .padding(.top, 4)
                    .timelineBubbleLayoutSize(.bubbleWidth(mode: .rendering))

                channelCommentsRow(fillsWidth: false)
                    .hidden()
                    .timelineBubbleLayoutSize(.bubbleWidth(mode: .layout))
                channelCommentsRow(fillsWidth: true)
                    .timelineBubbleLayoutSize(.bubbleWidth(mode: .rendering))
            }
        }
    }

    private func channelCommentsRow(fillsWidth: Bool) -> some View {
        let replyCount: Int = {
            switch timelineItem.properties.threadSummary {
            case .loaded(_, _, _, let numberOfReplies):
                return numberOfReplies
            default:
                return 0
            }
        }()
        return SetkaChannelCommentsRow(replyCount: replyCount, fillsWidth: fillsWidth) {
            context.send(viewAction: .displayThread(itemID: timelineItem.id))
        }
    }

    @ViewBuilder
    private var botInlineKeyboard: some View {
        if let keyboard = timelineItem.properties.botInlineKeyboard, !keyboard.isEmpty {
            SetkaBotInlineKeyboardView(keyboard: keyboard)
        }
    }

    @ViewBuilder
    private var channelPostMetaSection: some View {
        // Video notes hug a ~148pt circle; keeping reactions in the same HStack as
        // views/time compresses emoji pills into thin colored slivers. Stack them.
        if isChannelVideoNotePost {
            videoNoteChannelPostMetaSection
        } else {
            standardChannelPostMetaSection(fillsWidth: true)
        }
    }

    private func standardChannelPostMetaSection(fillsWidth: Bool) -> some View {
        HStack(alignment: .center, spacing: 6) {
            if showsBubbleReactions {
                TimelineReactionsView(context: context,
                                      itemID: timelineItem.id,
                                      reactions: timelineItem.properties.reactions,
                                      isLayoutRTL: false,
                                      embeddedInBubble: true)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
                    .padding(.leading, -2)
                    .onTapGesture { }
            }

            if fillsWidth {
                Spacer(minLength: 8)
            }

            SetkaChannelPostMetaRow(viewCount: channelPostViewCount,
                                    timestamp: timelineItem.timestamp,
                                    isEdited: timelineItem.properties.isEdited)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.top, showsBubbleReactions ? 2 : 6)
        .padding(.bottom, 2)
    }

    private var videoNoteChannelPostMetaSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            if showsBubbleReactions {
                TimelineReactionsView(context: context,
                                      itemID: timelineItem.id,
                                      reactions: timelineItem.properties.reactions,
                                      isLayoutRTL: false,
                                      embeddedInBubble: true)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.leading, -2)
                    .onTapGesture { }
            }

            HStack(alignment: .center, spacing: 8) {
                SetkaChannelPostMetaRow(viewCount: channelPostViewCount,
                                        timestamp: timelineItem.timestamp,
                                        isEdited: timelineItem.properties.isEdited)
                SetkaChannelCircleCommentsButton(replyCount: channelVideoNoteReplyCount) {
                    context.send(viewAction: .displayThread(itemID: timelineItem.id))
                }
            }
        }
        .padding(.top, showsBubbleReactions ? 2 : 6)
        .padding(.bottom, 2)
    }

    private var channelVideoNoteReplyCount: Int {
        switch timelineItem.properties.threadSummary {
        case .loaded(_, _, _, let numberOfReplies):
            return numberOfReplies
        default:
            return 0
        }
    }

    private var channelPostViewCount: Int? {
        guard let eventID = timelineItem.id.eventID else { return nil }
        return context.viewState.channelPostViewCounts[eventID]
    }

    @ViewBuilder
    private var bubbleReactionsSection: some View {
        if showsBubbleReactions {
            TimelineReactionsView(context: context,
                                  itemID: timelineItem.id,
                                  reactions: timelineItem.properties.reactions,
                                  isLayoutRTL: timelineItem.isOutgoing,
                                  embeddedInBubble: true)
                .padding(.horizontal, 4)
                .padding(.bottom, 6)
                .padding(.top, 6)
                .onTapGesture { }
        }
    }

    private var standardMessageBubble: some View {
        postBubbleContent
    }

    private var channelMediaMessageBubble: some View {
        postBubbleContent
    }

    @ViewBuilder
    private var channelPostBubbleHeader: some View {
        if showsChannelNameInBubble, let channelName = context.viewState.channelDisplayName {
            SetkaChannelPostInBubbleHeader(displayName: channelName,
                                           avatarURL: context.viewState.channelAvatarURL,
                                           mediaProvider: context.mediaProvider)
        }
    }

    /// Non-channel thread summary row (Element default).
    @ViewBuilder
    private var legacyThreadSummaryRow: some View {
        if !isChannelMainFeed,
           context.viewState.areThreadsEnabled,
           !context.viewState.timelineKind.isThread,
           let threadSummary = timelineItem.properties.threadSummary {
            TimelineThreadSummaryView(threadSummary: threadSummary) {
                context.send(viewAction: .displayThread(itemID: timelineItem.id))
            }
            .padding(5)
        }
    }

    /// The default bubble colour, used to detect items that should keep their custom rendering (media, stickers).
    private var defaultBubbleColor: Color? {
        // Video circles sit on the chat wallpaper without a rectangular bubble.
        if isChannelVideoNotePost {
            return nil
        }
        if usesChannelPostLayout {
            return .compound._bgBubbleIncoming
        }
        if isChannelMediaPost {
            return timelineItem.isOutgoing ? .compound._bgBubbleOutgoing : .compound._bgBubbleIncoming
        }
        return timelineItem.bubbleBackgroundColor
    }

    private var effectiveBubbleInsets: EdgeInsets {
        if isChannelVideoNotePost {
            return EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4)
        }
        if usesChannelPostLayout {
            let hasComments = isChannelMainFeed && !isChannelVideoNotePost
            return EdgeInsets(top: 9, leading: 12, bottom: hasComments ? 0 : 8, trailing: 12)
        }
        if isChannelMediaPost {
            return EdgeInsets(around: 8)
        }
        return timelineItem.bubbleInsets
    }

    private var effectiveContentCornerRadius: CGFloat {
        if isChannelMediaPost {
            return 8
        }
        return timelineItem.contentCornerRadius
    }

    /// The bubble colour after applying the user's Setka customization (when set).
    private var resolvedBubbleColor: Color? {
        guard defaultBubbleColor != nil else { return nil }
        let isOutgoing = usesChannelPostLayout ? false : timelineItem.isOutgoing
        return setkaCustomizationStore.customization.bubbleColor(isOutgoing: isOutgoing) ?? defaultBubbleColor
    }

    /// The custom gradient stops for the bubble, or `nil` to fall back to a solid colour.
    private var resolvedBubbleGradientColors: [Color]? {
        guard defaultBubbleColor != nil else { return nil }
        let isOutgoing = usesChannelPostLayout ? false : timelineItem.isOutgoing
        let colors = setkaCustomizationStore.customization.bubbleGradientColors(isOutgoing: isOutgoing)
        return (colors?.count ?? 0) >= 2 ? colors : nil
    }

    private var resolvedBubbleCornerRadius: CGFloat {
        guard defaultBubbleColor != nil else { return 12 }
        return setkaCustomizationStore.customization.bubbleRadius
    }

    /// Side inset that constrains bubble width; mirrors Android `bubbleWidthPercent` (default 78%).
    private var bubbleSideInset: CGFloat {
        max(8, (100 - setkaCustomizationStore.customization.bubbleWidthPercent) * 0.62)
    }

    private var resolvedChannelBubbleCornerRadius: CGFloat {
        usesChannelPostLayout ? 14 : resolvedBubbleCornerRadius
    }

    var contentWithReply: some View {
        TimelineBubbleLayout(spacing: 8) {
            if !context.viewState.timelineKind.isThread, timelineItem.properties.isThreaded {
                ThreadDecorator()
                    .padding(.leading, 4)
                    .timelineBubbleLayoutSize(.natural)
            }
            
            if let replyDetails = timelineItem.properties.replyDetails {
                // The rendered reply bubble with a greedy width. The custom layout prevents
                // the infinite width from increasing the overall width of the view.
                
                TimelineReplyView(placement: .timeline, timelineItemReplyDetails: replyDetails, maxWidth: .infinity)
                    .timelineBubbleLayoutSize(.bubbleWidth(mode: .rendering))
                    .onTapGesture {
                        if context.viewState.timelineKind != .pinned {
                            context.send(viewAction: .focusOnEventID(replyDetails.eventID))
                        }
                    }
                
                // Add a fixed width reply bubble that is used for layout calculations but won't be rendered.
                TimelineReplyView(placement: .timeline, timelineItemReplyDetails: replyDetails)
                    .timelineBubbleLayoutSize(.bubbleWidth(mode: .layout))
                    .hidden()
            }
            
            content()
                .scaleEffect(setkaCustomizationStore.customization.messageScale, anchor: timelineItem.isOutgoing ? .bottomTrailing : .bottomLeading)
                .timelineBubbleLayoutSize(.natural)
                .cornerRadius(effectiveContentCornerRadius)
        }
    }

    private var messageBubbleTopPadding: CGFloat {
        if usesChannelPostLayout {
            return 4
        }
        guard timelineItem.isOutgoing || isDM else { return 0 }
        return timelineGroupStyle == .single || timelineGroupStyle == .first ? 8 : 0
    }

    private var alignment: HorizontalAlignment {
        timelineItem.isOutgoing ? .trailing : .leading
    }

    private var shouldShowSenderDetails: Bool {
        timelineGroupStyle.shouldShowSenderDetails
    }
}

@MainActor
private extension EventBasedTimelineItemProtocol {
    var bubbleBackgroundColor: Color? {
        let defaultColor: Color = isOutgoing ? .compound._bgBubbleOutgoing : .compound._bgBubbleIncoming
        
        switch self {
        case is ImageRoomTimelineItem, is VideoRoomTimelineItem:
            // In case a reply detail or a thread decorator is present we render the color and the padding
            return properties.replyDetails != nil || properties.isThreaded || hasMediaCaption ? defaultColor : nil
        case is StickerRoomTimelineItem:
            return nil
        default:
            return defaultColor
        }
    }
    
    /// The insets for the full bubble content.
    /// Padding affecting just the "send info" should be added inside `TimelineItemSendInfoView`
    var bubbleInsets: EdgeInsets {
        let defaultInsets: EdgeInsets = .init(around: 8)
        
        switch self {
        case is StickerRoomTimelineItem:
            return .zero
        case is PollRoomTimelineItem:
            return .init(top: 12, leading: 12, bottom: 4, trailing: 12)
        // In case a reply detail or a thread decorator is present we render the color and the padding
        case is ImageRoomTimelineItem, is VideoRoomTimelineItem:
            return properties.replyDetails != nil || properties.isThreaded || hasMediaCaption ? defaultInsets : .zero
        case is GalleryRoomTimelineItem:
            // Photos sit flush in one rounded mask. Padding here painted the thick white frame.
            return hasGalleryCaption ? EdgeInsets(top: 0, leading: 0, bottom: 6, trailing: 0) : .zero
        case let locationTimelineItem as LocationRoomTimelineItem:
            return locationTimelineItem.content.geoURI == nil ||
                properties.replyDetails != nil ||
                properties.isThreaded ? defaultInsets : .zero
        case is LiveLocationRoomTimelineItem:
            return properties.replyDetails != nil ||
                properties.isThreaded ? defaultInsets : .zero
        default:
            return defaultInsets
        }
    }
    
    var contentCornerRadius: CGFloat {
        switch self {
        case is ImageRoomTimelineItem, is VideoRoomTimelineItem, is LocationRoomTimelineItem, is LiveLocationRoomTimelineItem:
            return properties.replyDetails != nil || properties.isThreaded ? 8 : .zero
        default:
            return .zero
        }
    }
}

private extension EdgeInsets {
    init(around: CGFloat) {
        self.init(top: around, leading: around, bottom: around, trailing: around)
    }
    
    static var zero: Self = .init(around: 0)
}

extension EventBasedTimelineItemProtocol {
    var hasGalleryCaption: Bool {
        guard let gallery = self as? GalleryRoomTimelineItem else { return false }
        return gallery.content.caption?.isEmpty == false
    }
}

private struct PinnedIndicatorViewModifier: ViewModifier {
    let isPinned: Bool
    let isOutgoing: Bool
    
    func body(content: Content) -> some View {
        if isPinned {
            HStack(alignment: .top, spacing: 8) {
                if isOutgoing {
                    pinnedIndicator
                }
                content
                    .layoutPriority(1)
                if !isOutgoing {
                    pinnedIndicator
                }
            }
        } else {
            content
        }
    }
    
    private var pinnedIndicator: some View {
        CompoundIcon(\.pinSolid, size: .xSmall, relativeTo: .compound.bodyMD)
            .foregroundStyle(Color.compound.iconTertiary)
            .accessibilityLabel(L10n.commonPinned)
    }
}

private extension View {
    func pinnedIndicator(isPinned: Bool, isOutgoing: Bool) -> some View {
        modifier(PinnedIndicatorViewModifier(isPinned: isPinned, isOutgoing: isOutgoing))
    }
}

private extension TimelineItemKeyForwarder {
    static var test: TimelineItemKeyForwarder {
        TimelineItemKeyForwarder(id: "@alice:matrix.org", displayName: "alice")
    }
}

// MARK: - Previews

struct TimelineItemBubbledStylerView_Previews: PreviewProvider, TestablePreview {
    static let viewModel: TimelineViewModel = {
        let appSettings = AppSettings.volatile()
        appSettings.threadsEnabled = true
        
        let roomProxy = JoinedRoomProxyMock(.init())
        return TimelineViewModel(roomProxy: roomProxy,
                                 focussedEventID: nil,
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
    }()
    
    static let viewModelWithPins: TimelineViewModel = {
        let appSettings = AppSettings.volatile()
        appSettings.threadsEnabled = true
        
        let roomProxy = JoinedRoomProxyMock(.init(name: "Preview Room", pinnedEventIDs: ["pinned"]))
        return TimelineViewModel(roomProxy: roomProxy,
                                 focussedEventID: nil,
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
    }()
    
    static var previews: some View {
        mockTimeline
            .previewDisplayName("Mock Timeline")
            .previewLayout(.fixed(width: 390, height: 900))
            .padding(.bottom, 20)
        mockTimeline
            .environment(\.layoutDirection, .rightToLeft)
            .previewDisplayName("Mock Timeline RTL")
            .previewLayout(.fixed(width: 390, height: 900))
            .padding(.bottom, 20)
        replies
            .previewDisplayName("Replies")
        threadDecorator
            .previewDisplayName("Thread decorator")
            .previewLayout(.fixed(width: 390, height: 1700))
            .padding(.bottom, 20)
        threadSummary
            .previewDisplayName("Thread summary")
            .previewLayout(.fixed(width: 390, height: 1700))
            .padding(.bottom, 20)
        encryptionAuthenticity
            .previewDisplayName("Encryption Indicators")
        encryptionForwarder
            .previewLayout(.sizeThatFits)
            .previewDisplayName("Encryption Forwarder Info")
        pinned
            .previewDisplayName("Pinned messages")
            .previewLayout(.fixed(width: 390, height: 1150))
            .padding(.bottom, 20)
    }
    
    static var mockTimeline: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(viewModel.state.timelineState.itemViewStates) { viewState in
                    RoomTimelineItemView(viewState: viewState)
                }
            }
        }
        .environmentObject(viewModel.context)
        .environment(\.timelineContext, viewModel.context)
    }
    
    static var replies: some View {
        VStack(spacing: 0) {
            RoomTimelineItemView(viewState: .init(item: TextRoomTimelineItem(id: .randomEvent,
                                                                             timestamp: .mock,
                                                                             isOutgoing: true,
                                                                             isEditable: false,
                                                                             canBeRepliedTo: true,
                                                                             sender: .init(id: "whoever"),
                                                                             content: .init(body: "A long message that should be on multiple lines."),
                                                                             properties: .init(replyDetails: .loaded(sender: .init(id: "", displayName: "Alice"),
                                                                                                                     eventID: "123",
                                                                                                                     eventContent: .message(.text(.init(body: "Short")))))),
                                                  groupStyle: .single))
            
            let properties = RoomTimelineItemProperties(replyDetails: .loaded(sender: .init(id: "", displayName: "Alice"),
                                                                              eventID: "123",
                                                                              eventContent: .message(.text(.init(body: "A long message that should be on more than 2 lines and so will be clipped by the layout.")))))
            RoomTimelineItemView(viewState: .init(item: TextRoomTimelineItem(id: .randomEvent,
                                                                             timestamp: .mock,
                                                                             isOutgoing: true,
                                                                             isEditable: false,
                                                                             canBeRepliedTo: true,
                                                                             sender: .init(id: "whoever"),
                                                                             content: .init(body: "Short message"),
                                                                             properties: properties),
                                                  groupStyle: .single))
        }
        .environmentObject(viewModel.context)
        .environment(\.timelineContext, viewModel.context)
    }
    
    static var threadDecorator: some View {
        ScrollView {
            MockTimelineContent(isThreaded: true)
        }
        .environmentObject(viewModel.context)
        .environment(\.timelineContext, viewModel.context)
    }
    
    static var threadSummary: some View {
        ScrollView {
            let threadSummary = TimelineItemThreadSummary.loaded(senderID: "@alice:matrix.org",
                                                                 sender: .init(id: "@alice:matrix.org", displayName: "Alice"),
                                                                 latestEventContent: .message(.text(.init(body: "This is a very long, multi-lined, threaded message"))),
                                                                 numberOfReplies: 42)
            
            MockTimelineContent(threadSummary: threadSummary)
        }
        .environmentObject(viewModelWithPins.context)
        .environment(\.timelineContext, viewModel.context)
    }
    
    static var pinned: some View {
        ScrollView {
            MockTimelineContent(isPinned: true)
        }
        .environmentObject(viewModelWithPins.context)
        .environment(\.timelineContext, viewModel.context)
    }
    
    static var encryptionAuthenticity: some View {
        VStack(spacing: 0) {
            RoomTimelineItemView(viewState: .init(item: TextRoomTimelineItem(id: .randomEvent,
                                                                             timestamp: .mock,
                                                                             isOutgoing: true,
                                                                             isEditable: false,
                                                                             canBeRepliedTo: true,
                                                                             sender: .init(id: "whoever"),
                                                                             content: .init(body: "A long message that should be on multiple lines."),
                                                                             properties: RoomTimelineItemProperties(encryptionAuthenticity: .unsignedDevice(color: .red))),
                                                  groupStyle: .single))
            
            RoomTimelineItemView(viewState: .init(item: TextRoomTimelineItem(id: .randomEvent,
                                                                             timestamp: .mock,
                                                                             isOutgoing: true,
                                                                             isEditable: false,
                                                                             canBeRepliedTo: true,
                                                                             sender: .init(id: "whoever"),
                                                                             content: .init(body: "A long message that should be on multiple lines."),
                                                                             properties: RoomTimelineItemProperties(isEdited: true,
                                                                                                                    encryptionAuthenticity: .unsignedDevice(color: .red))),
                                                  groupStyle: .single))
            
            RoomTimelineItemView(viewState: .init(item: TextRoomTimelineItem(id: .randomEvent,
                                                                             timestamp: .mock,
                                                                             isOutgoing: false,
                                                                             isEditable: false,
                                                                             canBeRepliedTo: true,
                                                                             sender: .init(id: "whoever"),
                                                                             content: .init(body: "Short message"),
                                                                             properties: RoomTimelineItemProperties(encryptionAuthenticity: .unknownDevice(color: .red))),
                                                  groupStyle: .first))
            
            RoomTimelineItemView(viewState: .init(item: TextRoomTimelineItem(id: .randomEvent,
                                                                             timestamp: .mock,
                                                                             isOutgoing: false,
                                                                             isEditable: false,
                                                                             canBeRepliedTo: true,
                                                                             sender: .init(id: "whoever"),
                                                                             content: .init(body: "Message goes Here"),
                                                                             properties: RoomTimelineItemProperties(encryptionAuthenticity: .notGuaranteed(color: .gray))),
                                                  groupStyle: .last))
            
            ImageRoomTimelineView(timelineItem: ImageRoomTimelineItem(id: .randomEvent,
                                                                      timestamp: .mock,
                                                                      isOutgoing: false,
                                                                      isEditable: false,
                                                                      canBeRepliedTo: true,
                                                                      sender: .init(id: "Bob"),
                                                                      content: .init(filename: "other.png",
                                                                                     imageInfo: .mockImage,
                                                                                     thumbnailInfo: nil),
                                                                      
                                                                      properties: RoomTimelineItemProperties(encryptionAuthenticity: .notGuaranteed(color: .gray))))
            
            VoiceMessageRoomTimelineView(timelineItem: .init(id: .randomEvent,
                                                             timestamp: .mock,
                                                             isOutgoing: true,
                                                             isEditable: false,
                                                             canBeRepliedTo: true,
                                                             sender: .init(id: ""),
                                                             content: .init(filename: "audio.ogg",
                                                                            duration: 100,
                                                                            waveform: EstimatedWaveform.mockWaveform,
                                                                            source: nil,
                                                                            fileSize: nil,
                                                                            contentType: nil),
                                                             properties: RoomTimelineItemProperties(isThreaded: true,
                                                                                                    encryptionAuthenticity: .notGuaranteed(color: .gray))),
                                         playerState: AudioPlayerState(id: .timelineItemIdentifier(.randomEvent),
                                                                       title: L10n.commonVoiceMessage,
                                                                       duration: 10,
                                                                       waveform: EstimatedWaveform.mockWaveform))
        }
        .environmentObject(viewModel.context)
        .environment(\.timelineContext, viewModel.context)
    }
    
    static var encryptionForwarder: some View {
        VStack(spacing: 0) {
            RoomTimelineItemView(viewState: .init(item: TextRoomTimelineItem(id: .randomEvent,
                                                                             timestamp: .mock,
                                                                             isOutgoing: true,
                                                                             isEditable: false,
                                                                             canBeRepliedTo: true,
                                                                             sender: .init(id: "whoever"),
                                                                             content: .init(body: "A long message that should be on multiple lines."),
                                                                             properties: RoomTimelineItemProperties(isEdited: true, encryptionForwarder: .test)),
                                                  groupStyle: .single))
            
            RoomTimelineItemView(viewState: .init(item: TextRoomTimelineItem(id: .randomEvent,
                                                                             timestamp: .mock,
                                                                             isOutgoing: true,
                                                                             isEditable: false,
                                                                             canBeRepliedTo: true,
                                                                             sender: .init(id: "whoever"),
                                                                             content: .init(body: "A long message that should be on multiple lines."),
                                                                             properties: RoomTimelineItemProperties(encryptionForwarder: .test)),
                                                  groupStyle: .single))
            
            RoomTimelineItemView(viewState: .init(item: TextRoomTimelineItem(id: .randomEvent,
                                                                             timestamp: .mock,
                                                                             isOutgoing: false,
                                                                             isEditable: false,
                                                                             canBeRepliedTo: true,
                                                                             sender: .init(id: "whoever"),
                                                                             content: .init(body: "Short message"),
                                                                             properties: RoomTimelineItemProperties(encryptionForwarder: .test)),
                                                  groupStyle: .first))
            
            RoomTimelineItemView(viewState: .init(item: TextRoomTimelineItem(id: .randomEvent,
                                                                             timestamp: .mock,
                                                                             isOutgoing: false,
                                                                             isEditable: false,
                                                                             canBeRepliedTo: true,
                                                                             sender: .init(id: "whoever"),
                                                                             content: .init(body: "Message goes Here"),
                                                                             properties: RoomTimelineItemProperties(encryptionForwarder: .test)),
                                                  groupStyle: .last))
            
            ImageRoomTimelineView(timelineItem: ImageRoomTimelineItem(id: .randomEvent,
                                                                      timestamp: .mock,
                                                                      isOutgoing: false,
                                                                      isEditable: false,
                                                                      canBeRepliedTo: true,
                                                                      sender: .init(id: "Bob"),
                                                                      content: .init(filename: "other.png",
                                                                                     imageInfo: .mockImage,
                                                                                     thumbnailInfo: nil),
                                                                      properties: RoomTimelineItemProperties(encryptionForwarder: .test)))
            
            VoiceMessageRoomTimelineView(timelineItem: .init(id: .randomEvent,
                                                             timestamp: .mock,
                                                             isOutgoing: true,
                                                             isEditable: false,
                                                             canBeRepliedTo: true,
                                                             sender: .init(id: ""),
                                                             content: .init(filename: "audio.ogg",
                                                                            duration: 100,
                                                                            waveform: EstimatedWaveform.mockWaveform,
                                                                            source: nil,
                                                                            fileSize: nil,
                                                                            contentType: nil),
                                                             properties: RoomTimelineItemProperties(isThreaded: true,
                                                                                                    encryptionForwarder: .test)),
                                         playerState: AudioPlayerState(id: .timelineItemIdentifier(.randomEvent),
                                                                       title: L10n.commonVoiceMessage,
                                                                       duration: 10,
                                                                       waveform: EstimatedWaveform.mockWaveform))
        }
        .environmentObject(viewModel.context)
        .environment(\.timelineContext, viewModel.context)
    }
}

private struct MockTimelineContent: View {
    var isThreaded = false
    var isPinned = false
    var threadSummary: TimelineItemThreadSummary?
    
    var body: some View {
        RoomTimelineItemView(viewState: .init(item: TextRoomTimelineItem(id: makeItemIdentifier(),
                                                                         timestamp: .mock,
                                                                         isOutgoing: true,
                                                                         isEditable: false,
                                                                         canBeRepliedTo: true,
                                                                         sender: .init(id: "whoever"),
                                                                         content: .init(body: "A long message that should be on multiple lines."),
                                                                         properties: .init(replyDetails: replyDetails,
                                                                                           isThreaded: isThreaded,
                                                                                           threadSummary: threadSummary)),
                                              groupStyle: .single))
        
        AudioRoomTimelineView(timelineItem: .init(id: makeItemIdentifier(),
                                                  timestamp: .mock,
                                                  isOutgoing: true,
                                                  isEditable: false,
                                                  canBeRepliedTo: true,
                                                  sender: .init(id: ""),
                                                  content: .init(filename: "audio.ogg",
                                                                 duration: 100,
                                                                 waveform: EstimatedWaveform.mockWaveform,
                                                                 source: nil,
                                                                 fileSize: nil,
                                                                 contentType: nil),
                                                  properties: .init(replyDetails: replyDetails,
                                                                    isThreaded: isThreaded,
                                                                    threadSummary: threadSummary)),
                              playerState: AudioPlayerState(id: .timelineItemIdentifier(.randomEvent),
                                                            title: L10n.commonAudio,
                                                            duration: 100,
                                                            waveform: EstimatedWaveform.mockWaveform))
        
        FileRoomTimelineView(timelineItem: .init(id: makeItemIdentifier(),
                                                 timestamp: .mock,
                                                 isOutgoing: false,
                                                 isEditable: false,
                                                 canBeRepliedTo: true,
                                                 sender: .init(id: ""),
                                                 content: .init(filename: "file.txt",
                                                                caption: "File",
                                                                source: nil,
                                                                fileSize: nil,
                                                                thumbnailSource: nil,
                                                                contentType: nil),
                                                 properties: .init(replyDetails: replyDetails,
                                                                   isThreaded: isThreaded,
                                                                   threadSummary: threadSummary)))
        
        ImageRoomTimelineView(timelineItem: .init(id: makeItemIdentifier(),
                                                  timestamp: .mock,
                                                  isOutgoing: true,
                                                  isEditable: true,
                                                  canBeRepliedTo: true,
                                                  sender: .init(id: ""),
                                                  content: .init(filename: "image.jpg",
                                                                 imageInfo: .mockImage,
                                                                 thumbnailInfo: nil),
                                                  properties: .init(replyDetails: replyDetails,
                                                                    isThreaded: isThreaded,
                                                                    threadSummary: threadSummary)))
        
        LocationRoomTimelineView(timelineItem: .init(id: makeItemIdentifier(),
                                                     timestamp: .mock,
                                                     isOutgoing: false,
                                                     isEditable: false,
                                                     canBeRepliedTo: true,
                                                     sender: .init(id: "Bob"),
                                                     content: .init(body: "Fallback geo uri description",
                                                                    geoURI: .init(latitude: 41.902782,
                                                                                  longitude: 12.496366)),
                                                     properties: .init(replyDetails: replyDetails,
                                                                       isThreaded: isThreaded,
                                                                       threadSummary: threadSummary)))
        
        VoiceMessageRoomTimelineView(timelineItem: .init(id: makeItemIdentifier(),
                                                         timestamp: .mock,
                                                         isOutgoing: true,
                                                         isEditable: false,
                                                         canBeRepliedTo: true,
                                                         sender: .init(id: ""),
                                                         content: .init(filename: "audio.ogg",
                                                                        duration: 100,
                                                                        waveform: EstimatedWaveform.mockWaveform,
                                                                        source: nil,
                                                                        fileSize: nil,
                                                                        contentType: nil),
                                                         properties: .init(replyDetails: replyDetails,
                                                                           isThreaded: isThreaded,
                                                                           threadSummary: threadSummary)),
                                     playerState: AudioPlayerState(id: .timelineItemIdentifier(.randomEvent),
                                                                   title: L10n.commonVoiceMessage,
                                                                   duration: 10,
                                                                   waveform: EstimatedWaveform.mockWaveform))
    }
    
    func makeItemIdentifier() -> TimelineItemIdentifier {
        isPinned ? .event(uniqueID: .init(""), eventOrTransactionID: .eventID("pinned")) : .randomEvent
    }
    
    var replyDetails: TimelineItemReplyDetails? {
        isThreaded ? .loaded(sender: .init(id: "", displayName: "Alice"),
                             eventID: "123",
                             eventContent: .message(.text(.init(body: "Short")))) : nil
    }
}
