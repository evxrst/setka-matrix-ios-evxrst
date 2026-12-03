//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Compound
import SwiftUI
import UIKit
import WysiwygComposer

struct MessageComposerTextField: View {
    let placeholder: String
    @Binding var text: NSAttributedString
    @Binding var presendCallback: (() -> Void)?
    @Binding var selectedRange: NSRange
    let textTrailingInset: CGFloat
    
    let maxHeight: CGFloat
    let keyHandler: GenericKeyHandler
    let pasteHandler: PasteHandler
    let formatItemsProvider: () -> [FormatItem]
    let onFormatAction: (ComposerAction) -> Void
    
    var body: some View {
        UITextViewWrapper(text: $text,
                          presendCallback: $presendCallback,
                          selectedRange: $selectedRange,
                          textTrailingInset: textTrailingInset,
                          maxHeight: maxHeight,
                          keyHandler: keyHandler,
                          pasteHandler: pasteHandler,
                          formatItemsProvider: formatItemsProvider,
                          onFormatAction: onFormatAction)
            .accessibilityLabel(placeholder)
            .background(placeholderView, alignment: .topLeading)
            .background { keyboardShortcuts }
    }
    
    @ViewBuilder
    private var placeholderView: some View {
        if text.string.isEmpty {
            Text(placeholder)
                .font(Font(UIFont.preferredFont(forTextStyle: .body)))
                .foregroundColor(.compound.textSecondary)
                .accessibilityHidden(true)
        }
    }
    
    private var keyboardShortcuts: some View {
        Button("") {
            keyHandler(.keyboardEscape)
        }
        // Need this to enable escape on the textView and forward the presses
        .keyboardShortcut(.escape, modifiers: [])
    }
}

private struct SetkaComposerInputHostKey: EnvironmentKey {
    static let defaultValue: SetkaComposerInputHost? = nil
}

extension EnvironmentValues {
    var setkaComposerInputHost: SetkaComposerInputHost? {
        get { self[SetkaComposerInputHostKey.self] }
        set { self[SetkaComposerInputHostKey.self] = newValue }
    }
}

/// Hosts the sticker panel as a text view's `inputView`, so UIKit swaps it with the keyboard in place.
final class SetkaComposerInputHost: ObservableObject {
    /// Typed into the search row above the panel. The panel observes this from its own hosting controller.
    @Published var searchQuery = ""
    /// Drives the expand chevron inside the hosted panel without rebuilding it.
    @Published var panelExpanded = false
    /// Extra lift of the composer while the sticker panel is taller than the keyboard.
    @Published var expansionInset: CGFloat = 0
    fileprivate var showsPanel = false
    fileprivate var panelHeight: CGFloat = 340
    var isShowingPanel: Bool {
        showsPanel
    }

    fileprivate var content: AnyView?
    fileprivate var contentGeneration = 0
    fileprivate var revision = 0
    fileprivate var searchIsFocused = false
    fileprivate weak var searchField: UITextField?
    /// Applies a height change immediately. SwiftUI may not refresh the text view for this host.
    fileprivate var layoutHandler: (() -> Void)?

    func show(_ content: AnyView, height: CGFloat) {
        self.content = content
        panelHeight = height
        showsPanel = true
        contentGeneration += 1
        revision += 1
    }

    func hide() {
        guard showsPanel || searchIsFocused else { return }
        showsPanel = false
        searchIsFocused = false
        panelExpanded = false
        expansionInset = 0
        revision += 1
    }

    func updateHeight(_ height: CGFloat) {
        guard abs(panelHeight - height) > 0.5 else { return }
        panelHeight = height
        revision += 1
        let handler = layoutHandler
        DispatchQueue.main.async {
            handler?()
        }
    }

    func setExpanded(_ expanded: Bool, height: CGFloat) {
        let compact = expanded ? panelHeight : height
        expansionInset = max(0, height - compact)
        panelExpanded = expanded
        updateHeight(height)
    }

    func focusSearch(_ focused: Bool) {
        guard searchIsFocused != focused else { return }
        searchIsFocused = focused
        revision += 1
    }

    func registerSearchField(_ field: UITextField) {
        searchField = field
    }
}

private struct UITextViewWrapper: UIViewRepresentable {
    @Environment(\.timelineContext) private var timelineContext
    @Environment(\.setkaComposerInputHost) private var setkaComposerInputHost
    
    @Binding var text: NSAttributedString
    @Binding var presendCallback: (() -> Void)?
    @Binding var selectedRange: NSRange
    let textTrailingInset: CGFloat
    
    let maxHeight: CGFloat
    
    let keyHandler: GenericKeyHandler
    let pasteHandler: PasteHandler
    let formatItemsProvider: () -> [FormatItem]
    let onFormatAction: (ComposerAction) -> Void
    
    private let font = UIFont.preferredFont(forTextStyle: .body)
    
    func makeUIView(context: UIViewRepresentableContext<UITextViewWrapper>) -> UITextView {
        // Need to use TextKit 1 for mentions
        let textView = ElementTextView(timelineContext: timelineContext,
                                       presendCallback: $presendCallback)
        
        textView.delegate = context.coordinator
        textView.elementDelegate = context.coordinator
        textView.textColor = .compound.textPrimary
        textView.isEditable = true
        textView.font = font
        textView.isSelectable = true
        textView.isUserInteractionEnabled = true
        textView.backgroundColor = UIColor.clear
        textView.returnKeyType = .default
        textView.textContainer.lineFragmentPadding = 0.0
        textView.textContainerInset = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: textTrailingInset)
        textView.keyboardType = .default
        
        // AutoCorrection doesn't work properly when running on the Mac
        // https://github.com/element-hq/element-x-ios/issues/1786
        if ProcessInfo.processInfo.isiOSAppOnMac {
            textView.autocorrectionType = .no
        }
        
        textView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        
        return textView
    }
    
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        // Note: Coalescing a width of zero here returns a size for the view with 1 line of text visible.
        let newSize = uiView.sizeThatFits(CGSize(width: proposal.width ?? .zero, height: maxHeight))
        let width = proposal.width ?? newSize.width
        let height = min(maxHeight, newSize.height)
        
        return CGSize(width: width, height: height)
    }
    
    func updateUIView(_ textView: UITextView, context: UIViewRepresentableContext<UITextViewWrapper>) {
        textView.textContainerInset = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: textTrailingInset)
        
        // Prevent the textView from inheriting attributes from mention pills
        textView.typingAttributes = [.font: font,
                                     .foregroundColor: UIColor.compound.textPrimary]
        
        if textView.attributedText != text {
            // Remember the selection if only the attributes have changed.
            let selection = textView.attributedText.string == text.string ? textView.selectedTextRange : nil
            
            // Fixes pill views not loading on the first attempt on iOS 18
            // because the textContainers's superview comes in as nil
            // https://github.com/element-hq/element-x-ios/issues/3369
            _ = textView.layoutManager
            
            textView.attributedText = text
            
            // Re-apply the default font when setting text for e.g. edits.
            textView.font = font
            textView.textColor = .compound.textPrimary
            
            if text.string.isEmpty {
                // text cleared, probably because the written text is sent
                // reload keyboard type. Skip while the sticker panel owns the keyboard slot.
                if textView.isFirstResponder, textView.inputView == nil {
                    textView.keyboardType = .twitter
                    textView.reloadInputViews()
                    textView.keyboardType = .default
                    textView.reloadInputViews()
                }
            } else if let selection {
                // Fixes a bug where pressing Return in the middle of two paragraphs
                // moves the caret back to the bottom of the composer.
                // https://github.com/element-hq/element-x-ios/issues/3104
                textView.selectedTextRange = selection
            } else {
                // Re-setting the selected range is important when inserting pills
                // but we need to not do that when entering edit mode, where the
                // cursor needs to stay at the end of the text
                // https://github.com/element-hq/element-x-ios/issues/3830
                if textView.selectedRange.location != text.length {
                    textView.selectedRange = selectedRange
                }
            }
        }

        context.coordinator.syncStickerPanel(textView, host: setkaComposerInputHost)
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text,
                    selectedRange: $selectedRange,
                    maxHeight: maxHeight,
                    keyHandler: keyHandler,
                    pasteHandler: pasteHandler,
                    formatItemsProvider: formatItemsProvider,
                    onFormatAction: onFormatAction)
    }
    
    final class Coordinator: NSObject, UITextViewDelegate, ElementTextViewDelegate {
        private var text: Binding<NSAttributedString>
        private var selectedRange: Binding<NSRange>
        
        private let maxHeight: CGFloat
        
        private let keyHandler: GenericKeyHandler
        private let pasteHandler: PasteHandler
        private let formatItemsProvider: () -> [FormatItem]
        private let onFormatAction: (ComposerAction) -> Void
        private var panelContainer: SetkaComposerInputContainer?
        private var appliedRevision = -1
        private var appliedContentGeneration = -1
        
        init(text: Binding<NSAttributedString>,
             selectedRange: Binding<NSRange>,
             maxHeight: CGFloat,
             keyHandler: @escaping GenericKeyHandler,
             pasteHandler: @escaping PasteHandler,
             formatItemsProvider: @escaping () -> [FormatItem],
             onFormatAction: @escaping (ComposerAction) -> Void) {
            self.text = text
            self.selectedRange = selectedRange
            self.maxHeight = maxHeight
            self.keyHandler = keyHandler
            self.pasteHandler = pasteHandler
            self.formatItemsProvider = formatItemsProvider
            self.onFormatAction = onFormatAction
        }
        
        func textViewDidChange(_ textView: UITextView) {
            text.wrappedValue = textView.attributedText
        }
        
        func textViewDidReceiveKeyPress(_ textView: UITextView, key: UIKeyboardHIDUsage) {
            keyHandler(key)
        }
        
        func textViewDidReceiveShiftEnterKeyPress(_ textView: UITextView) {
            textView.insertText("\n")
        }
        
        func textView(_ textView: UITextView, didReceivePasteWith providers: [NSItemProvider]) {
            pasteHandler(providers)
        }
        
        func textViewDidChangeSelection(_ textView: UITextView) {
            DispatchQueue.main.async {
                if self.selectedRange.wrappedValue != textView.selectedRange {
                    self.selectedRange.wrappedValue = textView.selectedRange
                }
            }
        }
        
        func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
            ComposerFormattingMenuBuilder.buildMenu(formatItems: formatItemsProvider(),
                                                    suggestedActions: suggestedActions) { [onFormatAction] action in
                onFormatAction(action)
            }
        }

        func syncStickerPanel(_ textView: UITextView, host: SetkaComposerInputHost?) {
            guard let host else { return }
            if !host.showsPanel {
                detachPanel(from: textView, host: host)
                return
            }
            var container = panelContainer ?? SetkaComposerInputContainer(height: host.panelHeight)
            let isNewContent = appliedContentGeneration != host.contentGeneration
            if isNewContent, let content = host.content {
                container.setRoot(content)
                appliedContentGeneration = host.contentGeneration
            }
            let previousHeight = container.contentHeight
            let heightChanged = abs(previousHeight - host.panelHeight) > 0.5
            if heightChanged {
                container.animateHeight(from: previousHeight, to: host.panelHeight)
            }
            panelContainer = container
            host.layoutHandler = { [weak self, weak textView, weak host] in
                guard let self, let textView, let host else { return }
                self.syncStickerPanel(textView, host: host)
            }

            if host.searchIsFocused, let searchField = host.searchField {
                movePanel(container, to: searchField, from: textView, host: host, heightChanged: heightChanged)
                return
            }

            if searchFieldHasPanel(host) {
                host.searchField?.inputView = nil
            }
            install(container, onTextView: textView, host: host, heightChanged: heightChanged, revealContent: isNewContent)
        }

        private func detachPanel(from textView: UITextView, host: SetkaComposerInputHost) {
            guard appliedRevision != host.revision || textView.inputView != nil || host.searchField?.inputView != nil else { return }
            let composerWasResponder = textView.isFirstResponder
            let searchWasResponder = host.searchField?.isFirstResponder ?? false
            // Telegram slides the sticker panel down while the text keyboard comes back up.
            let departingPanel = panelContainer?.telegramSlideOutSnapshot(in: textView.window)
            textView.inputView = nil
            host.searchField?.inputView = nil
            panelContainer = nil
            appliedRevision = host.revision
            appliedContentGeneration = -1
            if composerWasResponder {
                textView.reloadInputViews()
            } else if searchWasResponder {
                host.searchField?.reloadInputViews()
            }
            departingPanel?()
        }

        private func movePanel(_ container: SetkaComposerInputContainer,
                               to searchField: UITextField,
                               from textView: UITextView,
                               host: SetkaComposerInputHost,
                               heightChanged: Bool) {
            if textView.inputView != nil {
                textView.inputView = nil
            }
            install(container, onTextField: searchField, host: host, heightChanged: heightChanged, revealContent: false)
        }

        private func searchFieldHasPanel(_ host: SetkaComposerInputHost) -> Bool {
            host.searchField?.inputView != nil
        }

        private func install(_ container: SetkaComposerInputContainer,
                             onTextView textView: UITextView,
                             host: SetkaComposerInputHost,
                             heightChanged: Bool,
                             revealContent: Bool) {
            install(container,
                    host: host,
                    heightChanged: heightChanged,
                    revealContent: revealContent,
                    currentInputView: textView.inputView,
                    hasWindow: textView.window != nil,
                    isFirstResponder: textView.isFirstResponder,
                    setInputView: { textView.inputView = $0 },
                    becomeFirstResponder: { textView.becomeFirstResponder() },
                    reloadInputViews: { textView.reloadInputViews() })
        }

        private func install(_ container: SetkaComposerInputContainer,
                             onTextField textField: UITextField,
                             host: SetkaComposerInputHost,
                             heightChanged: Bool,
                             revealContent: Bool) {
            install(container,
                    host: host,
                    heightChanged: heightChanged,
                    revealContent: revealContent,
                    currentInputView: textField.inputView,
                    hasWindow: textField.window != nil,
                    isFirstResponder: textField.isFirstResponder,
                    setInputView: { textField.inputView = $0 },
                    becomeFirstResponder: { textField.becomeFirstResponder() },
                    reloadInputViews: { textField.reloadInputViews() })
        }

        private func install(_ container: SetkaComposerInputContainer,
                             host: SetkaComposerInputHost,
                             heightChanged: Bool,
                             revealContent: Bool,
                             currentInputView: UIView?,
                             hasWindow: Bool,
                             isFirstResponder: Bool,
                             setInputView: (UIView?) -> Void,
                             becomeFirstResponder: () -> Bool,
                             reloadInputViews: () -> Void) {
            let viewChanged = currentInputView !== container
            // The same input view keeps its old keyboard height until it is detached.
            if viewChanged {
                setInputView(container)
            } else if heightChanged {
                setInputView(nil)
                setInputView(container)
            }
            let revisionChanged = appliedRevision != host.revision
            // Reloading on a height change snaps a second keyboard into place and rebuilds the panel.
            let needsReload = viewChanged || (revisionChanged && !heightChanged)
            appliedRevision = host.revision
            guard hasWindow else { return }
            if revealContent {
                let travel = max(container.contentHeight, 1)
                container.transform = CGAffineTransform(translationX: 0, y: travel)
            }
            if !isFirstResponder {
                // Only grab focus when the panel was just requested. A later update must not
                // reopen it after the user dismissed the keyboard.
                if revisionChanged || viewChanged {
                    _ = becomeFirstResponder()
                }
            } else if needsReload {
                reloadInputViews()
            }
            guard revealContent else { return }
            // Same motion as Telegram: the panel starts below the keyboard slot and springs up into it.
            UIView.animate(withDuration: 0.4,
                           delay: 0,
                           usingSpringWithDamping: 0.86,
                           initialSpringVelocity: 0.55,
                           options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseInOut]) {
                container.transform = .identity
            }
        }
    }
}

private protocol ElementTextViewDelegate: AnyObject {
    func textViewDidReceiveShiftEnterKeyPress(_ textView: UITextView)
    func textViewDidReceiveKeyPress(_ textView: UITextView, key: UIKeyboardHIDUsage)
    func textView(_ textView: UITextView, didReceivePasteWith providers: [NSItemProvider])
}

private class ElementTextView: UITextView, PillAttachmentViewProviderDelegate {
    private(set) var timelineContext: TimelineViewModel.Context?
    private var presendCallback: Binding<(() -> Void)?>
    private var pillViews = NSHashTable<UIView>.weakObjects()
    
    weak var elementDelegate: ElementTextViewDelegate?
    
    init(timelineContext: TimelineViewModel.Context?,
         presendCallback: Binding<(() -> Void)?>) {
        self.timelineContext = timelineContext
        self.presendCallback = presendCallback
        
        super.init(frame: .zero, textContainer: nil)
        
        // Avoid `Publishing changes from within view update` warnings
        DispatchQueue.main.async {
            presendCallback.wrappedValue = { [weak self] in
                self?.acceptCurrentSuggestion()
            }
        }
    }
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }
    
    override var keyCommands: [UIKeyCommand]? {
        [UIKeyCommand(input: "\r", modifierFlags: .shift, action: #selector(shiftEnterKeyPressed)),
         UIKeyCommand(input: "\r", modifierFlags: [], action: #selector(enterKeyPressed))]
    }
    
    @objc func shiftEnterKeyPressed(sender: UIKeyCommand) {
        elementDelegate?.textViewDidReceiveShiftEnterKeyPress(self)
    }
    
    @objc func enterKeyPressed(sender: UIKeyCommand) {
        elementDelegate?.textViewDidReceiveKeyPress(self, key: .keyboardReturnOrEnter)
    }
    
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard let key = presses.first?.key else {
            super.pressesBegan(presses, with: event)
            return
        }
        
        if key.keyCode == .keyboardUpArrow, selectedRange.location == 0 {
            elementDelegate?.textViewDidReceiveKeyPress(self, key: key.keyCode)
            return
        }
        
        if key.keyCode == .keyboardEscape {
            elementDelegate?.textViewDidReceiveKeyPress(self, key: key.keyCode)
            return
        }
        
        super.pressesBegan(presses, with: event)
    }
    
    // Pasting support
    
    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if super.canPerformAction(action, withSender: sender) {
            return true
        }
        
        guard action == #selector(paste(_:)) else {
            return false
        }
        
        return UIPasteboard.general.itemProviders.filter { !$0.isSupportedForPasteOrDrop }.isEmpty
    }
    
    override func paste(_ sender: Any?) {
        let providers = UIPasteboard.general.itemProviders
        
        // Use the default behavior if there are any unsupported providers
        guard providers.filter({ !$0.isSupportedForPasteOrDrop }).isEmpty else {
            super.paste(sender)
            return
        }
        
        elementDelegate?.textView(self, didReceivePasteWith: providers)
    }
    
    // MARK: PillAttachmentViewProviderDelegate
    
    func invalidateTextAttachmentsDisplay() {
        attributedText.enumerateAttribute(.attachment,
                                          in: NSRange(location: 0, length: attributedText.length),
                                          options: []) { value, range, _ in
            guard value != nil else {
                return
            }
            self.layoutManager.invalidateDisplay(forCharacterRange: range)
        }
    }
    
    func registerPillView(_ pillView: UIView) {
        pillViews.add(pillView)
    }
    
    func flushPills() {
        for view in pillViews.allObjects {
            view.alpha = 0.0
            view.removeFromSuperview()
        }
        pillViews.removeAllObjects()
    }
    
    // MARK: - Private
    
    private func acceptCurrentSuggestion() {
        guard isFirstResponder else {
            return
        }
        
        inputDelegate?.selectionWillChange(self)
        inputDelegate?.selectionDidChange(self)
    }
}

/// Keeps the sticker panel stretched to the keyboard frame. The default hosting controller
/// otherwise reports its compact SwiftUI height and leaves an empty band under the tabs.
private final class StickerPanelHostingController: UIHostingController<AnyView> {
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard let superview = view.superview else { return }
        let target = CGRect(origin: .zero, size: superview.bounds.size)
        guard view.frame != target else { return }
        view.frame = target
    }
}

/// Keyboard-sized container. `allowsSelfSizing` makes UIKit use this height for the input view slot.
private final class SetkaComposerInputContainer: UIInputView {
    private let hostController: StickerPanelHostingController
    private(set) var contentHeight: CGFloat

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: contentHeight)
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: size.width, height: contentHeight)
    }

    convenience init(height: CGFloat) {
        let hostController = StickerPanelHostingController(rootView: AnyView(EmptyView()))
        // The sticker grid's ideal height must not resize the keyboard slot.
        hostController.sizingOptions = []
        hostController.safeAreaRegions = []
        self.init(height: height, hostController: hostController)
    }

    private init(height: CGFloat, hostController: StickerPanelHostingController) {
        contentHeight = height
        self.hostController = hostController
        super.init(frame: CGRect(x: 0, y: 0, width: 0, height: height), inputViewStyle: .keyboard)
        allowsSelfSizing = true
        autoresizingMask = [.flexibleWidth]
        clipsToBounds = true
        backgroundColor = .systemBackground
        hostController.view.backgroundColor = .systemBackground
        hostController.view.removeFromSuperview()
        hostController.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        hostController.view.frame = bounds
        addSubview(hostController.view)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }

    func setRoot(_ view: AnyView) {
        hostController.rootView = view
    }

    /// Snapshot placed over the keyboard so the panel can slide down after `inputView` is cleared.
    func telegramSlideOutSnapshot(in window: UIWindow?) -> (() -> Void)? {
        guard let window, let snapshot = snapshotView(afterScreenUpdates: false) else { return nil }
        let frame = convert(bounds, to: window)
        guard frame.height > 1 else { return nil }
        snapshot.frame = frame
        window.addSubview(snapshot)
        return {
            UIView.animate(withDuration: 0.32,
                           delay: 0,
                           options: [.curveEaseIn, .beginFromCurrentState, .allowUserInteraction]) {
                snapshot.frame.origin.y += frame.height
            } completion: { _ in
                snapshot.removeFromSuperview()
            }
        }
    }

    func setHeight(_ height: CGFloat) {
        guard abs(contentHeight - height) > 0.5 else { return }
        contentHeight = height
        frame.size.height = height
        bounds.size.height = height
        invalidateIntrinsicContentSize()
    }

    /// Grows the existing keyboard in place. A new input view would reload the panel and skip the animation.
    func animateHeight(from oldHeight: CGFloat, to newHeight: CGFloat) {
        guard abs(newHeight - oldHeight) > 0.5 else { return }
        contentHeight = newHeight
        invalidateIntrinsicContentSize()
        let host = keyboardHostView()
        UIView.animate(withDuration: 0.4,
                       delay: 0,
                       usingSpringWithDamping: 0.86,
                       initialSpringVelocity: 0.35,
                       options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseInOut]) {
            self.pin(to: host, height: newHeight)
        }
    }

    private var isApplyingPin = false

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !isApplyingPin else { return }
        isApplyingPin = true
        pin(to: keyboardHostView(), height: contentHeight)
        // The hosted SwiftUI view otherwise keeps its compact height and leaves a black band under the tabs.
        hostController.view.frame = bounds
        isApplyingPin = false
    }

    /// The keyboard host stayed short, so the sticker view sat on the bottom and left a gap under the search row.
    private func keyboardHostView() -> UIView? {
        var view = superview
        var best: UIView?
        let screenHeight = UIScreen.main.bounds.height
        while let current = view {
            let frame = current.convert(current.bounds, to: nil)
            let height = frame.height
            if height > 160, height < screenHeight * 0.92, frame.maxY > screenHeight - 24 {
                if best == nil || height < (best?.bounds.height ?? .greatestFiniteMagnitude) {
                    best = current
                }
            }
            view = current.superview
        }
        return best
    }

    private func pin(to host: UIView?, height: CGFloat) {
        guard let host else {
            frame.size.height = height
            return
        }
        // Ignore the small search-row difference. Only the expand/collapse delta should move the host.
        if abs(height - host.bounds.height) > 60 {
            let bottom = host.frame.maxY
            host.frame.size.height = height
            host.frame.origin.y = bottom - height
        }
        guard abs(host.frame.height - height) < 30 else { return }
        let filled = CGRect(x: 0, y: 0, width: host.bounds.width, height: height)
        if frame != filled {
            frame = filled
        }
    }
}

struct MessageComposerTextField_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        VStack(spacing: 16) {
            PreviewWrapper(text: "123")
            PreviewWrapper(text: "")
            PreviewWrapper(text: "A really long message that will wrap to multiple lines on a phone in portrait.")
        }
    }
    
    struct PreviewWrapper: View {
        @State var text: NSAttributedString
        
        init(text: String) {
            self.text = .init(string: text, attributes: [.font: UIFont.preferredFont(forTextStyle: .body),
                                                         .foregroundColor: UIColor.compound.textPrimary])
        }
        
        var body: some View {
            MessageComposerTextField(placeholder: "Placeholder",
                                     text: $text,
                                     presendCallback: .constant(nil),
                                     selectedRange: .constant(NSRange(location: 0, length: 0)),
                                     textTrailingInset: 0,
                                     maxHeight: 300,
                                     keyHandler: { _ in },
                                     pasteHandler: { _ in },
                                     formatItemsProvider: { [] },
                                     onFormatAction: { _ in })
        }
    }
}
