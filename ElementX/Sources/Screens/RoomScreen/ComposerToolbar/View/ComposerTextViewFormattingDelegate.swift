//
// Copyright 2025 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import UIKit
import WysiwygComposer

/// Forwards `UITextViewDelegate` calls to the original delegate while injecting formatting actions into the edit menu.
@MainActor
final class ComposerTextViewFormattingDelegate: NSObject, UITextViewDelegate {
    private weak var textView: UITextView?
    private weak var originalDelegate: UITextViewDelegate?
    private let formatItemsProvider: () -> [FormatItem]
    private let onFormatAction: (ComposerAction) -> Void
    
    init(formatItemsProvider: @escaping () -> [FormatItem],
         onFormatAction: @escaping (ComposerAction) -> Void) {
        self.formatItemsProvider = formatItemsProvider
        self.onFormatAction = onFormatAction
    }
    
    func install(on textView: UITextView) {
        self.textView = textView
        originalDelegate = textView.delegate
        textView.delegate = self
    }
    
    func uninstall() {
        guard let textView else { return }
        if textView.delegate === self {
            textView.delegate = originalDelegate
        }
        self.textView = nil
        originalDelegate = nil
    }
    
    func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
        ComposerFormattingMenuBuilder.buildMenu(formatItems: formatItemsProvider(),
                                                suggestedActions: suggestedActions,
                                                onFormatAction: onFormatAction)
    }
    
    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        originalDelegate?.textView?(textView, shouldChangeTextIn: range, replacementText: text) ?? true
    }
    
    func textViewDidChange(_ textView: UITextView) {
        originalDelegate?.textViewDidChange?(textView)
    }
    
    func textViewDidChangeSelection(_ textView: UITextView) {
        originalDelegate?.textViewDidChangeSelection?(textView)
    }
    
    func textView(_ textView: UITextView, shouldInteractWith URL: URL, in characterRange: NSRange, interaction: UITextItemInteraction) -> Bool {
        originalDelegate?.textView?(textView, shouldInteractWith: URL, in: characterRange, interaction: interaction) ?? true
    }
}
