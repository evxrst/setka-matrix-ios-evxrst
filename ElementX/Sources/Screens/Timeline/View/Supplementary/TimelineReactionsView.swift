//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

@MainActor
struct TimelineReactionsView: View {
    private let feedbackGenerator = UIImpactFeedbackGenerator(style: .heavy)
    @Environment(\.layoutDirection) private var layoutDirection: LayoutDirection
    
    let context: TimelineViewModel.Context
    let itemID: TimelineItemIdentifier
    let reactions: [AggregatedReaction]
    let isLayoutRTL: Bool
    var channelStyle = false
    var embeddedInBubble = false
    
    private var collapsed: Binding<Bool>
    
    init(context: TimelineViewModel.Context,
         itemID: TimelineItemIdentifier,
         reactions: [AggregatedReaction],
         isLayoutRTL: Bool = false,
         channelStyle: Bool = false,
         embeddedInBubble: Bool = false) {
        self.context = context
        self.itemID = itemID
        self.reactions = reactions
        self.isLayoutRTL = isLayoutRTL
        self.channelStyle = channelStyle
        self.embeddedInBubble = embeddedInBubble
        
        collapsed = Binding(get: {
            context.reactionsCollapsed[itemID] ?? true
        }, set: {
            context.reactionsCollapsed[itemID] = $0
        })
    }
    
    var reactionsLayoutDirection: LayoutDirection {
        guard isLayoutRTL else { return layoutDirection }
        return layoutDirection == .leftToRight ? .rightToLeft : .leftToRight
    }
    
    var body: some View {
        layout {
            ForEach(reactions) { reaction in
                TimelineReactionButton(reaction: reaction,
                                       mediaProvider: context.mediaProvider,
                                       embeddedInBubble: embeddedInBubble,
                                       toggleReaction: { key in
                                           feedbackGenerator.impactOccurred()
                                           context.send(viewAction: .toggleReaction(key: key, itemID: itemID))
                                       },
                                       showReactionSummary: { key in
                                           context.send(viewAction: .displayReactionSummary(itemID: itemID, key: key))
                                       })
                .reactionLayoutItem(.reaction)
                .environment(\.layoutDirection, layoutDirection)
            }
            
            if isCollapsible {
                Button {
                    collapsed.wrappedValue.toggle()
                } label: {
                    TimelineCollapseButtonLabel(collapsed: collapsed.wrappedValue)
                        .transaction { $0.animation = nil }
                }
                .reactionLayoutItem(.expandCollapse)
                .environment(\.layoutDirection, layoutDirection)
            }
            
            Button {
                context.send(viewAction: .displayEmojiPicker(itemID: itemID))
            } label: {
                TimelineReactionAddMoreButtonLabel(embeddedInBubble: embeddedInBubble)
            }
            .reactionLayoutItem(.addMore)
        }
        .environment(\.layoutDirection, reactionsLayoutDirection)
        .animation(.easeInOut(duration: 0.1).disabledDuringTests(), value: reactions)
        .padding(.leading, embeddedInBubble ? 0 : (channelStyle ? 8 : 4))
        .padding(.top, embeddedInBubble ? 0 : (channelStyle ? 2 : 0))
    }
    
    // MARK: - Private
    
    private var isCollapsible: Bool {
        reactions.count > 5
    }
    
    private var layout: AnyLayout {
        if isCollapsible {
            return AnyLayout(CollapsibleReactionLayout(itemSpacing: 4,
                                                       rowSpacing: 4,
                                                       collapsed: collapsed.wrappedValue,
                                                       rowsBeforeCollapsible: 2))
        }
        
        return AnyLayout(HStackLayout(spacing: 4.0))
    }
}

/// The pill shape for the label that surrounds both the reaction and collapse buttons.
struct TimelineReactionButtonLabel<Content: View>: View {
    var isHighlighted = false
    var embeddedInBubble = false
    @ViewBuilder var content: () -> Content
    
    var body: some View {
        if embeddedInBubble {
            content()
                .background(backgroundShape.fill(overlayBackgroundColor))
                .overlay(backgroundShape.strokeBorder(overlayBorderColor, lineWidth: isHighlighted ? 1 : 0.5))
                .accessibilityElement(children: .combine)
        } else {
            content()
                .background(backgroundShape.inset(by: 1).fill(overlayBackgroundColor))
                .overlay(backgroundShape.inset(by: 2.0).strokeBorder(overlayBorderColor))
                .overlay(backgroundShape.strokeBorder(Color.compound.bgCanvasDefault, lineWidth: 2))
                .accessibilityElement(children: .combine)
        }
    }
    
    var backgroundShape: some InsettableShape {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
    }
    
    var overlayBackgroundColor: Color {
        if embeddedInBubble {
            return isHighlighted ? Color.compound.bgAccentSelected.opacity(0.35) : .compound.bgSubtlePrimary.opacity(0.65)
        }
        return isHighlighted ? Color.compound.bgSubtlePrimary : .compound.bgSubtleSecondary
    }
    
    var overlayBorderColor: Color {
        if embeddedInBubble {
            return isHighlighted ? Color.compound.borderInteractivePrimary.opacity(0.8) : Color.compound.borderInteractiveSecondary.opacity(0.45)
        }
        return isHighlighted ? Color.compound.borderInteractivePrimary : .clear
    }
}

struct TimelineCollapseButtonLabel: View {
    var collapsed: Bool
    @ScaledMetric(relativeTo: .subheadline) private var lineHeight = 20
    
    var body: some View {
        TimelineReactionButtonLabel {
            Text(collapsed ? L10n.screenRoomTimelineReactionsShowMore : L10n.screenRoomTimelineReactionsShowLess)
                .frame(height: lineHeight, alignment: .center)
                .padding(.vertical, 6)
                .padding(.horizontal, 12)
                .font(.compound.bodyMD)
                .foregroundColor(.compound.textPrimary)
        }
    }
}

struct TimelineReactionButton: View {
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    
    let reaction: AggregatedReaction
    let mediaProvider: MediaProviderProtocol?
    var embeddedInBubble = false
    let toggleReaction: (String) -> Void
    let showReactionSummary: (String) -> Void
    @ScaledMetric(relativeTo: .subheadline) private var lineHeight = 20
    
    private var accessibilityLabel: String {
        let reactionLabel = reaction.displayKey
        if reaction.isHighlighted {
            return reaction.count > 1 ? L10n.tr("Localizable", "screen_room_timeline_reaction_including_you_a11y", reaction.count - 1, reactionLabel) : L10n.screenRoomTimelineReactionYouA11y(reactionLabel)
        }
        return L10n.tr("Localizable", "screen_room_timeline_reaction_a11y", reaction.count, reactionLabel)
    }
    
    private var toggleReactionAccessibilityActionName: String {
        let reactionLabel = reaction.displayKey
        return reaction.isHighlighted ? L10n.a11yRemoveReaction(reactionLabel) : L10n.a11yAddReaction(reactionLabel)
    }
    
    var body: some View {
        label
            .onTapGesture {
                toggleReaction(reaction.key)
            }
            .longPressWithFeedback {
                showReactionSummary(reaction.key)
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityHint(toggleReactionAccessibilityActionName)
            .accessibilityAction(named: L10n.screenRoomTimelineReactionsShowReactionsSummary) {
                showReactionSummary(reaction.key)
            }
    }
    
    var label: some View {
        TimelineReactionButtonLabel(isHighlighted: reaction.isHighlighted, embeddedInBubble: embeddedInBubble) {
            HStack(spacing: 4) {
                // Designs have bodyMD for the key but practically this makes
                // emojis too big. bodySM gives a more appropriate size when compared
                // to the count text and the lineHeight/padding in the designs.
                reactionKeyView
                if reaction.count > 1 {
                    Text(String(reaction.count))
                        .font(.compound.bodyMD)
                        .foregroundColor(textColor)
                }
            }
            .frame(height: lineHeight, alignment: .center)
            .padding(.vertical, 6)
            .padding(.horizontal, 12)
            // Prevent emoji Text from being horizontally compressed into a sliver
            // when the parent bubble is content-hugging (e.g. channel video notes).
            .fixedSize(horizontal: true, vertical: false)
        }
    }
    
    var textColor: Color {
        reaction.isHighlighted ? Color.compound.textPrimary : .compound.textSecondary
    }
    
    @ViewBuilder
    private var reactionKeyView: some View {
        if reaction.key.hasPrefix("mxc://"),
           let url = URL(string: reaction.key),
           let mediaProvider {
            LoadableImage(url: url, mediaProvider: mediaProvider) {
                Text(reaction.displayKey)
                    .font(.compound.bodySM)
            }
            .frame(width: 18, height: 18)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        } else {
            Text(reaction.displayKey)
                .font(.compound.bodySM)
                .fixedSize(horizontal: true, vertical: false)
        }
    }
    
}

struct TimelineReactionAddMoreButtonLabel: View {
    var embeddedInBubble = false

    var body: some View {
        TimelineReactionButtonLabel(embeddedInBubble: embeddedInBubble) {
            CompoundIcon(\.reactionAdd, size: .xSmall, relativeTo: .compound.bodySM)
                .padding(.vertical, 8)
                .padding(.horizontal, 12)
                .foregroundColor(.compound.iconSecondary)
                .accessibilityLabel(L10n.actionReact)
        }
    }
}

struct TimelineReactionViewPreviewsContainer: View {
    var body: some View {
        VStack(spacing: 8) {
            TimelineReactionsView(context: TimelineViewModel.mock.context,
                                  itemID: .randomEvent,
                                  reactions: [AggregatedReaction.mockReactionWithLongText,
                                              AggregatedReaction.mockReactionWithLongTextRTL])
            Divider()
            TimelineReactionsView(context: TimelineViewModel.mock.context,
                                  itemID: .randomEvent,
                                  reactions: Array(AggregatedReaction.mockReactions.prefix(3)))
            Divider()
            TimelineReactionsView(context: TimelineViewModel.mock.context,
                                  itemID: .randomEvent,
                                  reactions: AggregatedReaction.mockReactions)
            Divider()
            TimelineReactionsView(context: TimelineViewModel.mock.context,
                                  itemID: .randomEvent,
                                  reactions: AggregatedReaction.mockReactions,
                                  isLayoutRTL: true)
        }
        .background(Color.red)
        .frame(maxWidth: 250, alignment: .leading)
    }
}

struct TimelineReactionView_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        TimelineReactionViewPreviewsContainer()
    }
}
