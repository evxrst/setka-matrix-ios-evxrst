//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

@main
struct Application: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.openURL) private var openURL
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    
    private var appCoordinator: AppCoordinatorProtocol!
    @StateObject private var compactMediaPlayer = CompactMediaPlayerModel()
    @StateObject private var setkaUpdateController = SetkaUpdateController()
    @ObservedObject private var setkaAppServices = SetkaAppServices.shared
    @ObservedObject private var setkaCustomizationStore = SetkaCustomizationStore.shared
    
    init() {
        if ProcessInfo.isRunningUITests {
            appCoordinator = UITestsAppCoordinator(appDelegate: appDelegate)
        } else if ProcessInfo.isRunningUnitTests {
            appCoordinator = UnitTestsAppCoordinator(appDelegate: appDelegate)
        } else if ProcessInfo.isRunningAccessibilityTests {
            appCoordinator = AccessibilityTestsAppCoordinator(appDelegate: appDelegate)
        } else {
            appCoordinator = AppCoordinator(appDelegate: appDelegate)
        }
        
        SceneDelegate.windowManager = appCoordinator.windowManager
    }
    
    var body: some Scene {
        WindowGroup(id: SceneDelegate.mainSceneID) {
            appCoordinator.toPresentable()
                .statusBarHidden(shouldHideStatusBar)
                .overlay {
                    if setkaUpdateController.isPresented, let updateInfo = setkaUpdateController.updateInfo {
                        SetkaUpdatePromptView(updateInfo: updateInfo,
                                              installedVersionName: setkaUpdateController.installedVersionName,
                                              onUpdate: setkaUpdateController.openUpdateURL,
                                              onDismiss: setkaUpdateController.dismissPrompt)
                    }
                }
                .overlay {
                    if let celebrationID = setkaAppServices.plusCelebrationID {
                        EffectsView(effect: .confetti)
                            .ignoresSafeArea()
                            .allowsHitTesting(false)
                            .id(celebrationID)
                            .task(id: celebrationID) {
                                try? await Task.sleep(for: .seconds(4))
                                setkaAppServices.clearPlusCelebration()
                            }
                    }
                }
                .overlay {
                    SetkaIntroOverlay()
                }
                .environment(\.setkaCustomization, setkaCustomizationStore.customization)
                .environment(\.compactMediaPlayer, compactMediaPlayer)
                .setkaAccentTint(setkaCustomizationStore.customization.accentColor)
                .environment(\.openURL, openURLAction(appCoordinator: appCoordinator, windowType: nil))
                .onOpenURL { url in
                    openURL(url, isExternalURL: true)
                }
                .onContinueUserActivity("INStartVideoCallIntent") { userActivity in
                    appCoordinator.handleUserActivity(userActivity)
                }
                .task {
                    appCoordinator.start()
                    appCoordinator.windowManager.configure(withOpenWindowAction: openWindow,
                                                           dismissWindowAction: dismissWindow)
                    setkaUpdateController.checkForUpdateIfNeeded()
                    CompactMediaPlayerPlaybackBridge.shared.bind(compactMediaPlayer)
                }
                .sheet(isPresented: sharedPackSheetBinding) {
                    if let model = setkaAppServices.sharedPackPreviewModel {
                        SetkaSharedPackPreviewView(model: model,
                                                   mediaProvider: nil,
                                                   onOpenPlus: { },
                                                   onImported: { })
                    }
                }
                .sheet(isPresented: compactPlayerExpandedBinding) {
                    CompactMediaPlayerExpandedSheet(model: compactMediaPlayer)
                        .environment(\.setkaCustomization, setkaCustomizationStore.customization)
                        .setkaAccentTint(setkaCustomizationStore.customization.accentColor)
                }
        }
        .handlesExternalEvents(matching: ["*"])
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(L10n.actionStartChat) { }
                    .disabled(true)
            }
            
            CommandGroup(replacing: .appSettings) {
                Button(L10n.commonSettings) {
                    appCoordinator.handleAppRoute(.settings, windowType: nil)
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            
            CommandGroup(after: .windowArrangement) {
                Button("Global Search") {
                    appCoordinator.handleAppRoute(.globalSearch, windowType: nil)
                }
                .keyboardShortcut("k", modifiers: [.command])
            }
        }
        
        // This is invoked in response of the WindowManager receiving a register
        // coordinator request and invoking the `OpenWindowAction` with which
        // it's configured in the task above.
        WindowGroup(for: SecondaryWindowType.self) { $type in
            if let type {
                appCoordinator.windowManager.windowForType(type)
                    .environment(\.openURL, openURLAction(appCoordinator: appCoordinator, windowType: type))
            }
        }
        .defaultSize(width: ProcessInfo.processInfo.isiOSAppOnMac ? 600 : 400, height: 800)
        .windowResizability(.contentSize)
    }
    
    private var sharedPackSheetBinding: Binding<Bool> {
        Binding(get: {
            setkaAppServices.sharedPackPreviewModel?.isPresented ?? false
        }, set: { isPresented in
            if !isPresented {
                setkaAppServices.sharedPackPreviewModel?.dismiss()
            }
        })
    }

    private var compactPlayerExpandedBinding: Binding<Bool> {
        Binding(get: {
            compactMediaPlayer.isExpanded && compactMediaPlayer.isVisible
        }, set: { isPresented in
            compactMediaPlayer.isExpanded = isPresented
            if !isPresented {
                compactMediaPlayer.isShowingRoomPlaylist = false
            }
        })
    }
    
    private func openURLAction(appCoordinator: AppCoordinatorProtocol, windowType: SecondaryWindowType?) -> OpenURLAction {
        .init { url in
            if appCoordinator.handleDeepLink(url, isExternalURL: false, windowType: windowType) {
                return .handled
            }
            
            if appCoordinator.handlePotentialPhishingAttempt(url: url, openURLAction: { url in
                openURL(url, isExternalURL: false)
            }) {
                return .handled
            }
            
            return .systemAction
        }
    }
    
    // MARK: - Private
    
    private func openURL(_ url: URL, isExternalURL: Bool) {
        if !appCoordinator.handleDeepLink(url, isExternalURL: isExternalURL, windowType: nil) {
            openURLInSystemBrowser(url)
        }
    }
    
    /// Hide the status bar so it doesn't interfere with the screenshot tests
    private var shouldHideStatusBar: Bool {
        ProcessInfo.isRunningUITests
    }
    
    /// https://github.com/element-hq/element-x-ios/issues/1824
    /// Avoid opening universal links in other app variants and infinite loops between them
    private func openURLInSystemBrowser(_ originalURL: URL) {
        guard var urlComponents = URLComponents(url: originalURL, resolvingAgainstBaseURL: true) else {
            openURL(originalURL)
            return
        }
        
        var queryItems = urlComponents.queryItems ?? []
        queryItems.append(.init(name: "no_universal_links", value: "true"))
        
        urlComponents.queryItems = queryItems
        
        guard let url = urlComponents.url else {
            openURL(originalURL)
            return
        }
        
        openURL(url)
    }
}

private extension View {
    /// Applies a global accent tint when the user has set one in Setka customization.
    @ViewBuilder
    func setkaAccentTint(_ color: Color?) -> some View {
        if let color {
            tint(color)
        } else {
            self
        }
    }
}
