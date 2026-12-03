//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI

/// Identifiers for the room wallpaper styles, kept byte-compatible with the
/// Android fork (`RoomWallpaperStyles`) so wallpapers and `.setkathemes` files
/// remain interoperable between platforms.
enum SetkaRoomWallpaperStyles {
    static let auto = "auto"
    static let light = "light"
    static let dark = "dark"
    private static let customPrefix = "custom:"
    private static let colorPrefix = "color:"

    static func customStyle(uri: String) -> String { "\(customPrefix)\(uri)" }

    static func customURI(_ style: String?) -> String? {
        guard let style, style.hasPrefix(customPrefix) else { return nil }
        let value = String(style.dropFirst(customPrefix.count))
        return value.isEmpty ? nil : value
    }

    static func colorStyle(hex: String) -> String { "\(colorPrefix)\(hex)" }

    static func customColor(_ style: String?) -> String? {
        guard let style, style.hasPrefix(colorPrefix) else { return nil }
        let value = String(style.dropFirst(colorPrefix.count))
        return value.isEmpty ? nil : value
    }
}

/// Identifiers for the call audio background styles, matching the Android fork.
enum SetkaCallAudioBackgroundStyles {
    static let gradient = "gradient"
    static let wallpaper = "wallpaper"
}

struct SetkaCustomization: Equatable {
    /// Default brand accent used for bloom, links and tint when the user hasn't overridden it.
    static let defaultAccentColorHex = "#E53935"
    
    var themeMode: String? = nil
    var accentColorHex: String? = defaultAccentColorHex
    var uiScale: CGFloat = 1.0
    var messageScale: CGFloat = 1.0
    var bubbleRadius: CGFloat = 12
    var bubbleWidthPercent: CGFloat = 78
    var timelineOverlayOpacity: CGFloat = 0.22
    var composerBackgroundOpacity: CGFloat = 0.92
    var wallpaperBlur: CGFloat = 0
    var showEncryptionStatus: Bool = false
    var topBarBackgroundColorHex: String? = nil
    var topBarTextColorHex: String? = nil
    var composerBackgroundColorHex: String? = nil
    var serviceBubbleColorHex: String? = nil
    var serviceTextColorHex: String? = nil
    var incomingBubbleColorHex: String? = nil
    var outgoingBubbleColorHex: String? = nil
    var incomingBubbleGradientToColorHex: String? = nil
    var outgoingBubbleGradientToColorHex: String? = nil
    var homeBackgroundColorHex: String? = nil
    var homeBackgroundImageURL: URL? = nil
    var defaultRoomWallpaperStyle: String? = nil
    var enableChatAnimations: Bool = true
    var enableBlurEffects: Bool = true
    var callAudioBackgroundStyle: String = SetkaCallAudioBackgroundStyles.gradient
    var callPreferEarpieceByDefault: Bool = true
    var callProximitySensorEnabled: Bool = true
    var initialTimelineItemCount: Int = 12
    var transparentRoomList: Bool = false
    /// When the transparent room list is enabled, wrap each row in a readable themed bubble.
    var transparentRoomListBubbles: Bool = true
    /// Opacity of room-list bubbles (0…1). Higher = more readable over busy wallpapers.
    var roomListBubbleOpacity: CGFloat = 0.82
    /// Optional bubble fill override; when nil, uses a theme-aware light/dark fill.
    var roomListBubbleColorHex: String? = nil
    var homeBackgroundMotionEnabled: Bool = false
    /// Compact media player look: `glass` (default), `solid`, or `minimal`.
    var compactPlayerStyle: String = SetkaCompactPlayerStyles.glass
    /// Opacity for glass/minimal player chrome (0…1).
    var compactPlayerOpacity: CGFloat = 0.52
}

enum SetkaCompactPlayerStyles {
    static let glass = "glass"
    static let solid = "solid"
    static let minimal = "minimal"
}

extension SetkaCustomization {
    static let `default` = SetkaCustomization()

    var topBarBackgroundColor: Color? {
        Self.parseColor(topBarBackgroundColorHex)
    }

    var topBarTextColor: Color? {
        Self.parseColor(topBarTextColorHex)
    }

    var composerBackgroundColor: Color? {
        Self.parseColor(composerBackgroundColorHex)
    }

    var serviceBubbleColor: Color? {
        Self.parseColor(serviceBubbleColorHex)
    }

    var serviceTextColor: Color? {
        Self.parseColor(serviceTextColorHex)
    }

    var incomingBubbleColor: Color? {
        Self.parseColor(incomingBubbleColorHex)
    }

    var outgoingBubbleColor: Color? {
        Self.parseColor(outgoingBubbleColorHex)
    }

    var incomingBubbleGradientToColor: Color? {
        Self.parseColor(incomingBubbleGradientToColorHex)
    }

    var outgoingBubbleGradientToColor: Color? {
        Self.parseColor(outgoingBubbleGradientToColorHex)
    }

    var homeBackgroundColor: Color? {
        Self.parseColor(homeBackgroundColorHex)
    }

    var roomListBubbleColor: Color? {
        Self.parseColor(roomListBubbleColorHex)
    }

    var accentColor: Color? {
        Self.parseColor(accentColorHex) ?? Self.parseColor(Self.defaultAccentColorHex)
    }

    /// The solid bubble colour override for a given direction, or `nil` to keep the default Compound colour.
    func bubbleColor(isOutgoing: Bool) -> Color? {
        isOutgoing ? outgoingBubbleColor : incomingBubbleColor
    }

    /// The gradient stops for a bubble, or `nil` when no custom gradient/solid colour is set.
    func bubbleGradientColors(isOutgoing: Bool) -> [Color]? {
        guard let base = bubbleColor(isOutgoing: isOutgoing) else { return nil }
        let to = isOutgoing ? outgoingBubbleGradientToColor : incomingBubbleGradientToColor
        guard let to else { return [base] }
        return [base, to]
    }

    /// Parses a colour hex string, matching Android's `Color.parseColor`:
    /// `#RRGGBB` or `#AARRGGBB` (alpha first). Returns `nil` on invalid input.
    static func parseColor(_ hex: String?) -> Color? {
        guard let hex else { return nil }
        var hexSanitized = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        hexSanitized = hexSanitized.replacingOccurrences(of: "#", with: "")

        guard hexSanitized.count == 6 || hexSanitized.count == 8,
              hexSanitized.allSatisfy(\.isHexDigit) else {
            return nil
        }

        var rgb: UInt64 = 0
        guard Scanner(string: hexSanitized).scanHexInt64(&rgb) else { return nil }

        let r, g, b, a: Double
        if hexSanitized.count == 8 {
            // Alpha first (#AARRGGBB), matching Android.
            a = Double((rgb & 0xFF00_0000) >> 24) / 255.0
            r = Double((rgb & 0x00FF_0000) >> 16) / 255.0
            g = Double((rgb & 0x0000_FF00) >> 8) / 255.0
            b = Double(rgb & 0x0000_00FF) / 255.0
        } else {
            a = 1.0
            r = Double((rgb & 0xFF0000) >> 16) / 255.0
            g = Double((rgb & 0x00FF00) >> 8) / 255.0
            b = Double(rgb & 0x0000FF) / 255.0
        }

        return Color(.sRGB, red: r, green: g, blue: b, opacity: a)
    }
}

// MARK: - Codable (internal persistence)

extension SetkaCustomization: Codable {
    enum CodingKeys: String, CodingKey {
        case themeMode, accentColorHex, uiScale, messageScale, bubbleRadius, bubbleWidthPercent
        case timelineOverlayOpacity, composerBackgroundOpacity, wallpaperBlur, showEncryptionStatus
        case topBarBackgroundColorHex, topBarTextColorHex, composerBackgroundColorHex
        case serviceBubbleColorHex, serviceTextColorHex, incomingBubbleColorHex, outgoingBubbleColorHex
        case incomingBubbleGradientToColorHex, outgoingBubbleGradientToColorHex
        case homeBackgroundColorHex, homeBackgroundImageURL, defaultRoomWallpaperStyle
        case enableChatAnimations, enableBlurEffects
        case callAudioBackgroundStyle, callPreferEarpieceByDefault, callProximitySensorEnabled
        case initialTimelineItemCount, transparentRoomList, transparentRoomListBubbles
        case roomListBubbleOpacity, roomListBubbleColorHex, homeBackgroundMotionEnabled
        case compactPlayerStyle, compactPlayerOpacity
    }

    /// Tolerant decoder: any missing key falls back to the default value so that
    /// persisted data from older app versions keeps working.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = SetkaCustomization.default
        themeMode = try container.decodeIfPresent(String.self, forKey: .themeMode)
        accentColorHex = try container.decodeIfPresent(String.self, forKey: .accentColorHex) ?? fallback.accentColorHex
        uiScale = try container.decodeIfPresent(CGFloat.self, forKey: .uiScale) ?? fallback.uiScale
        messageScale = try container.decodeIfPresent(CGFloat.self, forKey: .messageScale) ?? fallback.messageScale
        bubbleRadius = try container.decodeIfPresent(CGFloat.self, forKey: .bubbleRadius) ?? fallback.bubbleRadius
        bubbleWidthPercent = try container.decodeIfPresent(CGFloat.self, forKey: .bubbleWidthPercent) ?? fallback.bubbleWidthPercent
        timelineOverlayOpacity = try container.decodeIfPresent(CGFloat.self, forKey: .timelineOverlayOpacity) ?? fallback.timelineOverlayOpacity
        composerBackgroundOpacity = try container.decodeIfPresent(CGFloat.self, forKey: .composerBackgroundOpacity) ?? fallback.composerBackgroundOpacity
        wallpaperBlur = try container.decodeIfPresent(CGFloat.self, forKey: .wallpaperBlur) ?? fallback.wallpaperBlur
        showEncryptionStatus = try container.decodeIfPresent(Bool.self, forKey: .showEncryptionStatus) ?? fallback.showEncryptionStatus
        topBarBackgroundColorHex = try container.decodeIfPresent(String.self, forKey: .topBarBackgroundColorHex)
        topBarTextColorHex = try container.decodeIfPresent(String.self, forKey: .topBarTextColorHex)
        composerBackgroundColorHex = try container.decodeIfPresent(String.self, forKey: .composerBackgroundColorHex)
        serviceBubbleColorHex = try container.decodeIfPresent(String.self, forKey: .serviceBubbleColorHex)
        serviceTextColorHex = try container.decodeIfPresent(String.self, forKey: .serviceTextColorHex)
        incomingBubbleColorHex = try container.decodeIfPresent(String.self, forKey: .incomingBubbleColorHex)
        outgoingBubbleColorHex = try container.decodeIfPresent(String.self, forKey: .outgoingBubbleColorHex)
        incomingBubbleGradientToColorHex = try container.decodeIfPresent(String.self, forKey: .incomingBubbleGradientToColorHex)
        outgoingBubbleGradientToColorHex = try container.decodeIfPresent(String.self, forKey: .outgoingBubbleGradientToColorHex)
        homeBackgroundColorHex = try container.decodeIfPresent(String.self, forKey: .homeBackgroundColorHex)
        homeBackgroundImageURL = try container.decodeIfPresent(URL.self, forKey: .homeBackgroundImageURL)
        defaultRoomWallpaperStyle = try container.decodeIfPresent(String.self, forKey: .defaultRoomWallpaperStyle)
        enableChatAnimations = try container.decodeIfPresent(Bool.self, forKey: .enableChatAnimations) ?? fallback.enableChatAnimations
        enableBlurEffects = try container.decodeIfPresent(Bool.self, forKey: .enableBlurEffects) ?? fallback.enableBlurEffects
        callAudioBackgroundStyle = try container.decodeIfPresent(String.self, forKey: .callAudioBackgroundStyle) ?? fallback.callAudioBackgroundStyle
        callPreferEarpieceByDefault = try container.decodeIfPresent(Bool.self, forKey: .callPreferEarpieceByDefault) ?? fallback.callPreferEarpieceByDefault
        callProximitySensorEnabled = try container.decodeIfPresent(Bool.self, forKey: .callProximitySensorEnabled) ?? fallback.callProximitySensorEnabled
        initialTimelineItemCount = try container.decodeIfPresent(Int.self, forKey: .initialTimelineItemCount) ?? fallback.initialTimelineItemCount
        transparentRoomList = try container.decodeIfPresent(Bool.self, forKey: .transparentRoomList) ?? fallback.transparentRoomList
        transparentRoomListBubbles = try container.decodeIfPresent(Bool.self, forKey: .transparentRoomListBubbles) ?? fallback.transparentRoomListBubbles
        roomListBubbleOpacity = try container.decodeIfPresent(CGFloat.self, forKey: .roomListBubbleOpacity) ?? fallback.roomListBubbleOpacity
        roomListBubbleColorHex = try container.decodeIfPresent(String.self, forKey: .roomListBubbleColorHex)
        homeBackgroundMotionEnabled = try container.decodeIfPresent(Bool.self, forKey: .homeBackgroundMotionEnabled) ?? fallback.homeBackgroundMotionEnabled
        compactPlayerStyle = try container.decodeIfPresent(String.self, forKey: .compactPlayerStyle) ?? fallback.compactPlayerStyle
        compactPlayerOpacity = try container.decodeIfPresent(CGFloat.self, forKey: .compactPlayerOpacity) ?? fallback.compactPlayerOpacity
    }
}

// MARK: - Persistence

/// Persists the user's `SetkaCustomization` and publishes changes so that the whole
/// app can react to appearance updates made on the customization screen.
final class SetkaCustomizationStore: ObservableObject {
    static let shared = SetkaCustomizationStore()

    private let userDefaults: UserDefaults
    private let storageKey = "io.setka.customization"
    private let roomWallpapersKey = "io.setka.roomWallpapers"

    @Published var customization: SetkaCustomization {
        didSet {
            guard customization != oldValue else { return }
            persist()
        }
    }

    /// Per-room wallpaper styles keyed by room id, mirroring the Android `roomWallpapers` map.
    @Published private(set) var roomWallpapers: [String: String]

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults

        if let data = userDefaults.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(SetkaCustomization.self, from: data) {
            customization = decoded
        } else {
            customization = .default
        }

        if let data = userDefaults.data(forKey: roomWallpapersKey),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            roomWallpapers = decoded
        } else {
            roomWallpapers = [:]
        }
    }

    /// Older builds could force the theme via `themeMode` alone; carry it over to the window-level setting.
    func migrateThemeMode(into appSettings: AppSettings) {
        guard appSettings.appAppearance == .system else { return }
        switch customization.themeMode {
        case "dark": appSettings.appAppearance = .dark
        case "light": appSettings.appAppearance = .light
        default: break
        }
    }

    /// Window-level `AppAppearance` is the source of truth; `themeMode` only mirrors it for theme export/import.
    func syncThemeMode(with appearance: AppAppearance) {
        let mode: String? = switch appearance {
        case .system: nil
        case .light: "light"
        case .dark: "dark"
        }
        if customization.themeMode != mode {
            customization.themeMode = mode
        }
    }

    func wallpaperStyle(for roomID: String) -> String? {
        roomWallpapers[roomID] ?? customization.defaultRoomWallpaperStyle
    }

    func setWallpaperStyle(_ style: String?, for roomID: String) {
        if let style, !style.isEmpty {
            roomWallpapers[roomID] = style
        } else {
            roomWallpapers.removeValue(forKey: roomID)
        }
        persistRoomWallpapers()
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(customization) else { return }
        userDefaults.set(data, forKey: storageKey)
    }

    private func persistRoomWallpapers() {
        guard let data = try? JSONEncoder().encode(roomWallpapers) else { return }
        userDefaults.set(data, forKey: roomWallpapersKey)
    }
}

private struct SetkaCustomizationKey: EnvironmentKey {
    static let defaultValue = SetkaCustomization.default
}

extension EnvironmentValues {
    var setkaCustomization: SetkaCustomization {
        get { self[SetkaCustomizationKey.self] }
        set { self[SetkaCustomizationKey.self] = newValue }
    }
}

// MARK: - Room list bubble fill (chat rows only; the folder bar stays system glass)

enum SetkaRoomListBubbleFill {
    static func color(customization: SetkaCustomization, colorScheme: ColorScheme) -> Color {
        if let bubbleColor = customization.roomListBubbleColor {
            return bubbleColor.opacity(customization.roomListBubbleOpacity)
        }
        let opacity = customization.roomListBubbleOpacity
        switch colorScheme {
        case .dark:
            return Color.black.opacity(min(0.92, max(0.45, opacity)))
        default:
            return Color.white.opacity(min(0.94, max(0.55, opacity)))
        }
    }
}
