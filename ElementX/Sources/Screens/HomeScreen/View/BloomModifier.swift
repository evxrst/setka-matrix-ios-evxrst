//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import Foundation
import SwiftUI
import SwiftUIIntrospect
import UIKit

extension View {
    /// Adds a bloom behind the navigation bar.
    /// - Parameter hasSearchBar: Whether or not the navigation bar contains a search bar (so that
    /// the bloom can be sized appropriately).
    func toolbarBloom(hasSearchBar: Bool) -> some View {
        modifier(ToolbarBloomModifier(hasSearchBar: hasSearchBar))
    }

    /// Accent bloom + transparent nav bar chrome used across Setka screens.
    func setkaStandardScreenChrome(hasSearchBar: Bool = false) -> some View {
        toolbarBloom(hasSearchBar: hasSearchBar)
            .homeNavigationBarWithoutScrollBlur()
    }

    /// Native iOS 26 scroll-edge fade for the chats list (Messages-style). Pre-iOS 26 keeps a transparent nav bar.
    @ViewBuilder
    func homeRoomListScrollChrome() -> some View {
        if #available(iOS 26, *) {
            scrollClipDisabled()
                .scrollEdgeEffectStyle(.soft, for: .vertical)
                .modifier(HomeRoomListScrollEdgeModifier())
        } else {
            self
        }
    }

    @ViewBuilder
    func homeScreenScrollEdgeChrome() -> some View {
        if #available(iOS 26, *) {
            // Let liquid glass own nav/search scroll-edge fade — hiding the bar blocks it.
            toolbarBackground(.automatic, for: .navigationBar)
                .toolbarBackgroundVisibility(.automatic, for: .navigationBar)
                .scrollEdgeEffectStyle(.soft, for: .vertical)
        } else {
            homeNavigationBarWithoutScrollBlur()
        }
    }

    /// Keeps the filter page TabView's horizontal scroll view from stealing nav scroll-edge binding.
    @ViewBuilder
    func homeFilterTabViewScrollEdgeIsolation() -> some View {
        if #available(iOS 26, *) {
            background(HomeFilterPageTabViewConfigurator())
        } else {
            self
        }
    }
    
    /// Keeps the navigation bar transparent so the system material never snaps on while scrolling.
    /// No-op on iOS 26 where liquid glass owns the bar.
    @ViewBuilder
    func homeNavigationBarWithoutScrollBlur() -> some View {
        if #available(iOS 26, *) {
            self
        } else {
            modifier(HomeNavigationBarWithoutScrollBlurModifier())
        }
    }
}

// MARK: -

private struct ToolbarBloomModifier: ViewModifier {
    @Environment(\.setkaCustomization) private var setkaCustomization
    
    let hasSearchBar: Bool
    
    @State private var topInset: CGFloat = 54
    @State private var bloomOpacity: Double = 0
    
    private var bloomHeight: CGFloat {
        // Extend below the nav bar so the red glow is visible under the title area.
        topInset + (hasSearchBar ? 100 : 72)
    }
    
    private var endPointY: CGFloat {
        hasSearchBar ? 0.5 : 0.65
    }
    
    func body(content: Content) -> some View {
        content
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .onAppear {
                            topInset = max(proxy.safeAreaInsets.top, 47)
                        }
                        .onChange(of: proxy.safeAreaInsets.top) { _, newValue in
                            topInset = max(newValue, 47)
                        }
                }
            }
            .overlay(alignment: .top) {
                LinearGradient(gradient: bloomGradient,
                               startPoint: .top,
                               endPoint: .init(x: 0.5, y: endPointY))
                    .frame(height: bloomHeight)
                    .frame(maxWidth: .infinity)
                    .ignoresSafeArea(edges: .top)
                    .allowsHitTesting(false)
                    .opacity(bloomOpacity)
                    // Match prior light-scheme rendering so red stops keep alpha.
                    .colorScheme(.light)
            }
            .onAppear {
                guard bloomOpacity == 0 else { return }
                withAnimation(.easeIn(duration: 0.55)) {
                    bloomOpacity = 1
                }
            }
    }
    
    private var bloomGradient: Gradient {
        // `accentColor` already falls back to `defaultAccentColorHex`.
        let color = setkaCustomization.accentColor ?? .red
        return Gradient(stops: [
            .init(color: color.opacity(0.55), location: 0),
            .init(color: color.opacity(0.28), location: 0.35),
            .init(color: color.opacity(0.10), location: 0.65),
            .init(color: color.opacity(0), location: 1)
        ])
    }
}

// MARK: - Home scroll edge (TabView + nested ScrollView)

/// Wires the active chats list scroll view for nav fade while filter pages use page TabView.
@MainActor
final class HomeScrollEdgeCoordinator {
    static let shared = HomeScrollEdgeCoordinator()

    private static let homeVerticalScrollViewTag = 0x4853_5343

    private init() { }

    func attachVerticalScrollView(_ scrollView: UIScrollView, adapter: ScrollViewAdapter) {
        guard scrollView != adapter.scrollView else { return }

        scrollView.tag = Self.homeVerticalScrollViewTag
        adapter.scrollView = scrollView

        guard #available(iOS 26, *) else { return }

        scrollView.alwaysBounceVertical = true
        scrollView.contentInsetAdjustmentBehavior = .automatic
        scrollView.showsVerticalScrollIndicator = true
        
        // Let the page's own responder chain settle before binding.
        DispatchQueue.main.async { [weak scrollView] in
            guard let scrollView else { return }
            Self.bindAsContentScrollView(scrollView)
        }
    }
    
    /// Left to itself, iOS 26 binds tab bar minimise and the nav scroll-edge to the folder pager's horizontal
    /// scroll view, so the bar never hid (and isolating the pager broke folder swipes). Pointing every
    /// controller between this list and the tab bar controller at the active folder's list fixes both.
    @available(iOS 26, *)
    private static func bindAsContentScrollView(_ scrollView: UIScrollView) {
        var responder: UIResponder? = scrollView.next
        while let current = responder {
            if current is UITabBarController {
                break
            }
            if let viewController = current as? UIViewController {
                viewController.setContentScrollView(scrollView, for: .bottom)
                viewController.setContentScrollView(scrollView, for: .top)
            }
            responder = current.next
        }
    }

    func isolateFilterTabViewHost(_ host: UIView) {
        guard #available(iOS 26, *) else { return }
        isolateHorizontalScrollViews(in: host)
    }

    private func isolateHorizontalScrollViews(in view: UIView) {
        if let scrollView = view as? UIScrollView,
           scrollView.tag != Self.homeVerticalScrollViewTag,
           scrollView.isPagingEnabled,
           scrollView.contentSize.width > scrollView.bounds.width + 1 {
            if scrollView.contentInsetAdjustmentBehavior != .never {
                scrollView.contentInsetAdjustmentBehavior = .never
            }
            if scrollView.alwaysBounceVertical {
                scrollView.alwaysBounceVertical = false
            }
            scrollView.delaysContentTouches = false
            scrollView.canCancelContentTouches = true
        }

        view.subviews.forEach(isolateHorizontalScrollViews(in:))
    }
}

@available(iOS 26, *)
private struct HomeFilterPageTabViewConfigurator: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        guard !context.coordinator.didIsolate else { return }
        DispatchQueue.main.async {
            guard !context.coordinator.didIsolate else { return }
            var candidate: UIView? = uiView.superview
            while let view = candidate {
                HomeScrollEdgeCoordinator.shared.isolateFilterTabViewHost(view)
                if view.subviews.contains(where: { $0 is UIScrollView && ($0 as? UIScrollView)?.contentSize.width ?? 0 > $0.bounds.width }) {
                    context.coordinator.didIsolate = true
                    break
                }
                candidate = view.superview
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        var didIsolate = false
    }
}

// MARK: - Pre-iOS 26: no scroll blur

/// Enables rubber-band pull + scroll-under fade on the room list (iOS 26).
@available(iOS 26, *)
private struct HomeRoomListScrollEdgeModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .introspect(.scrollView, on: .supportedVersions) { scrollView in
                if !scrollView.alwaysBounceVertical {
                    scrollView.alwaysBounceVertical = true
                }
                if scrollView.contentInsetAdjustmentBehavior != .automatic {
                    scrollView.contentInsetAdjustmentBehavior = .automatic
                }
            }
    }
}

/// Hides the system navigation-bar material that appears abruptly when scrolling.
private struct HomeNavigationBarWithoutScrollBlurModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .toolbarBackground(.hidden, for: .navigationBar)
            .introspect(.navigationStack, on: .supportedVersions, scope: .ancestor) { navigationController in
                let appearance = UINavigationBarAppearance()
                appearance.configureWithTransparentBackground()
                navigationController.navigationBar.standardAppearance = appearance
                navigationController.navigationBar.scrollEdgeAppearance = appearance
                navigationController.navigationBar.compactAppearance = appearance
                navigationController.navigationBar.isTranslucent = true
            }
    }
}

// MARK: - Previews

struct BloomModifier_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        ElementNavigationStack {
            mockScreen
                .navigationTitle(L10n.screenRoomlistMainSpaceTitle)
                .searchable(text: .constant(""), placement: .navigationBarDrawer(displayMode: .always))
                .toolbarBloom(hasSearchBar: true)
        }
        .previewDisplayName("Chats")
        
        ElementNavigationStack {
            mockScreen
                .navigationTitle(L10n.screenSpaceListTitle)
                .toolbarBloom(hasSearchBar: false)
        }
        .previewDisplayName("Spaces")
    }
    
    static var mockScreen: some View {
        List { }
            .toolbar {
                Button { } label: { CompoundIcon(\.check) }
                    .accessibilityLabel(L10n.actionConfirm)
            }
    }
}
