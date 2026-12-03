//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import UniformTypeIdentifiers

/// The colour fields that can be edited on the customization screen.
enum SetkaColorTarget: Hashable {
    case accent
    case topBarBackground
    case topBarText
    case composerBackground
    case serviceBubble
    case serviceText
    case incomingBubble
    case outgoingBubble
    case incomingBubbleGradientTo
    case outgoingBubbleGradientTo
    case homeBackground
    case roomListBubble
}

struct SetkaCustomizationScreenViewState: BindableState {
    var appAppearance: AppAppearance = .system
    var themeMode: String = ""
    var accentColorHex: String = ""
    var uiScale: Float = 1.0
    var messageScale: Float = 1.0
    var bubbleRadius: Int = 12
    var bubbleWidthPercent: Int = 78
    var timelineOverlayOpacity: Int = 22
    var composerBackgroundOpacity: Int = 92
    var wallpaperBlur: Int = 0
    var showEncryptionStatus: Bool = false
    var topBarBackgroundColorHex: String = ""
    var topBarTextColorHex: String = ""
    var composerBackgroundColorHex: String = ""
    var serviceBubbleColorHex: String = ""
    var serviceTextColorHex: String = ""
    var incomingBubbleColorHex: String = ""
    var outgoingBubbleColorHex: String = ""
    var incomingBubbleGradientToColorHex: String = ""
    var outgoingBubbleGradientToColorHex: String = ""
    var homeBackgroundColorHex: String = ""
    var homeBackgroundImageURLString: String = ""
    var isUploadingHomeBackground = false
    var defaultRoomWallpaperStyle: String = ""
    var enableChatAnimations: Bool = true
    var enableBlurEffects: Bool = true
    var initialTimelineItemCount: Int = 12
    var callAudioBackgroundStyle: String = SetkaCallAudioBackgroundStyles.gradient
    var callPreferEarpieceByDefault: Bool = true
    var callProximitySensorEnabled: Bool = true
    var transparentRoomList: Bool = false
    var transparentRoomListBubbles: Bool = true
    var roomListBubbleOpacity: Int = 82
    var roomListBubbleColorHex: String = ""
    var homeBackgroundMotionEnabled: Bool = false
    var compactPlayerStyle: String = SetkaCompactPlayerStyles.glass
    var compactPlayerOpacity: Int = 52
}

enum SetkaCustomizationScreenViewAction {
    case resetToDefaults
    case updateAppAppearance(AppAppearance)
    case updateThemeMode(String)
    case updateColor(SetkaColorTarget, String)
    case updateUIScale(Float)
    case updateMessageScale(Float)
    case updateBubbleRadius(Int)
    case updateBubbleWidth(Int)
    case updateTimelineOverlayOpacity(Int)
    case updateComposerOpacity(Int)
    case updateWallpaperBlur(Int)
    case updateInitialTimelineItemCount(Int)
    case updateDefaultRoomWallpaperStyle(String)
    case updateHomeBackgroundImageURL(String)
    case setHomeBackgroundImage(Data, String)
    case clearHomeBackgroundImage
    case toggleEncryptionStatus
    case toggleChatAnimations
    case toggleBlurEffects
    case updateCallAudioBackgroundStyle(String)
    case toggleCallPreferEarpieceByDefault
    case toggleCallProximitySensorEnabled
    case toggleTransparentRoomList
    case toggleTransparentRoomListBubbles
    case updateRoomListBubbleOpacity(Int)
    case toggleHomeBackgroundMotion
    case updateCompactPlayerStyle(String)
    case updateCompactPlayerOpacity(Int)
    case exportTheme
    case importTheme(Data)
}

enum SetkaCustomizationScreenViewModelAction {
    case updated(SetkaCustomization)
}

extension UTType {
    /// The `.setkathemes` document type used to import/export themes,
    /// interoperable with the Android fork.
    static let setkaTheme = UTType(exportedAs: "ru.setka.matrix.theme")
}

// MARK: - Theme file (interoperable with Android `.setkathemes`)

/// Byte-compatible representation of the Android `SetkaThemeFile` (version 6).
///
/// Key names are kept identical to the Android JSON (camelCase) so that a
/// `.setkathemes` file exported on one platform imports losslessly on the other.
struct SetkaThemeFile: Codable {
    var version = 6
    var themeMode: String?
    var accentColorHex: String?
    var uiScale: Float = 1.0
    var messageScale: Float = 1.0
    var bubbleRadiusDp: Int = 12
    var bubbleWidthPercent: Int = 78
    var timelineOverlayOpacityPercent: Int = 22
    var composerBackgroundOpacityPercent: Int = 92
    var wallpaperBlurDp: Int = 0
    var showEncryptionStatus: Bool = false
    var topBarBackgroundColorHex: String?
    var topBarTextColorHex: String?
    var composerBackgroundColorHex: String?
    var serviceBubbleColorHex: String?
    var serviceTextColorHex: String?
    var incomingBubbleColorHex: String?
    var outgoingBubbleColorHex: String?
    var incomingBubbleGradientToColorHex: String?
    var outgoingBubbleGradientToColorHex: String?
    var homeBackgroundColorHex: String?
    var homeBackgroundImageUri: String?
    var defaultRoomWallpaperStyle: String?
    var enableChatAnimations: Bool = true
    var enableBlurEffects: Bool = true
    var callAudioBackgroundStyle: String = SetkaCallAudioBackgroundStyles.gradient
    var callPreferEarpieceByDefault: Bool = true
    var callProximitySensorEnabled: Bool = true
    var initialTimelineItemCount: Int = 12

    /// Tolerant decoder so older/newer files and partial files still load.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = SetkaThemeFile()
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? fallback.version
        themeMode = try container.decodeIfPresent(String.self, forKey: .themeMode)?.nonBlank
        accentColorHex = try container.decodeIfPresent(String.self, forKey: .accentColorHex)?.nonBlank
        uiScale = try container.decodeIfPresent(Float.self, forKey: .uiScale) ?? fallback.uiScale
        messageScale = try container.decodeIfPresent(Float.self, forKey: .messageScale) ?? fallback.messageScale
        bubbleRadiusDp = try container.decodeIfPresent(Int.self, forKey: .bubbleRadiusDp) ?? fallback.bubbleRadiusDp
        bubbleWidthPercent = try container.decodeIfPresent(Int.self, forKey: .bubbleWidthPercent) ?? fallback.bubbleWidthPercent
        timelineOverlayOpacityPercent = try container.decodeIfPresent(Int.self, forKey: .timelineOverlayOpacityPercent) ?? fallback.timelineOverlayOpacityPercent
        composerBackgroundOpacityPercent = try container.decodeIfPresent(Int.self, forKey: .composerBackgroundOpacityPercent) ?? fallback.composerBackgroundOpacityPercent
        wallpaperBlurDp = try container.decodeIfPresent(Int.self, forKey: .wallpaperBlurDp) ?? fallback.wallpaperBlurDp
        showEncryptionStatus = try container.decodeIfPresent(Bool.self, forKey: .showEncryptionStatus) ?? fallback.showEncryptionStatus
        topBarBackgroundColorHex = try container.decodeIfPresent(String.self, forKey: .topBarBackgroundColorHex)?.nonBlank
        topBarTextColorHex = try container.decodeIfPresent(String.self, forKey: .topBarTextColorHex)?.nonBlank
        composerBackgroundColorHex = try container.decodeIfPresent(String.self, forKey: .composerBackgroundColorHex)?.nonBlank
        serviceBubbleColorHex = try container.decodeIfPresent(String.self, forKey: .serviceBubbleColorHex)?.nonBlank
        serviceTextColorHex = try container.decodeIfPresent(String.self, forKey: .serviceTextColorHex)?.nonBlank
        incomingBubbleColorHex = try container.decodeIfPresent(String.self, forKey: .incomingBubbleColorHex)?.nonBlank
        outgoingBubbleColorHex = try container.decodeIfPresent(String.self, forKey: .outgoingBubbleColorHex)?.nonBlank
        incomingBubbleGradientToColorHex = try container.decodeIfPresent(String.self, forKey: .incomingBubbleGradientToColorHex)?.nonBlank
        outgoingBubbleGradientToColorHex = try container.decodeIfPresent(String.self, forKey: .outgoingBubbleGradientToColorHex)?.nonBlank
        homeBackgroundColorHex = try container.decodeIfPresent(String.self, forKey: .homeBackgroundColorHex)?.nonBlank
        homeBackgroundImageUri = try container.decodeIfPresent(String.self, forKey: .homeBackgroundImageUri)?.nonBlank
        defaultRoomWallpaperStyle = try container.decodeIfPresent(String.self, forKey: .defaultRoomWallpaperStyle)?.nonBlank
        enableChatAnimations = try container.decodeIfPresent(Bool.self, forKey: .enableChatAnimations) ?? fallback.enableChatAnimations
        enableBlurEffects = try container.decodeIfPresent(Bool.self, forKey: .enableBlurEffects) ?? fallback.enableBlurEffects
        callAudioBackgroundStyle = try container.decodeIfPresent(String.self, forKey: .callAudioBackgroundStyle) ?? fallback.callAudioBackgroundStyle
        callPreferEarpieceByDefault = try container.decodeIfPresent(Bool.self, forKey: .callPreferEarpieceByDefault) ?? fallback.callPreferEarpieceByDefault
        callProximitySensorEnabled = try container.decodeIfPresent(Bool.self, forKey: .callProximitySensorEnabled) ?? fallback.callProximitySensorEnabled
        initialTimelineItemCount = try container.decodeIfPresent(Int.self, forKey: .initialTimelineItemCount) ?? fallback.initialTimelineItemCount
    }

    init() { }
}

extension SetkaThemeFile {
    /// Builds a theme file from the live customization model.
    init(customization: SetkaCustomization) {
        self.init()
        version = 6
        themeMode = customization.themeMode
        accentColorHex = customization.accentColorHex
        uiScale = Float(customization.uiScale)
        messageScale = Float(customization.messageScale)
        bubbleRadiusDp = Int(customization.bubbleRadius.rounded())
        bubbleWidthPercent = Int(customization.bubbleWidthPercent.rounded())
        timelineOverlayOpacityPercent = Int((customization.timelineOverlayOpacity * 100).rounded())
        composerBackgroundOpacityPercent = Int((customization.composerBackgroundOpacity * 100).rounded())
        wallpaperBlurDp = Int(customization.wallpaperBlur.rounded())
        showEncryptionStatus = customization.showEncryptionStatus
        topBarBackgroundColorHex = customization.topBarBackgroundColorHex
        topBarTextColorHex = customization.topBarTextColorHex
        composerBackgroundColorHex = customization.composerBackgroundColorHex
        serviceBubbleColorHex = customization.serviceBubbleColorHex
        serviceTextColorHex = customization.serviceTextColorHex
        incomingBubbleColorHex = customization.incomingBubbleColorHex
        outgoingBubbleColorHex = customization.outgoingBubbleColorHex
        incomingBubbleGradientToColorHex = customization.incomingBubbleGradientToColorHex
        outgoingBubbleGradientToColorHex = customization.outgoingBubbleGradientToColorHex
        homeBackgroundColorHex = customization.homeBackgroundColorHex
        homeBackgroundImageUri = customization.homeBackgroundImageURL?.absoluteString
        defaultRoomWallpaperStyle = customization.defaultRoomWallpaperStyle
        enableChatAnimations = customization.enableChatAnimations
        enableBlurEffects = customization.enableBlurEffects
        callAudioBackgroundStyle = customization.callAudioBackgroundStyle
        callPreferEarpieceByDefault = customization.callPreferEarpieceByDefault
        callProximitySensorEnabled = customization.callProximitySensorEnabled
        initialTimelineItemCount = customization.initialTimelineItemCount
    }

    /// Applies the theme file values onto an existing customization model.
    func applied(to base: SetkaCustomization) -> SetkaCustomization {
        var result = base
        result.themeMode = themeMode
        result.accentColorHex = accentColorHex
        result.uiScale = CGFloat(uiScale)
        result.messageScale = CGFloat(messageScale)
        result.bubbleRadius = CGFloat(bubbleRadiusDp)
        result.bubbleWidthPercent = CGFloat(bubbleWidthPercent)
        result.timelineOverlayOpacity = CGFloat(timelineOverlayOpacityPercent) / 100
        result.composerBackgroundOpacity = CGFloat(composerBackgroundOpacityPercent) / 100
        result.wallpaperBlur = CGFloat(wallpaperBlurDp)
        result.showEncryptionStatus = showEncryptionStatus
        result.topBarBackgroundColorHex = topBarBackgroundColorHex
        result.topBarTextColorHex = topBarTextColorHex
        result.composerBackgroundColorHex = composerBackgroundColorHex
        result.serviceBubbleColorHex = serviceBubbleColorHex
        result.serviceTextColorHex = serviceTextColorHex
        result.incomingBubbleColorHex = incomingBubbleColorHex
        result.outgoingBubbleColorHex = outgoingBubbleColorHex
        result.incomingBubbleGradientToColorHex = incomingBubbleGradientToColorHex
        result.outgoingBubbleGradientToColorHex = outgoingBubbleGradientToColorHex
        result.homeBackgroundColorHex = homeBackgroundColorHex
        result.homeBackgroundImageURL = homeBackgroundImageUri.flatMap(URL.init(string:))
        result.defaultRoomWallpaperStyle = defaultRoomWallpaperStyle
        result.enableChatAnimations = enableChatAnimations
        result.enableBlurEffects = enableBlurEffects
        result.callAudioBackgroundStyle = callAudioBackgroundStyle
        result.callPreferEarpieceByDefault = callPreferEarpieceByDefault
        result.callProximitySensorEnabled = callProximitySensorEnabled
        result.initialTimelineItemCount = initialTimelineItemCount
        return result
    }
}

private extension String {
    /// Treats blank and the literal `"null"` (from `org.json`) strings as nil, matching Android import.
    var nonBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed.isEmpty || trimmed == "null") ? nil : self
    }
}
