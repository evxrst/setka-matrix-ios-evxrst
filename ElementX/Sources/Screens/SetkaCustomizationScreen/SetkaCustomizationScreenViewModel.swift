//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation

enum SetkaCustomizationScreenViewModelType {
    typealias Context = SetkaCustomizationScreenViewModel.Context
}

@MainActor
class SetkaCustomizationScreenViewModel: StateStoreViewModelV2<SetkaCustomizationScreenViewState, SetkaCustomizationScreenViewAction> {
    private let actionsSubject: PassthroughSubject<SetkaCustomizationScreenViewModelAction, Never> = .init()
    var actionsPublisher: AnyPublisher<SetkaCustomizationScreenViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }

    private let store: SetkaCustomizationStore
    private let appSettings: AppSettings
    private let setkaAPIService: SetkaAPIServiceProtocol?

    init(store: SetkaCustomizationStore = .shared,
         appSettings: AppSettings,
         setkaAPIService: SetkaAPIServiceProtocol? = nil) {
        self.store = store
        self.appSettings = appSettings
        self.setkaAPIService = setkaAPIService
        super.init(initialViewState: Self.makeState(from: store.customization, appAppearance: appSettings.appAppearance))
    }

    override func process(viewAction: SetkaCustomizationScreenViewAction) {
        switch viewAction {
        case .resetToDefaults:
            state = Self.makeState(from: .default, appAppearance: .system)
            appSettings.appAppearance = .system
        case .updateAppAppearance(let appearance):
            state.appAppearance = appearance
            appSettings.appAppearance = appearance
            state.themeMode = Self.themeMode(for: appearance)
        case .updateThemeMode(let mode):
            state.themeMode = mode == "system" ? "" : mode
            state.appAppearance = Self.appAppearance(for: state.themeMode)
            appSettings.appAppearance = state.appAppearance
        case .updateColor(let target, let hex):
            updateColor(target, hex: hex)
        case .updateUIScale(let scale):
            state.uiScale = scale
        case .updateMessageScale(let scale):
            state.messageScale = scale
        case .updateBubbleRadius(let radius):
            state.bubbleRadius = radius
        case .updateBubbleWidth(let percent):
            state.bubbleWidthPercent = percent
        case .updateTimelineOverlayOpacity(let opacity):
            state.timelineOverlayOpacity = opacity
        case .updateComposerOpacity(let opacity):
            state.composerBackgroundOpacity = opacity
        case .updateWallpaperBlur(let blur):
            state.wallpaperBlur = blur
        case .updateInitialTimelineItemCount(let count):
            state.initialTimelineItemCount = count
        case .updateDefaultRoomWallpaperStyle(let style):
            state.defaultRoomWallpaperStyle = style
        case .updateHomeBackgroundImageURL(let urlString):
            state.homeBackgroundImageURLString = urlString
        case .setHomeBackgroundImage(let data, let mimeType):
            Task { await uploadHomeBackground(data: data, mimeType: mimeType) }
            return
        case .clearHomeBackgroundImage:
            state.homeBackgroundImageURLString = ""
        case .toggleEncryptionStatus:
            state.showEncryptionStatus.toggle()
        case .toggleChatAnimations:
            state.enableChatAnimations.toggle()
        case .toggleBlurEffects:
            state.enableBlurEffects.toggle()
        case .updateCallAudioBackgroundStyle(let style):
            state.callAudioBackgroundStyle = style
        case .toggleCallPreferEarpieceByDefault:
            state.callPreferEarpieceByDefault.toggle()
        case .toggleCallProximitySensorEnabled:
            state.callProximitySensorEnabled.toggle()
        case .toggleTransparentRoomList:
            state.transparentRoomList.toggle()
        case .toggleTransparentRoomListBubbles:
            state.transparentRoomListBubbles.toggle()
        case .updateRoomListBubbleOpacity(let opacity):
            state.roomListBubbleOpacity = opacity
        case .toggleHomeBackgroundMotion:
            state.homeBackgroundMotionEnabled.toggle()
        case .updateCompactPlayerStyle(let style):
            state.compactPlayerStyle = style
        case .updateCompactPlayerOpacity(let opacity):
            state.compactPlayerOpacity = opacity
        case .exportTheme:
            break
        case .importTheme(let data):
            guard let themeFile = try? JSONDecoder().decode(SetkaThemeFile.self, from: data) else {
                return
            }
            let imported = themeFile.applied(to: store.customization)
            state = Self.makeState(from: imported, appAppearance: appSettings.appAppearance)
            if let themeMode = imported.themeMode {
                appSettings.appAppearance = Self.appAppearance(for: themeMode)
                state.appAppearance = appSettings.appAppearance
            }
        }

        notifyUpdate()
    }

    // MARK: - Private

    private func uploadHomeBackground(data: Data, mimeType: String) async {
        guard let setkaAPIService else { return }
        state.isUploadingHomeBackground = true
        let ext = mimeType.components(separatedBy: "/").last ?? "jpg"
        let result = await setkaAPIService.uploadMedia(data: data, mimeType: mimeType, filename: "home-bg.\(ext)")
        state.isUploadingHomeBackground = false
        switch result {
        case .success(let mxc):
            state.homeBackgroundImageURLString = mxc
            notifyUpdate()
        case .failure:
            break
        }
    }

    private func updateColor(_ target: SetkaColorTarget, hex: String) {
        switch target {
        case .accent: state.accentColorHex = hex
        case .topBarBackground: state.topBarBackgroundColorHex = hex
        case .topBarText: state.topBarTextColorHex = hex
        case .composerBackground: state.composerBackgroundColorHex = hex
        case .serviceBubble: state.serviceBubbleColorHex = hex
        case .serviceText: state.serviceTextColorHex = hex
        case .incomingBubble: state.incomingBubbleColorHex = hex
        case .outgoingBubble: state.outgoingBubbleColorHex = hex
        case .incomingBubbleGradientTo: state.incomingBubbleGradientToColorHex = hex
        case .outgoingBubbleGradientTo: state.outgoingBubbleGradientToColorHex = hex
        case .homeBackground: state.homeBackgroundColorHex = hex
        case .roomListBubble: state.roomListBubbleColorHex = hex
        }
    }

    private func notifyUpdate() {
        let updated = customization(from: state)
        store.customization = updated
        actionsSubject.send(.updated(updated))
    }

    private func customization(from state: SetkaCustomizationScreenViewState) -> SetkaCustomization {
        // Start from the persisted value so any fields not exposed on this screen
        // (e.g. call settings) are preserved across edits.
        var customization = store.customization
        customization.themeMode = state.themeMode.nilIfEmpty
        customization.accentColorHex = state.accentColorHex.nilIfEmpty
        customization.uiScale = CGFloat(state.uiScale)
        customization.messageScale = CGFloat(state.messageScale)
        customization.bubbleRadius = CGFloat(state.bubbleRadius)
        customization.bubbleWidthPercent = CGFloat(state.bubbleWidthPercent)
        customization.timelineOverlayOpacity = CGFloat(state.timelineOverlayOpacity) / 100
        customization.composerBackgroundOpacity = CGFloat(state.composerBackgroundOpacity) / 100
        customization.wallpaperBlur = CGFloat(state.wallpaperBlur)
        customization.showEncryptionStatus = state.showEncryptionStatus
        customization.topBarBackgroundColorHex = state.topBarBackgroundColorHex.nilIfEmpty
        customization.topBarTextColorHex = state.topBarTextColorHex.nilIfEmpty
        customization.composerBackgroundColorHex = state.composerBackgroundColorHex.nilIfEmpty
        customization.serviceBubbleColorHex = state.serviceBubbleColorHex.nilIfEmpty
        customization.serviceTextColorHex = state.serviceTextColorHex.nilIfEmpty
        customization.incomingBubbleColorHex = state.incomingBubbleColorHex.nilIfEmpty
        customization.outgoingBubbleColorHex = state.outgoingBubbleColorHex.nilIfEmpty
        customization.incomingBubbleGradientToColorHex = state.incomingBubbleGradientToColorHex.nilIfEmpty
        customization.outgoingBubbleGradientToColorHex = state.outgoingBubbleGradientToColorHex.nilIfEmpty
        customization.homeBackgroundColorHex = state.homeBackgroundColorHex.nilIfEmpty
        customization.homeBackgroundImageURL = state.homeBackgroundImageURLString.nilIfEmpty.flatMap(URL.init(string:))
        customization.defaultRoomWallpaperStyle = state.defaultRoomWallpaperStyle.nilIfEmpty
        customization.enableChatAnimations = state.enableChatAnimations
        customization.enableBlurEffects = state.enableBlurEffects
        customization.initialTimelineItemCount = state.initialTimelineItemCount
        customization.callAudioBackgroundStyle = state.callAudioBackgroundStyle
        customization.callPreferEarpieceByDefault = state.callPreferEarpieceByDefault
        customization.callProximitySensorEnabled = state.callProximitySensorEnabled
        customization.transparentRoomList = state.transparentRoomList
        customization.transparentRoomListBubbles = state.transparentRoomListBubbles
        customization.roomListBubbleOpacity = CGFloat(state.roomListBubbleOpacity) / 100
        customization.roomListBubbleColorHex = state.roomListBubbleColorHex.nilIfEmpty
        customization.homeBackgroundMotionEnabled = state.homeBackgroundMotionEnabled
        customization.compactPlayerStyle = state.compactPlayerStyle
        customization.compactPlayerOpacity = CGFloat(state.compactPlayerOpacity) / 100
        return customization
    }

    private static func makeState(from customization: SetkaCustomization, appAppearance: AppAppearance) -> SetkaCustomizationScreenViewState {
        SetkaCustomizationScreenViewState(
            appAppearance: appAppearance,
            themeMode: customization.themeMode ?? "",
            accentColorHex: customization.accentColorHex ?? "",
            uiScale: Float(customization.uiScale),
            messageScale: Float(customization.messageScale),
            bubbleRadius: Int(customization.bubbleRadius),
            bubbleWidthPercent: Int(customization.bubbleWidthPercent),
            timelineOverlayOpacity: Int((customization.timelineOverlayOpacity * 100).rounded()),
            composerBackgroundOpacity: Int((customization.composerBackgroundOpacity * 100).rounded()),
            wallpaperBlur: Int(customization.wallpaperBlur),
            showEncryptionStatus: customization.showEncryptionStatus,
            topBarBackgroundColorHex: customization.topBarBackgroundColorHex ?? "",
            topBarTextColorHex: customization.topBarTextColorHex ?? "",
            composerBackgroundColorHex: customization.composerBackgroundColorHex ?? "",
            serviceBubbleColorHex: customization.serviceBubbleColorHex ?? "",
            serviceTextColorHex: customization.serviceTextColorHex ?? "",
            incomingBubbleColorHex: customization.incomingBubbleColorHex ?? "",
            outgoingBubbleColorHex: customization.outgoingBubbleColorHex ?? "",
            incomingBubbleGradientToColorHex: customization.incomingBubbleGradientToColorHex ?? "",
            outgoingBubbleGradientToColorHex: customization.outgoingBubbleGradientToColorHex ?? "",
            homeBackgroundColorHex: customization.homeBackgroundColorHex ?? "",
            homeBackgroundImageURLString: customization.homeBackgroundImageURL?.absoluteString ?? "",
            defaultRoomWallpaperStyle: customization.defaultRoomWallpaperStyle ?? "",
            enableChatAnimations: customization.enableChatAnimations,
            enableBlurEffects: customization.enableBlurEffects,
            initialTimelineItemCount: customization.initialTimelineItemCount,
            callAudioBackgroundStyle: customization.callAudioBackgroundStyle,
            callPreferEarpieceByDefault: customization.callPreferEarpieceByDefault,
            callProximitySensorEnabled: customization.callProximitySensorEnabled,
            transparentRoomList: customization.transparentRoomList,
            transparentRoomListBubbles: customization.transparentRoomListBubbles,
            roomListBubbleOpacity: Int((customization.roomListBubbleOpacity * 100).rounded()),
            roomListBubbleColorHex: customization.roomListBubbleColorHex ?? "",
            homeBackgroundMotionEnabled: customization.homeBackgroundMotionEnabled,
            compactPlayerStyle: customization.compactPlayerStyle,
            compactPlayerOpacity: Int((customization.compactPlayerOpacity * 100).rounded())
        )
    }

    private static func themeMode(for appearance: AppAppearance) -> String {
        switch appearance {
        case .system: ""
        case .light: "light"
        case .dark: "dark"
        }
    }

    private static func appAppearance(for themeMode: String) -> AppAppearance {
        switch themeMode {
        case "light": .light
        case "dark": .dark
        default: .system
        }
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
