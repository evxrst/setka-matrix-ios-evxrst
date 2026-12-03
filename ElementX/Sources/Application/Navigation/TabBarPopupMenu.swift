//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI
import UIKit

struct TabBarMenuItem: Identifiable {
    let id = UUID()
    let title: String
    let systemImage: String
    var isSelected = false
    var isDestructive = false
    let action: () -> Void
}

struct TabBarMenuSection: Identifiable {
    let id = UUID()
    let items: [TabBarMenuItem]
}

struct PresentedTabBarMenu: Identifiable {
    let id = UUID()
    /// Frame of the pressed tab item in window coordinates.
    let anchor: CGRect
    let sections: [TabBarMenuSection]
}

// MARK: - Long press

/// Detects long presses on tab bar items. Runs alongside the bar's own gestures, so taps and
/// the iOS 26 press-and-drag selection keep working.
@MainActor
final class TabBarLongPressController: NSObject, UIGestureRecognizerDelegate {
    private weak var tabBar: UITabBar?
    private var titles: () -> [String] = { [] }
    private var onLongPress: (Int, CGRect) -> Bool = { _, _ in false }

    func install(on tabBar: UITabBar, titles: @escaping () -> [String], onLongPress: @escaping (Int, CGRect) -> Bool) {
        self.titles = titles
        self.onLongPress = onLongPress
        guard self.tabBar !== tabBar else { return }
        self.tabBar = tabBar

        let recognizer = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        recognizer.minimumPressDuration = 0.4
        recognizer.delegate = self
        tabBar.addGestureRecognizer(recognizer)
    }

    @objc private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began, let tabBar, let window = tabBar.window else { return }
        let location = recognizer.location(in: window)
        guard let (index, frame) = item(at: location, in: tabBar, window: window) else { return }
        if onLongPress(index, frame) {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }

    /// Tab buttons are private UIKit classes that differ between iOS versions, but each one exposes
    /// its tab title as the accessibility label, so match on that instead.
    private func item(at location: CGPoint, in tabBar: UITabBar, window: UIWindow) -> (Int, CGRect)? {
        let titles = titles()
        var frames: [Int: CGRect] = [:]

        func visit(_ view: UIView) {
            for subview in view.subviews where !subview.isHidden && subview.alpha > 0.01 {
                if let label = subview.accessibilityLabel,
                   let index = titles.firstIndex(where: { label.hasPrefix($0) }),
                   frames[index] == nil {
                    frames[index] = subview.convert(subview.bounds, to: window)
                } else {
                    visit(subview)
                }
            }
        }
        visit(tabBar)

        // iOS 26 tab buttons often have no accessibility label that matches the title.
        // Fall back to equal columns of the bar itself so a long press still hits a tab.
        if frames.count < titles.count {
            let barFrame = tabBar.convert(tabBar.bounds, to: window)
            let width = barFrame.width / CGFloat(titles.count)
            frames = Dictionary(uniqueKeysWithValues: titles.indices.map { index in
                (index, CGRect(x: barFrame.minX + CGFloat(index) * width,
                               y: barFrame.minY,
                               width: width,
                               height: barFrame.height))
            })
        }

        if let match = frames.first(where: { $0.value.insetBy(dx: -4, dy: -8).contains(location) }) {
            return (match.key, match.value)
        }
        return frames.min { abs($0.value.midX - location.x) < abs($1.value.midX - location.x) }
            .map { ($0.key, $0.value) }
    }
}

// MARK: - Popup

/// Telegram-style menu rising from the pressed tab item.
struct TabBarPopupMenu: View {
    let menu: PresentedTabBarMenu
    let onDismiss: () -> Void

    private let menuWidth: CGFloat = 250
    private let screenMargin: CGFloat = 12

    var body: some View {
        GeometryReader { geometry in
            let origin = geometry.frame(in: .global).origin
            let anchor = menu.anchor.offsetBy(dx: -origin.x, dy: -origin.y)
            let centerX = min(max(anchor.midX, menuWidth / 2 + screenMargin), geometry.size.width - menuWidth / 2 - screenMargin)

            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.16)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onDismiss)
                    .transition(.opacity)

                menuCard
                    .frame(width: menuWidth)
                    .fixedSize(horizontal: false, vertical: true)
                    .alignmentGuide(.leading) { _ in -(centerX - menuWidth / 2) }
                    .alignmentGuide(.top) { dimensions in -(anchor.minY - 10 - dimensions.height) }
                    .transition(.scale(scale: 0.6, anchor: anchorUnitPoint(centerX: centerX, anchorX: anchor.midX)).combined(with: .opacity))
            }
        }
        .ignoresSafeArea()
    }

    private var menuCard: some View {
        VStack(spacing: 0) {
            ForEach(Array(menu.sections.enumerated()), id: \.element.id) { index, section in
                if index > 0 {
                    Rectangle()
                        .fill(Color.compound.bgSubtleSecondary)
                        .frame(height: 8)
                }
                ForEach(section.items) { item in
                    row(item, isLast: item.id == section.items.last?.id)
                }
            }
        }
        .background { cardBackground }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 24, x: 0, y: 8)
    }

    private func row(_ item: TabBarMenuItem, isLast: Bool) -> some View {
        Button {
            onDismiss()
            item.action()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "checkmark")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 16)
                    .opacity(item.isSelected ? 1 : 0)
                Text(item.title)
                    .font(.compound.bodyLG)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Image(systemName: item.systemImage)
                    .font(.system(size: 17))
                    .frame(width: 24)
            }
            .foregroundStyle(item.isDestructive ? Color.compound.textCriticalPrimary : Color.compound.textPrimary)
            .padding(.horizontal, 14)
            .frame(height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(TabBarPopupMenuRowStyle())
        .overlay(alignment: .bottom) {
            if !isLast {
                Rectangle()
                    .fill(Color.compound.separatorPrimary)
                    .frame(height: 1 / UIScreen.main.scale)
            }
        }
    }

    @ViewBuilder
    private var cardBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        if #available(iOS 26, *), !ProcessInfo.isRunningUnitTests {
            shape.fill(.clear).glassEffect(.regular, in: shape)
        } else {
            shape.fill(.regularMaterial)
        }
    }

    private func anchorUnitPoint(centerX: CGFloat, anchorX: CGFloat) -> UnitPoint {
        let x = 0.5 + (anchorX - centerX) / menuWidth
        return UnitPoint(x: min(max(x, 0), 1), y: 1)
    }
}

private struct TabBarPopupMenuRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.compound.bgSubtleSecondary.opacity(0.8) : Color.clear)
    }
}
