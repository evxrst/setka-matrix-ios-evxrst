//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI
import UIKit

/// A confirmed link tap: destination + the link’s on-screen rect (global coordinates).
struct SetkaFeedLinkActivation: Equatable {
    let url: URL
    let anchorGlobal: CGRect
}

/// Renders feed post body/caption with inline markdown (links, bold, italic).
/// Link taps publish a `SetkaFeedLinkActivation` for a Telegram-style confirm chip.
struct SetkaFeedFormattedBodyText: View {
    enum Style {
        /// White caption over media.
        case caption
        /// Bubble on the tinted text-post background.
        case bubble
        /// Card list body (compound primary).
        case list
    }

    let text: String
    var style: Style = .caption
    var lineLimit: Int?
    @Binding var pendingLink: SetkaFeedLinkActivation?

    init(text: String,
         style: Style = .caption,
         lineLimit: Int? = nil,
         pendingLink: Binding<SetkaFeedLinkActivation?>) {
        self.text = text
        self.style = style
        self.lineLimit = lineLimit
        _pendingLink = pendingLink
    }

    /// Convenience for call sites that still pass `pendingURL` naming.
    init(text: String,
         style: Style = .caption,
         lineLimit: Int? = nil,
         pendingURL: Binding<SetkaFeedLinkActivation?>) {
        self.init(text: text, style: style, lineLimit: lineLimit, pendingLink: pendingURL)
    }

    var body: some View {
        SetkaFeedLinkAwareText(attributedString: SetkaFeedBodyFormatting.attributedString(from: text),
                               textColor: uiTextColor,
                               linkColor: uiLinkColor,
                               font: uiFont,
                               lineLimit: lineLimit) { url, anchorGlobal in
            pendingLink = SetkaFeedLinkActivation(url: url, anchorGlobal: anchorGlobal)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: text) { _, _ in
            pendingLink = nil
        }
    }

    private var uiFont: UIFont {
        switch style {
        case .caption, .list:
            UIFont.preferredFont(forTextStyle: .subheadline)
        case .bubble:
            UIFont.preferredFont(forTextStyle: .body)
        }
    }

    private var uiTextColor: UIColor {
        switch style {
        case .caption:
            UIColor.white.withAlphaComponent(0.92)
        case .bubble, .list:
            UIColor.compound.textPrimary
        }
    }

    private var uiLinkColor: UIColor {
        switch style {
        case .caption:
            UIColor(red: 0.55, green: 0.78, blue: 1.0, alpha: 1)
        case .bubble, .list:
            UIColor(Color.compound.textLinkExternal)
        }
    }
}

// MARK: - Self-contained (list cards)

/// Formatted body with its own Open-link chip (for non-clipped layouts).
struct SetkaFeedFormattedBodyWithLinkPopup: View {
    let text: String
    var style: SetkaFeedFormattedBodyText.Style = .list
    var lineLimit: Int?

    @Environment(\.openURL) private var openURL
    @State private var pendingLink: SetkaFeedLinkActivation?

    var body: some View {
        SetkaFeedFormattedBodyText(text: text, style: style, lineLimit: lineLimit, pendingLink: $pendingLink)
            .overlay {
                if let pendingLink {
                    GeometryReader { geo in
                        let container = geo.frame(in: .global)
                        ZStack {
                            Color.clear
                                .contentShape(Rectangle())
                                .onTapGesture { self.pendingLink = nil }

                            SetkaFeedLinkOpenPopup(url: pendingLink.url,
                                                   anchorGlobal: pendingLink.anchorGlobal,
                                                   containerGlobal: container) {
                                openURL(pendingLink.url)
                                self.pendingLink = nil
                            }
                        }
                    }
                }
            }
            .animation(.easeOut(duration: 0.15), value: pendingLink?.url)
    }
}

// MARK: - Popup (Telegram-style)

struct SetkaFeedLinkOpenPopup: View {
    let url: URL
    let anchorGlobal: CGRect
    let containerGlobal: CGRect
    let onOpen: () -> Void

    private let bubbleMaxWidth: CGFloat = 280
    private let horizontalInset: CGFloat = 12
    private let verticalGap: CGFloat = 6
    private let arrowSize = CGSize(width: 16, height: 8)
    private let estimatedBubbleHeight: CGFloat = 54

    private var fillColor: Color { Color(red: 0.22, green: 0.22, blue: 0.23).opacity(0.94) }

    var body: some View {
        let layout = layoutMetrics()

        Button(action: onOpen) {
            VStack(spacing: 0) {
                if !layout.placeAbove {
                    arrow(pointingUp: true)
                        .offset(x: layout.arrowOffsetX)
                }

                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(UntranslatedL10n.screenHomeFeedOpenLink)
                            .font(.compound.bodyMDSemibold)
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                        Text(url.absoluteString)
                            .font(.compound.bodyXS)
                            .foregroundStyle(Color.white.opacity(0.55))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.85))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(width: layout.bubbleWidth, alignment: .leading)
                .background(fillColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                if layout.placeAbove {
                    arrow(pointingUp: false)
                        .offset(x: layout.arrowOffsetX)
                }
            }
            .shadow(color: .black.opacity(0.35), radius: 10, y: 3)
        }
        .buttonStyle(.plain)
        .position(x: layout.centerX, y: layout.centerY)
        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: layout.placeAbove ? .bottom : .top)))
    }

    private func arrow(pointingUp: Bool) -> some View {
        SetkaFeedPopupArrow()
            .fill(fillColor)
            .frame(width: arrowSize.width, height: arrowSize.height)
            .rotationEffect(.degrees(pointingUp ? 180 : 0))
    }

    private func layoutMetrics() -> SetkaFeedLinkPopupLayout {
        let localAnchor = CGRect(x: anchorGlobal.minX - containerGlobal.minX,
                                 y: anchorGlobal.minY - containerGlobal.minY,
                                 width: max(anchorGlobal.width, 8),
                                 height: max(anchorGlobal.height, 8))

        let availableWidth = max(containerGlobal.width - horizontalInset * 2, 120)
        let bubbleWidth = min(bubbleMaxWidth, availableWidth)
        let totalHeight = estimatedBubbleHeight + arrowSize.height + verticalGap

        let placeAbove = localAnchor.minY - totalHeight >= horizontalInset

        var centerX = localAnchor.midX
        let minCenterX = horizontalInset + bubbleWidth / 2
        let maxCenterX = containerGlobal.width - horizontalInset - bubbleWidth / 2
        centerX = min(max(centerX, minCenterX), max(minCenterX, maxCenterX))

        let arrowOffsetX = localAnchor.midX - centerX

        let centerY: CGFloat
        if placeAbove {
            centerY = localAnchor.minY - verticalGap - (estimatedBubbleHeight + arrowSize.height) / 2
        } else {
            centerY = localAnchor.maxY + verticalGap + (estimatedBubbleHeight + arrowSize.height) / 2
        }

        return SetkaFeedLinkPopupLayout(placeAbove: placeAbove,
                                        bubbleWidth: bubbleWidth,
                                        centerX: centerX,
                                        centerY: centerY,
                                        arrowOffsetX: arrowOffsetX)
    }
}

private struct SetkaFeedLinkPopupLayout {
    let placeAbove: Bool
    let bubbleWidth: CGFloat
    let centerX: CGFloat
    let centerY: CGFloat
    let arrowOffsetX: CGFloat
}

private struct SetkaFeedPopupArrow: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}

// MARK: - Link-aware text (exact link rect)

private struct SetkaFeedLinkAwareText: UIViewRepresentable {
    let attributedString: AttributedString
    let textColor: UIColor
    let linkColor: UIColor
    let font: UIFont
    let lineLimit: Int?
    let onActivate: (URL, CGRect) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onActivate: onActivate)
    }

    func makeUIView(context: Context) -> SetkaFeedLinkUITextView {
        let textView = SetkaFeedLinkUITextView()
        textView.backgroundColor = .clear
        textView.isEditable = false
        textView.isSelectable = true
        textView.isScrollEnabled = false
        textView.isUserInteractionEnabled = true
        textView.dataDetectorTypes = []
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.delegate = context.coordinator
        textView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        textView.setContentHuggingPriority(.required, for: .vertical)
        apply(to: textView)
        return textView
    }

    func updateUIView(_ textView: SetkaFeedLinkUITextView, context: Context) {
        context.coordinator.onActivate = onActivate
        apply(to: textView)
        textView.invalidateIntrinsicContentSize()
    }

    private func apply(to textView: SetkaFeedLinkUITextView) {
        textView.linkTextAttributes = [
            NSAttributedString.Key.foregroundColor: linkColor,
            NSAttributedString.Key.underlineStyle: NSUnderlineStyle.single.rawValue
        ]
        if let lineLimit {
            textView.textContainer.maximumNumberOfLines = lineLimit
            textView.textContainer.lineBreakMode = .byTruncatingTail
        } else {
            textView.textContainer.maximumNumberOfLines = 0
            textView.textContainer.lineBreakMode = .byWordWrapping
        }

        let ns = NSMutableAttributedString(attributedString: NSAttributedString(attributedString))
        let full = NSRange(location: 0, length: ns.length)
        ns.addAttribute(NSAttributedString.Key.font, value: font, range: full)
        ns.addAttribute(NSAttributedString.Key.foregroundColor, value: textColor, range: full)
        // Re-apply link colors after base foreground.
        ns.enumerateAttribute(NSAttributedString.Key.link, in: full) { value, range, _ in
            guard value != nil else { return }
            ns.addAttribute(NSAttributedString.Key.foregroundColor, value: linkColor, range: range)
            ns.addAttribute(NSAttributedString.Key.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: range)
        }
        textView.attributedText = ns
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var onActivate: (URL, CGRect) -> Void

        init(onActivate: @escaping (URL, CGRect) -> Void) {
            self.onActivate = onActivate
        }

        func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction) -> UIAction? {
            guard case let .link(url) = textItem.content else { return nil }
            return UIAction { [weak self] _ in
                let rect = Self.globalRect(for: url, in: textView)
                self?.onActivate(url, rect)
            }
        }

        private static func globalRect(for url: URL, in textView: UITextView) -> CGRect {
            let attributed = textView.attributedText ?? NSAttributedString()
            let full = NSRange(location: 0, length: attributed.length)
            var foundRange = NSRange(location: NSNotFound, length: 0)
            attributed.enumerateAttribute(.link, in: full) { value, range, stop in
                let match: URL? = (value as? URL) ?? (value as? String).flatMap(URL.init(string:))
                guard match == url else { return }
                foundRange = range
                stop.pointee = true
            }
            guard foundRange.location != NSNotFound,
                  let start = textView.position(from: textView.beginningOfDocument, offset: foundRange.location),
                  let end = textView.position(from: start, offset: foundRange.length),
                  let textRange = textView.textRange(from: start, to: end) else {
                return textView.convert(textView.bounds, to: nil)
            }
            let local = textView.firstRect(for: textRange)
            let converted = textView.convert(local, to: nil)
            if converted.width > 1, converted.height > 1 {
                return converted
            }
            let caret = textView.caretRect(for: start)
            return textView.convert(caret, to: nil)
        }
    }
}

/// Non-scrolling text view that reports intrinsic height for SwiftUI layout.
private final class SetkaFeedLinkUITextView: UITextView {
    override var canBecomeFirstResponder: Bool { false }

    override var intrinsicContentSize: CGSize {
        let width = bounds.width > 0 ? bounds.width : UIScreen.main.bounds.width
        let size = sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: UIView.noIntrinsicMetric, height: ceil(size.height))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        invalidateIntrinsicContentSize()
    }
}

// MARK: - Formatting

enum SetkaFeedBodyFormatting {
    /// Parses Matrix-style plain bodies (`[label](url)`, `[label](<url>)`, bare URLs, bold/italic).
    static func attributedString(from plain: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        if let markdown = try? AttributedString(markdown: plain, options: options) {
            return markdown
        }
        return AttributedString(plain)
    }
}
