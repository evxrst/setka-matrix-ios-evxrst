//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

/// Brightness of the wallpaper currently shown behind a chat, so service pills can adapt their contrast.
@MainActor
final class SetkaWallpaperAppearance: ObservableObject {
    static let shared = SetkaWallpaperAppearance()

    /// Average luminance of the visible wallpaper, or `nil` when the plain canvas is shown.
    @Published private(set) var luminance: Double?

    func update(_ luminance: Double?) {
        let rounded = luminance.map { ($0 * 20).rounded() / 20 }
        if self.luminance != rounded {
            self.luminance = rounded
        }
    }
}

/// Renders the chat wallpaper for a room according to the resolved Setka wallpaper
/// style, applying optional blur and a readability overlay. Falls back to the default
/// Compound canvas when no wallpaper is configured.
struct SetkaChatWallpaperView: View {
    let style: String?
    let customization: SetkaCustomization
    var mediaProvider: MediaProviderProtocol?
    @Environment(\.colorScheme) private var colorScheme
    @State private var rendered: SetkaRenderedWallpaper?

    var body: some View {
        ZStack {
            Color.compound.bgCanvasDefault
            wallpaperLayer
        }
        .task(id: loadKey) {
            await loadWallpaper()
        }
    }

    @ViewBuilder
    private var wallpaperLayer: some View {
        if imageURL != nil {
            if let rendered {
                ZStack {
                    Image(uiImage: rendered.image)
                        .resizable()
                        .scaledToFill()
                        .accessibilityHidden(true)
                    Color.compound.bgCanvasDefault
                        .opacity(overlayOpacity(luminance: rendered.luminance))
                }
                .transition(.opacity)
            }
        } else if let backgroundColor {
            backgroundColor
        }
    }

    /// Strengthens the canvas overlay when the wallpaper fights the colour scheme (e.g. a bright image in dark mode).
    private func overlayOpacity(luminance: Double) -> Double {
        let base = Double(customization.timelineOverlayOpacity)
        let adaptive = colorScheme == .dark
            ? (luminance - 0.35) * 1.1
            : (0.3 - luminance) * 0.8
        return min(0.75, max(base, adaptive))
    }

    private var blurRadius: CGFloat {
        customization.enableBlurEffects ? customization.wallpaperBlur : 0
    }

    private var loadKey: String {
        "\(imageURL?.absoluteString ?? style ?? "none")|\(Int(blurRadius))"
    }

    private func loadWallpaper() async {
        guard let imageURL else {
            rendered = nil
            let colorLuminance = backgroundColor.map { SetkaWallpaperRenderer.luminance(of: UIColor($0)) }
            SetkaWallpaperAppearance.shared.update(colorLuminance)
            return
        }

        if let cached = SetkaWallpaperRenderer.cached(url: imageURL, blurRadius: blurRadius) {
            rendered = cached
        } else {
            let result = await SetkaWallpaperRenderer.load(url: imageURL, blurRadius: blurRadius, mediaProvider: mediaProvider)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                rendered = result
            }
        }
        SetkaWallpaperAppearance.shared.update(rendered?.luminance)
    }

    private var imageURL: URL? {
        switch style {
        case SetkaRoomWallpaperStyles.auto:
            return SetkaWallpaperDefaults.defaultWallpaperURL(isDark: colorScheme == .dark)
        case SetkaRoomWallpaperStyles.light:
            return SetkaWallpaperDefaults.lightWallpaperURL
        case SetkaRoomWallpaperStyles.dark:
            return SetkaWallpaperDefaults.darkWallpaperURL
        default:
            if let uri = SetkaRoomWallpaperStyles.customURI(style) {
                return URL(string: uri)
            }
            return nil
        }
    }

    private var backgroundColor: Color? {
        SetkaCustomization.parseColor(SetkaRoomWallpaperStyles.customColor(style))
    }
}

/// Screen-sized, cached background image (home screen, etc.) loaded off the main thread.
struct SetkaRenderedBackgroundImage: View {
    let url: URL
    var mediaProvider: MediaProviderProtocol?
    @State private var rendered: SetkaRenderedWallpaper?

    var body: some View {
        Group {
            if let rendered {
                Image(uiImage: rendered.image)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            } else {
                Color.clear
            }
        }
        .accessibilityHidden(true)
        .task(id: url) {
            if let cached = SetkaWallpaperRenderer.cached(url: url, blurRadius: 0) {
                rendered = cached
                return
            }
            let result = await SetkaWallpaperRenderer.load(url: url, blurRadius: 0, mediaProvider: mediaProvider)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { rendered = result }
        }
    }
}

/// Telegram-style pill behind service text (dates, membership changes) that stays readable on any wallpaper.
struct SetkaServicePillModifier: ViewModifier {
    let customBackground: Color?
    let customForeground: Color?
    let defaultForeground: Color
    let cornerRadius: CGFloat
    @ObservedObject private var wallpaper = SetkaWallpaperAppearance.shared

    func body(content: Content) -> some View {
        content
            .foregroundStyle(customForeground ?? (customBackground == nil && wallpaperFill != nil ? .white : defaultForeground))
            .background {
                if let fill = customBackground ?? wallpaperFill {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(fill)
                }
            }
    }

    private var wallpaperFill: Color? {
        guard let luminance = wallpaper.luminance else { return nil }
        // Brighter wallpapers need a darker pill for white text to keep contrast.
        return Color.black.opacity(min(0.5, 0.22 + luminance * 0.3))
    }
}

extension View {
    func setkaServicePill(customBackground: Color? = nil,
                          customForeground: Color? = nil,
                          defaultForeground: Color,
                          cornerRadius: CGFloat = 12) -> some View {
        modifier(SetkaServicePillModifier(customBackground: customBackground,
                                          customForeground: customForeground,
                                          defaultForeground: defaultForeground,
                                          cornerRadius: cornerRadius))
    }
}
