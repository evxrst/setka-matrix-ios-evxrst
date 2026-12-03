//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SFSafeSymbols
import SwiftUI

struct SettingsScreen: View {
    @Bindable var context: SettingsScreenViewModel.Context
    let setkaDependencies: SettingsScreenSetkaDependencies
    
    @Environment(\.openURL) private var openURL
    @State private var setkaDestination: SetkaSettingsDestination?
    @State private var showQuickReactionPicker = false
    @State private var quickReactionMotion = SetkaHoloMotion.initial
    
    private var shouldHideManageAccountSection: Bool {
        context.viewState.accountProfileURL == nil &&
            !context.viewState.showBlockedUsers &&
            !context.viewState.showLinkNewDeviceButton
    }
    
    var body: some View {
        Form {
            userSection
            
            setkaSection
            
            if !shouldHideManageAccountSection {
                manageAccountSection
            }

            quickReactionSection
            
            manageMyAppSection
            
            generalSection
            
            signOutSection
            
            if context.viewState.showDeveloperOptions {
                developerOptionsSection
            }
        }
        .compoundList()
        .navigationTitle(L10n.commonSettings)
        .navigationBarTitleDisplayMode(.inline)
        .setkaStandardScreenChrome()
        .navigationDestination(item: $setkaDestination) { destination in
            SetkaSettingsDestinationView(destination: destination,
                                         setkaDependencies: setkaDependencies,
                                         mediaProvider: context.mediaProvider)
        }
        .toolbarVisibility(context.viewState.navigationBarVisibility, for: .navigationBar)
        .toolbar { toolbar }
        .alert(UntranslatedL10n.setkaMicroPacketModeRestartTitle,
               isPresented: $context.isPresentingMicroPacketRestartAlert) {
            Button(L10n.actionOk, role: .cancel) { }
        } message: {
            Text(UntranslatedL10n.setkaMicroPacketModeRestartMessage)
        }
        .sheet(isPresented: $showQuickReactionPicker) {
            SetkaQuickReactionPicker(context: context)
        }
    }
    
    private var userSection: some View {
        Section {
            ListRow(kind: .custom {
                Button {
                    setkaDestination = .profile
                } label: {
                    HStack(spacing: 12) {
                        LoadableAvatarImage(url: context.viewState.userAvatarURL,
                                            name: context.viewState.userDisplayName,
                                            contentID: context.viewState.userID,
                                            avatarSize: .user(on: .settings),
                                            mediaProvider: context.mediaProvider)
                            .accessibilityHidden(true)
                        
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(context.viewState.userDisplayName ?? "")
                                    .font(.compound.headingMD)
                                    .foregroundColor(.compound.textPrimary)
                                    .lineLimit(1)
                                
                                if let statusMxc = context.viewState.statusEmojiMxc,
                                   let url = URL(string: statusMxc) {
                                    LoadableImage(url: url, mediaProvider: context.mediaProvider) {
                                        Color.clear
                                    }
                                    .frame(width: 22, height: 22)
                                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                    .accessibilityLabel(UntranslatedL10n.a11yEmojiStatus)
                                }
                            }
                            
                            Text(context.viewState.userID)
                                .font(.compound.bodySM)
                                .foregroundColor(.compound.textSecondary)
                                .lineLimit(1)
                        }
                        
                        Spacer(minLength: 8)
                        
                        ListRowAccessory.navigationLink
                    }
                    .padding(.horizontal, ListRowPadding.horizontal)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background {
                        if showsProfileWallpaper {
                            SetkaRoomListRowWallpaper(colorHex: context.viewState.profileColorHex,
                                                      backgroundMxc: context.viewState.profileBackgroundMxc,
                                                      mediaProvider: context.mediaProvider)
                        }
                    }
                }
            })
        }
    }
    
    private var showsProfileWallpaper: Bool {
        let hasColor = context.viewState.profileColorHex?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        let hasBackground = context.viewState.profileBackgroundMxc?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        return hasColor || hasBackground
    }
    
    private var setkaSection: some View {
        Section {
            ListRow(label: .default(title: UntranslatedL10n.screenSettingsSetkaPlus,
                                    icon: \.favourite),
                    kind: .navigationLink {
                        setkaDestination = .plus
                    })
            
            ListRow(label: .default(title: UntranslatedL10n.screenHomeTabContacts,
                                    icon: \.shareIos),
                    kind: .navigationLink {
                        setkaDestination = .contacts
                    })
            
            ListRow(label: .default(title: UntranslatedL10n.screenSettingsStickersAndEmoji,
                                    icon: \.polls),
                    kind: .navigationLink {
                        setkaDestination = .stickerPacks
                    })

            ListRow(label: .default(title: UntranslatedL10n.screenSettingsPrivacy,
                                    icon: \.lock),
                    kind: .navigationLink {
                        setkaDestination = .privacy
                    })
            
            ListRow(label: .default(title: UntranslatedL10n.screenSettingsEmailAndPhone,
                                    icon: \.link),
                    kind: .navigationLink {
                        setkaDestination = .threePIDs
                    })
            
            ListRow(label: .default(title: UntranslatedL10n.screenSettingsAppearance,
                                    icon: \.labs),
                    kind: .navigationLink {
                        setkaDestination = .customization
                    })
            
            ListRow(label: .default(title: UntranslatedL10n.screenStorageTitle,
                                    icon: \.download),
                    kind: .navigationLink {
                        setkaDestination = .storage
                    })
            
            ListRow(label: .plain(title: UntranslatedL10n.setkaMicroPacketModeTitle,
                                  description: UntranslatedL10n.setkaMicroPacketModeDescription),
                    kind: .toggle($context.setkaMicroPacketModeEnabled))
                .onChange(of: context.setkaMicroPacketModeEnabled) { _, isEnabled in
                    context.send(viewAction: .setkaMicroPacketModeChanged(isEnabled))
                }
        }
    }
    
    private var quickReactionSection: some View {
        Section {
            Button {
                quickReactionMotion = quickReactionMotion.rerolled()
                showQuickReactionPicker = true
            } label: {
                HStack(spacing: 12) {
                    quickReactionMark
                        .frame(width: 24, height: 24)
                    Spacer(minLength: 8)
                    Text(UntranslatedL10n.screenSettingsQuickReaction)
                        .font(.compound.bodyLG)
                        .foregroundStyle(quickReactionTitleColor)
                        .lineLimit(1)
                }
                .padding(.horizontal, ListRowPadding.horizontal)
                .padding(.vertical, ListRowPadding.vertical)
            }
            .buttonStyle(SetkaHoloPressStyle())
            .listRowInsets(EdgeInsets())
            .listRowBackground(SetkaHoloPlate(motion: quickReactionMotion, cornerRadius: 0))
            .listRowSeparator(.hidden)
            .accessibilityHint(UntranslatedL10n.screenSettingsQuickReactionHint)
        }
    }

    @Environment(\.colorScheme) private var colorScheme

    private var quickReactionTitleColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.94) : Color.black.opacity(0.82)
    }

    @ViewBuilder
    private var quickReactionMark: some View {
        let value = context.viewState.quickReaction
        if value.hasPrefix("mxc://"), let url = URL(string: value) {
            LoadableImage(url: url, mediaProvider: context.mediaProvider) {
                Color.clear
            }
            .frame(width: 24, height: 24)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        } else {
            Text(value)
                .font(.system(size: 22))
        }
    }

    private var manageMyAppSection: some View {
        Section {
            ListRow(label: .default(title: L10n.screenNotificationSettingsTitle,
                                    icon: \.notifications),
                    kind: .navigationLink {
                        context.send(viewAction: .notifications)
                    })
                    .accessibilityIdentifier(A11yIdentifiers.settingsScreen.notifications)
            
            ListRow(label: .default(title: L10n.commonScreenLock,
                                    icon: \.lock),
                    kind: .navigationLink {
                        context.send(viewAction: .appLock)
                    })
                    .accessibilityIdentifier(A11yIdentifiers.settingsScreen.screenLock)
            
            switch context.viewState.securitySectionMode {
            case .secureBackup:
                ListRow(label: .default(title: UntranslatedL10n.screenSetkaSkeyTitle,
                                        icon: \.key),
                        details: context.viewState.showSecuritySectionBadge ? .icon(securitySectionBadge) : nil,
                        kind: .navigationLink { context.send(viewAction: .secureBackup) })
                    .accessibilityIdentifier(A11yIdentifiers.settingsScreen.secureBackup)
            default:
                EmptyView()
            }
        }
    }
    
    private var manageAccountSection: some View {
        Section {
            if let url = context.viewState.accountProfileURL {
                ListRow(label: .default(title: L10n.actionManageAccountAndDevices,
                                        icon: \.userProfile),
                        kind: .button {
                            context.send(viewAction: .manageAccount(url: url))
                        })
                        .accessibilityIdentifier(A11yIdentifiers.settingsScreen.account)
            }
            
            if context.viewState.showLinkNewDeviceButton {
                ListRow(label: .default(title: L10n.commonLinkNewDevice,
                                        icon: \.devices),
                        kind: .navigationLink {
                            context.send(viewAction: .linkNewDevice)
                        })
            }
            
            if context.viewState.showBlockedUsers {
                ListRow(label: .default(title: L10n.commonBlockedUsers,
                                        icon: \.block),
                        kind: .navigationLink {
                            context.send(viewAction: .blockedUsers)
                        })
                        .accessibilityIdentifier(A11yIdentifiers.settingsScreen.blockedUsers)
            }
        }
    }
    
    private var generalSection: some View {
        Section {
            ListRow(label: .default(title: L10n.commonAdvancedSettings,
                                    icon: \.settings),
                    kind: .navigationLink {
                        context.send(viewAction: .advancedSettings)
                    })
                    .accessibilityIdentifier(A11yIdentifiers.settingsScreen.advancedSettings)
            
            if context.viewState.showLabs {
                ListRow(label: .default(title: L10n.screenAdvancedSettingsLabs,
                                        icon: \.labs),
                        kind: .navigationLink {
                            context.send(viewAction: .labs)
                        })
            }
            
            ListRow(label: .default(title: L10n.commonAbout,
                                    icon: \.info),
                    kind: .button {
                        openURL(SetkaServer.documentsURL)
                    })
                    .accessibilityIdentifier(A11yIdentifiers.settingsScreen.about)
            
            if context.viewState.isBugReportServiceEnabled {
                ListRow(label: .default(title: L10n.commonReportAProblem,
                                        icon: \.chatProblem),
                        kind: .navigationLink {
                            context.send(viewAction: .reportBug)
                        })
                        .accessibilityIdentifier(A11yIdentifiers.settingsScreen.reportBug)
            }
            
            if context.viewState.showAnalyticsSettings {
                ListRow(label: .default(title: L10n.commonAnalytics,
                                        icon: \.chart),
                        kind: .navigationLink {
                            context.send(viewAction: .analytics)
                        })
                        .accessibilityIdentifier(A11yIdentifiers.settingsScreen.analytics)
            }
        }
    }
    
    private var signOutSection: some View {
        Section {
            ListRow(label: .action(title: L10n.screenSignoutPreferenceItem,
                                   icon: \.close,
                                   role: .destructive),
                    kind: .button {
                        context.send(viewAction: .logout)
                    })
                    .accessibilityIdentifier(A11yIdentifiers.settingsScreen.logout)
            
            if context.viewState.showAccountDeactivation {
                ListRow(label: .action(title: L10n.actionDeleteAccount,
                                       icon: \.delete,
                                       role: .destructive),
                        kind: .navigationLink {
                            context.send(viewAction: .deactivateAccount)
                        })
            }
        } footer: {
            if !context.viewState.showDeveloperOptions {
                versionSection
            }
        }
    }
    
    private var developerOptionsSection: some View {
        Section {
            ListRow(label: .default(title: L10n.commonDeveloperOptions,
                                    icon: \.code),
                    kind: .navigationLink {
                        context.send(viewAction: .developerOptions)
                    })
                    .accessibilityIdentifier(A11yIdentifiers.settingsScreen.developerOptions)
        } footer: {
            versionSection
        }
    }
    
    private var versionSection: some View {
        VStack(spacing: 0) {
            versionText
                .frame(maxWidth: .infinity)
            
            if let deviceID = context.viewState.deviceID {
                Text(deviceID)
            }
        }
        .compoundListSectionFooter()
        .textSelection(.enabled)
        .padding(.top, 24)
        .onTapGesture(count: 7) {
            context.send(viewAction: .enableDeveloperOptions)
        }
    }
    
    private var versionText: Text {
        Text(L10n.settingsVersionNumber(InfoPlistReader.main.bundleShortVersionString, InfoPlistReader.main.bundleVersion))
    }
    
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            ToolbarButton(role: .close) { context.send(viewAction: .close) }
                .accessibilityIdentifier(A11yIdentifiers.settingsScreen.done)
        }
    }
    
    @ViewBuilder
    private var securitySectionBadge: some View {
        if context.viewState.showSecuritySectionBadge {
            BadgeView(size: 10)
        }
    }
}

private struct SetkaQuickReactionPicker: View {
    @Bindable var context: SettingsScreenViewModel.Context
    @Environment(\.dismiss) private var dismiss

    private let presets = ["❤️", "👍", "😂", "🔥", "🥰", "😮", "😢", "🎉", "👏", "💯", "👎", "⚡"]

    var body: some View {
        ElementNavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(UntranslatedL10n.screenSettingsQuickReactionHint)
                        .font(.compound.bodySM)
                        .foregroundStyle(.compound.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    emojiGrid(presets.map { ReactionChoice.unicode($0) })

                    ForEach(context.viewState.quickReactionEmojiPacks) { pack in
                        Text(pack.name)
                            .font(.compound.bodySMSemibold)
                            .foregroundStyle(.compound.textSecondary)
                        emojiGrid(pack.stickers.prefix(40).map { ReactionChoice.custom($0.mxcUrl) })
                    }
                }
                .padding(16)
            }
            .background(Color.compound.bgCanvasDefault)
            .navigationTitle(UntranslatedL10n.screenSettingsQuickReaction)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.actionDone) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            context.send(viewAction: .loadQuickReactionPacks)
        }
    }

    private func emojiGrid(_ choices: [ReactionChoice]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
            ForEach(choices) { choice in
                Button {
                    context.send(viewAction: .setQuickReaction(choice.value))
                    dismiss()
                } label: {
                    choiceLabel(choice)
                        .frame(width: 44, height: 44)
                        .background(context.viewState.quickReaction == choice.value ? Color.compound.bgActionPrimaryRest.opacity(0.16) : Color.compound.bgSubtleSecondary,
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private func choiceLabel(_ choice: ReactionChoice) -> some View {
        switch choice {
        case .unicode(let emoji):
            Text(emoji)
                .font(.system(size: 26))
        case .custom(let mxc):
            if let url = URL(string: mxc) {
                LoadableImage(url: url, mediaProvider: context.mediaProvider) {
                    Color.clear
                }
                .frame(width: 28, height: 28)
            }
        }
    }
}

private enum ReactionChoice: Identifiable {
    case unicode(String)
    case custom(String)

    var id: String {
        value
    }

    var value: String {
        switch self {
        case .unicode(let emoji), .custom(let emoji):
            emoji
        }
    }
}

// MARK: - Previews

struct SettingsScreen_Previews: PreviewProvider, TestablePreview {
    static let userSession = UserSessionMock(.init(clientProxy: ClientProxyMock(.init(userID: "@userid:example.com",
                                                                                      deviceID: "AAAAAAAAAAA"))))
    static let viewModel = makeViewModel(userSession: userSession)
    static let bugReportDisabledViewModel = makeViewModel(userSession: userSession, isBugReportServiceEnabled: false)
    
    static var previews: some View {
        ElementNavigationStack {
            SettingsScreen(context: viewModel.context,
                           setkaDependencies: makeSetkaDependencies(clientProxy: userSession.clientProxy))
        }
        .snapshotPreferences(expect: viewModel.context.observe(\.viewState.accountProfileURL).map { $0 != nil })
        .previewDisplayName("Default")
        
        ElementNavigationStack {
            SettingsScreen(context: bugReportDisabledViewModel.context,
                           setkaDependencies: makeSetkaDependencies(clientProxy: userSession.clientProxy))
        }
        .snapshotPreferences(expect: bugReportDisabledViewModel.context.observe(\.viewState.accountProfileURL).map { $0 != nil })
        .previewDisplayName("Bug report disabled")
    }
    
    static func makeViewModel(userSession: UserSessionMock,
                              isBugReportServiceEnabled: Bool = true) -> SettingsScreenViewModel {
        SettingsScreenViewModel(userSession: userSession,
                                appSettings: .volatile(),
                                isBugReportServiceEnabled: isBugReportServiceEnabled,
                                isInSecondaryWindow: false)
    }
    
    static func makeSetkaDependencies(clientProxy: ClientProxyProtocol) -> SettingsScreenSetkaDependencies {
        let appSettings = AppSettings.volatile()
        let setkaAPIService = SetkaAPIService(clientProxy: clientProxy)
        let mediaUploadingPreprocessor = MediaUploadingPreprocessor(appSettings: appSettings)
        return SettingsScreenSetkaDependencies(clientProxy: clientProxy,
                                               setkaAPIService: setkaAPIService,
                                               mediaUploadingPreprocessor: mediaUploadingPreprocessor,
                                               appSettings: appSettings)
    }
}
