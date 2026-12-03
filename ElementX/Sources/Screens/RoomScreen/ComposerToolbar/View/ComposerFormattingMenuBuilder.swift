//
// Copyright 2025 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import UIKit
import WysiwygComposer

enum ComposerFormattingMenuBuilder {
    @MainActor
    static func buildMenu(formatItems: [FormatItem],
                          suggestedActions: [UIMenuElement],
                          onFormatAction: @escaping (ComposerAction) -> Void) -> UIMenu {
        let resolvedItems = resolvedFormatItems(formatItems)
        
        let formattingActions = resolvedItems.map { item in
            UIAction(title: item.composerMenuTitle,
                     image: item.type.formatMenuImage,
                     identifier: UIAction.Identifier(item.accessibilityIdentifier),
                     attributes: item.state == .disabled ? .disabled : [],
                     state: item.state == .reversed ? .on : .off) { _ in
                DispatchQueue.main.async {
                    onFormatAction(item.type.composerAction)
                }
            }
        }
        
        guard !formattingActions.isEmpty else {
            return UIMenu(children: suggestedActions)
        }
        
        let formattingMenu = UIMenu(title: L10n.screenRoomAttachmentTextFormatting,
                                    image: UIImage(systemName: "textformat"),
                                    children: formattingActions)
        
        return UIMenu(children: suggestedActions + [formattingMenu])
    }

    private static func resolvedFormatItems(_ formatItems: [FormatItem]) -> [FormatItem] {
        FormatItem.resolvedFormatItems(formatItems)
    }
}

extension FormatItem {
    static func resolvedFormatItems(_ formatItems: [FormatItem]) -> [FormatItem] {
        guard !formatItems.isEmpty,
              formatItems.contains(where: { $0.state != .disabled }) else {
            return FormatType.allCases.map { FormatItem(type: $0, state: .enabled) }
        }
        return formatItems
    }
    
    var composerMenuTitle: String {
        switch type {
        case .bold:
            L10n.richTextEditorFormatBold
        case .italic:
            L10n.richTextEditorFormatItalic
        case .underline:
            L10n.richTextEditorFormatUnderline
        case .strikeThrough:
            L10n.richTextEditorFormatStrikethrough
        case .unorderedList:
            L10n.richTextEditorBulletList
        case .orderedList:
            L10n.richTextEditorNumberedList
        case .indent:
            L10n.richTextEditorIndent
        case .unindent:
            L10n.richTextEditorUnindent
        case .inlineCode:
            L10n.richTextEditorInlineCode
        case .codeBlock:
            L10n.richTextEditorCodeBlock
        case .quote:
            L10n.richTextEditorQuote
        case .link:
            L10n.richTextEditorLink
        }
    }
}

private extension FormatType {
    var formatMenuImage: UIImage? {
        switch self {
        case .bold:
            UIImage(systemName: "bold")
        case .italic:
            UIImage(systemName: "italic")
        case .underline:
            UIImage(systemName: "underline")
        case .strikeThrough:
            UIImage(systemName: "strikethrough")
        case .unorderedList:
            UIImage(systemName: "list.bullet")
        case .orderedList:
            UIImage(systemName: "list.number")
        case .indent:
            UIImage(systemName: "increase.indent")
        case .unindent:
            UIImage(systemName: "decrease.indent")
        case .inlineCode:
            UIImage(systemName: "chevron.left.forwardslash.chevron.right")
        case .codeBlock:
            UIImage(systemName: "curlybraces")
        case .quote:
            UIImage(systemName: "text.quote")
        case .link:
            UIImage(systemName: "link")
        }
    }
}
