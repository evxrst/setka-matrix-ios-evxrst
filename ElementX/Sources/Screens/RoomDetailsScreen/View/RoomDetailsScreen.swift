//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import PhotosUI
import SwiftUI

struct RoomDetailsScreen: View {
    @Bindable var context: RoomDetailsScreenViewModel.Context
    @ObservedObject private var setkaCustomizationStore = SetkaCustomizationStore.shared
    var setkaAPIService: SetkaAPIServiceProtocol?

    @State private var isTopicExpanded = false
    @State private var wallpaperPickerItem: PhotosPickerItem?
    
    var body: some View {
        Form {
            if context.viewState.dmRecipientInfo != nil {
                setkaDirectMessageProfileSection
            } else {
                roomHeaderSection
            }
            
            topicSection
            
            aboutSection
            
            // The invitation flow is different for DMs
            if context.viewState.dmRecipientInfo != nil {
                inviteToNewRoomSection
            } else {
                peopleSection
            }
            
            configurationSection
            
            setkaWallpaperSection
            
            securitySection
            
            if let recipient = context.viewState.dmRecipientInfo?.member {
                ignoreUserSection(user: recipient)
            } else if context.viewState.reportRoomEnabled {
                reportRoomSection
            }
            
            leaveRoomSection
        }
        .compoundList()
        .scrollContentBackground(.hidden)
        .background {
            if context.viewState.dmRecipientInfo != nil {
                SetkaProfilePageWallpaper(backgroundMxc: context.viewState.setkaRecipientProfile?.backgroundMxc,
                                          colorHex: context.viewState.setkaRecipientProfile?.color,
                                          mediaProvider: context.mediaProvider)
            }
        }
        .alert(item: $context.alertInfo)
        .alert(item: $context.leaveRoomAlertItem,
               actions: leaveRoomAlertActions,
               message: leaveRoomAlertMessage)
        .alert(item: $context.ignoreUserRoomAlertItem,
               actions: blockUserAlertActions,
               message: blockUserAlertMessage)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if context.viewState.canEditBaseInfo {
                    Button(L10n.actionEdit) {
                        context.send(viewAction: .processTapEdit)
                    }
                }
            }
        }
        .navigationTitle(L10n.screenRoomDetailsTitle)
        .navigationBarTitleDisplayMode(.inline)
        .track(screen: .RoomDetails)
        .interactiveQuickLook(item: $context.mediaPreviewItem, allowEditing: false)
        .onChange(of: wallpaperPickerItem) { _, newItem in
            guard let newItem else { return }
            Task { await loadPickedWallpaper(newItem) }
        }
    }
    
    // MARK: - Private
    
    private var setkaRoomID: String {
        context.viewState.details.id
    }
    
    /// Per-room chat wallpaper override, stored locally and mirrored from the Android fork.
    private var setkaWallpaperSection: some View {
        Section {
            Picker("Обои чата", selection: Binding(get: { setkaWallpaperSelection },
                                                   set: { setkaCustomizationStore.setWallpaperStyle($0 == "default" ? nil : $0, for: setkaRoomID) })) {
                Text("По умолчанию").tag("default")
                Text("Авто").tag(SetkaRoomWallpaperStyles.auto)
                Text("Светлые").tag(SetkaRoomWallpaperStyles.light)
                Text("Тёмные").tag(SetkaRoomWallpaperStyles.dark)
                if SetkaRoomWallpaperStyles.customURI(setkaCustomizationStore.roomWallpapers[setkaRoomID]) != nil {
                    Text("Своё фото").tag(setkaCustomizationStore.roomWallpapers[setkaRoomID] ?? "default")
                }
            }

            PhotosPicker(selection: $wallpaperPickerItem, matching: .images) {
                Label("Выбрать фото или GIF", systemImage: "photo.on.rectangle")
            }

            if SetkaRoomWallpaperStyles.customURI(setkaCustomizationStore.roomWallpapers[setkaRoomID]) != nil {
                Button("Сбросить своё фото", role: .destructive) {
                    setkaCustomizationStore.setWallpaperStyle(nil, for: setkaRoomID)
                }
            }
        } header: {
            Text("Оформление")
        }
    }

    private func loadPickedWallpaper(_ item: PhotosPickerItem) async {
        guard let setkaAPIService,
              let data = try? await item.loadTransferable(type: Data.self) else { return }
        let mimeType = item.supportedContentTypes.first?.preferredMIMEType ?? "image/jpeg"
        let ext = mimeType.components(separatedBy: "/").last ?? "jpg"
        switch await setkaAPIService.uploadMedia(data: data, mimeType: mimeType, filename: "room-wallpaper.\(ext)") {
        case .success(let mxc):
            setkaCustomizationStore.setWallpaperStyle(SetkaRoomWallpaperStyles.customStyle(uri: mxc), for: setkaRoomID)
        case .failure:
            break
        }
        wallpaperPickerItem = nil
    }
    
    private var setkaWallpaperSelection: String {
        let style = setkaCustomizationStore.roomWallpapers[setkaRoomID]
        switch style {
        case SetkaRoomWallpaperStyles.auto, SetkaRoomWallpaperStyles.light, SetkaRoomWallpaperStyles.dark:
            return style ?? "default"
        default:
            if SetkaRoomWallpaperStyles.customURI(style) != nil {
                return style ?? "default"
            }
            return "default"
        }
    }
    
    private var roomHeaderSection: some View {
        Section {
            VStack(spacing: 14) {
                RoomAvatarImage(avatar: context.viewState.details.avatar,
                                avatarSize: .custom(104),
                                mediaProvider: context.mediaProvider) { url in
                    context.send(viewAction: .displayAvatar(url))
                }

                Text(context.viewState.details.name ?? context.viewState.details.id)
                    .font(.compound.headingLGBold)
                    .multilineTextAlignment(.center)

                Text("\(context.viewState.joinedMembersCount) участников")
                    .font(.compound.bodyMD)
                    .foregroundStyle(.compound.textSecondary)

                roomInfoActionsRow
                roomInfoTabsRow

                if !context.viewState.shortcuts.isEmpty {
                    headerSectionShortcuts
                        .padding(.top, 4)
                }
            }
            .padding(.vertical, 10)
        }
        .listRowInsets(.init(top: 8, leading: 16, bottom: 8, trailing: 16))
        .listRowBackground(Color.clear)
        .accessibilityIdentifier(A11yIdentifiers.roomDetailsScreen.avatar)
    }

    private var roomInfoActionsRow: some View {
        HStack(spacing: 10) {
            roomInfoActionButton(title: context.viewState.notificationShortcutButtonTitle,
                                 icon: context.viewState.notificationShortcutButtonIcon,
                                 action: { context.send(viewAction: .processToggleMuteNotifications) },
                                 isLoading: context.viewState.isProcessingMuteToggleAction)
            roomInfoActionButton(title: L10n.commonPeople,
                                 icon: \.user,
                                 action: { context.send(viewAction: .processTapPeople) })
            roomInfoActionButton(title: L10n.screenMediaBrowserTitle,
                                 icon: \.image,
                                 action: { context.send(viewAction: .processTapMediaEvents) })
            if context.viewState.canEditBaseInfo {
                roomInfoActionButton(title: L10n.actionEdit,
                                     icon: \.edit,
                                     action: { context.send(viewAction: .processTapEdit) })
            }
        }
    }

    private var roomInfoTabsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                roomInfoTabButton(title: "Members") {
                    context.send(viewAction: .processTapPeople)
                }
                roomInfoTabButton(title: "Media") {
                    context.send(viewAction: .processTapMediaEvents)
                }
                roomInfoTabButton(title: "Pinned") {
                    context.send(viewAction: .processTapPinnedEvents)
                }
                roomInfoTabButton(title: "Polls") {
                    context.send(viewAction: .processTapPolls)
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private func roomInfoActionButton(title: String,
                                      icon: KeyPath<CompoundIcons, Image>,
                                      action: @escaping () -> Void,
                                      isLoading: Bool = false) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                if isLoading {
                    ProgressView()
                        .tint(.compound.iconSecondary)
                        .frame(height: 20)
                } else {
                    CompoundIcon(icon, size: .medium, relativeTo: .compound.bodyMD)
                        .foregroundStyle(.compound.iconSecondary)
                }
                Text(title)
                    .font(.compound.bodyXS)
                    .foregroundStyle(.compound.textSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Color.compound.bgSubtleSecondary.opacity(0.72), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func roomInfoTabButton(title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.compound.bodySMSemibold)
                .foregroundStyle(.compound.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.compound.bgSubtleSecondary.opacity(0.72), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var setkaDirectMessageProfileSection: some View {
        Section {
            if let recipient = context.viewState.dmRecipientInfo?.member {
                let profile = context.viewState.setkaRecipientProfile
                let displayName = SetkaAppServices.shared.contactDisplayName(for: context.viewState.details.id)
                    ?? recipient.name
                    ?? recipient.id
                SetkaProfileHeaderView(displayName: displayName,
                                       colorHex: profile?.color,
                                       backgroundMxc: profile?.backgroundMxc,
                                       badgeEmojiMxc: profile?.badgeEmojiMxc,
                                       statusEmojiMxc: profile?.statusEmojiMxc,
                                       subtitle: context.viewState.setkaRecipientPresenceText,
                                       detailsText: recipient.id,
                                       mediaProvider: context.mediaProvider) {
                    LoadableAvatarImage(url: recipient.avatarURL,
                                        name: recipient.name,
                                        contentID: recipient.id,
                                        avatarSize: .user(on: .memberDetails),
                                        mediaProvider: context.mediaProvider)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                
                setkaRecipientInfoCard()

                if !context.viewState.shortcuts.isEmpty {
                    headerSectionShortcuts
                        .padding(.top, 8)
                }
            }
        }
    }
    
    @ViewBuilder
    private func setkaRecipientInfoCard() -> some View {
        let rows = setkaRecipientInfoRows()
        if !rows.isEmpty {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.value)
                            .font(.compound.bodyLGSemibold)
                            .foregroundColor(.compound.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                        Text(row.title)
                            .font(.compound.bodySM)
                            .foregroundColor(.compound.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        context.send(viewAction: .copyProfileValue(row.value))
                    }
                    
                    if index < rows.count - 1 {
                        Divider()
                            .padding(.leading, 16)
                    }
                }
            }
            .background(Color.compound.bgSubtleSecondary)
            .clipShape(RoundedRectangle(cornerRadius: 20))
        }
    }
    
    private func setkaRecipientInfoRows() -> [(title: String, value: String)] {
        var rows: [(title: String, value: String)] = []
        let profile = context.viewState.setkaRecipientProfile
        
        if let phone = profile?.phone?.trimmingCharacters(in: .whitespacesAndNewlines),
           !phone.isEmpty {
            rows.append(("Телефон", phone))
        }
        
        if let email = profile?.email?.trimmingCharacters(in: .whitespacesAndNewlines),
           !email.isEmpty {
            rows.append(("Почта", email))
        }
        
        if let bio = profile?.bio?.trimmingCharacters(in: .whitespacesAndNewlines),
           !bio.isEmpty {
            rows.append(("О себе", bio))
        }
        
        return rows
    }

    private var headerSectionShortcuts: some View {
        HStack(spacing: 8) {
            ForEach(context.viewState.shortcuts, id: \.self) { shortcut in
                switch shortcut {
                case .mute:
                    toggleMuteButton
                case .share(let permalink):
                    ShareLink(item: permalink) {
                        CompoundIcon(\.shareIos)
                    }
                    .buttonStyle(FormActionButtonStyle(title: L10n.actionShare))
                case .voiceCall:
                    Button {
                        context.send(viewAction: .processTapCall(isVoiceCall: true))
                    } label: {
                        CompoundIcon(\.voiceCall)
                    }
                    .accessibilityLabel(L10n.a11yStartVoiceCall)
                    .buttonStyle(FormActionButtonStyle(title: L10n.actionCall))
                case .videoCall:
                    Button {
                        context.send(viewAction: .processTapCall(isVoiceCall: false))
                    } label: {
                        CompoundIcon(\.videoCall)
                    }
                    .accessibilityLabel(L10n.a11yStartVideoCall)
                    .buttonStyle(FormActionButtonStyle(title: L10n.commonVideo))
                case .invite:
                    Button {
                        context.send(viewAction: .processTapInvite)
                    } label: {
                        CompoundIcon(\.userAdd)
                    }
                    .buttonStyle(FormActionButtonStyle(title: L10n.actionInvite))
                }
            }
        }
        .padding(.top, 32)
    }
    
    @ViewBuilder
    private var topicSection: some View {
        if context.viewState.hasTopicSection {
            Section {
                if let topic = context.viewState.topic, !topic.characters.isEmpty, let topicSummary = context.viewState.topicSummary {
                    ListRow(kind: .custom {
                        Text(isTopicExpanded ? topic : topicSummary)
                            .font(.compound.bodySM)
                            .foregroundColor(.compound.textSecondary)
                            .lineLimit(isTopicExpanded ? nil : 3)
                            .accentColor(.compound.textLinkExternal)
                            .padding(ListRowPadding.insets)
                            .textSelection(.enabled)
                    })
                    .onTapGesture {
                        isTopicExpanded.toggle()
                    }
                } else {
                    ListRow(label: .plain(title: L10n.screenRoomDetailsAddTopicTitle),
                            kind: .button { context.send(viewAction: .processTapAddTopic) })
                        .accessibilityIdentifier(A11yIdentifiers.roomDetailsScreen.addTopic)
                }
            } header: {
                Text(L10n.commonTopic)
                    .compoundListSectionHeader()
            }
        }
    }
    
    private var aboutSection: some View {
        Section {
            ListRow(label: .default(title: L10n.screenMediaBrowserTitle, icon: \.image),
                    kind: .navigationLink {
                        context.send(viewAction: .processTapMediaEvents)
                    })
            
            ListRow(label: .default(title: L10n.screenRoomDetailsPinnedEventsRowTitle, icon: \.pin),
                    details: context.viewState.pinnedEventsActionState.isLoading ? .isWaiting(true) : .title(context.viewState.pinnedEventsActionState.count),
                    kind: context.viewState.pinnedEventsActionState.isLoading ? .label : .navigationLink {
                        context.send(viewAction: .processTapPinnedEvents)
                    })
                    .disabled(context.viewState.pinnedEventsActionState.isLoading)
            
            ListRow(label: .default(title: L10n.screenPollsHistoryTitle, icon: \.polls),
                    kind: .navigationLink {
                        context.send(viewAction: .processTapPolls)
                    })
                    .accessibilityIdentifier(A11yIdentifiers.roomDetailsScreen.pollsHistory)
        }
    }
    
    private var inviteToNewRoomSection: some View {
        Section {
            ListRow(label: .default(title: L10n.actionInvite, icon: \.userAdd),
                    kind: .navigationLink {
                        context.send(viewAction: .processTapInvite)
                    })
        }
    }
    
    private var profileSection: some View {
        Section {
            if context.viewState.dmRecipientInfo != nil {
                let details: ListRowDetails? = switch context.viewState.dmRecipientInfo?.verificationState {
                case .verified:
                    .icon(CompoundIcon(\.verified).foregroundStyle(.compound.iconSuccessPrimary))
                case .verificationViolation:
                    .icon(CompoundIcon(\.infoSolid).foregroundStyle(.compound.iconCriticalPrimary))
                case .notVerified, .none:
                    nil
                }
                
                ListRow(label: .default(title: L10n.screenRoomDetailsProfileRowTitle, icon: \.userProfile),
                        details: details,
                        kind: .navigationLink {
                            context.send(viewAction: .processTapRecipientProfile)
                        })
            }
        }
    }
    
    private var configurationSection: some View {
        Section {
            ListRow(label: .default(title: L10n.screenRoomDetailsNotificationTitle, icon: \.notifications),
                    details: context.viewState.notificationSettingsState.isLoading ? .isWaiting(true)
                        : context.viewState.notificationSettingsState.isError ? .systemIcon(.exclamationmarkCircle)
                        : .title(context.viewState.notificationSettingsState.label),
                    kind: .navigationLink {
                        context.send(viewAction: .processTapNotifications)
                    })
                    .disabled(context.viewState.notificationSettingsState.isLoading)
                    .accessibilityIdentifier(A11yIdentifiers.roomDetailsScreen.notifications)
            
            ListRow(label: .default(title: L10n.commonFavourite, icon: \.favourite),
                    kind: .toggle($context.isFavourite))
                .accessibilityIdentifier(A11yIdentifiers.roomDetailsScreen.favourite)
                .onChange(of: context.isFavourite) { _, newValue in
                    context.send(viewAction: .toggleFavourite(isFavourite: newValue))
                }
            
            if context.viewState.canSeeSecurityAndPrivacy {
                ListRow(label: .default(title: L10n.screenRoomDetailsSecurityAndPrivacyTitle, icon: \.lock),
                        kind: .navigationLink {
                            context.send(viewAction: .processTapSecurityAndPrivacy)
                        })
            }
        }
    }
    
    private var peopleSection: some View {
        Section {
            if context.viewState.hasMemberIdentityVerificationStateViolations {
                ListRow(label: .default(title: L10n.commonPeople, icon: \.user),
                        details: .icon(CompoundIcon(\.infoSolid).foregroundStyle(.compound.iconCriticalPrimary)),
                        kind: .navigationLink {
                            context.send(viewAction: .processTapPeople)
                        })
                        .accessibilityIdentifier(A11yIdentifiers.roomDetailsScreen.people)
                
            } else {
                ListRow(label: .default(title: L10n.commonPeople, icon: \.user),
                        details: .title(String(context.viewState.joinedMembersCount)),
                        kind: .navigationLink {
                            context.send(viewAction: .processTapPeople)
                        })
                        .accessibilityIdentifier(A11yIdentifiers.roomDetailsScreen.people)
            }
            
            if context.viewState.canSeeKnockingRequests {
                ListRow(label: .default(title: L10n.screenRoomDetailsRequestsToJoinTitle, icon: \.askToJoin),
                        details: context.viewState.knockRequestsCount > 0 ? .counter(context.viewState.knockRequestsCount) : nil,
                        kind: .navigationLink {
                            context.send(viewAction: .processTapRequestsToJoin)
                        })
            }
            
            if context.viewState.canEditRolesOrPermissions, context.viewState.dmRecipientInfo == nil {
                ListRow(label: .default(title: L10n.screenRoomDetailsRolesAndPermissions, icon: \.admin),
                        kind: .navigationLink {
                            context.send(viewAction: .processTapRolesAndPermissions)
                        })
            }
        }
    }
    
    private var toggleMuteButton: some View {
        Button {
            context.send(viewAction: .processToggleMuteNotifications)
        } label: {
            if context.viewState.isProcessingMuteToggleAction {
                ProgressView()
            } else {
                CompoundIcon(context.viewState.notificationShortcutButtonIcon)
            }
        }
        .buttonStyle(FormActionButtonStyle(title: context.viewState.notificationShortcutButtonTitle))
        .disabled(context.viewState.isProcessingMuteToggleAction)
    }
    
    @ViewBuilder
    private var securitySection: some View {
        if context.viewState.isEncrypted {
            Section {
                ListRow(label: .default(title: L10n.screenRoomDetailsEncryptionEnabledTitle,
                                        description: L10n.screenRoomDetailsEncryptionEnabledSubtitle,
                                        icon: \.lock),
                        kind: .label)
                    .accessibilityAddTraits(.isHeader)
            } header: {
                Text(L10n.commonSecurity)
                    .compoundListSectionHeader()
            }
        }
    }
    
    private func ignoreUserSection(user: RoomMemberDetails) -> some View {
        Section {
            ListRow(label: .default(title: user.isIgnored ? L10n.screenDmDetailsUnblockUser : L10n.screenDmDetailsBlockUser,
                                    icon: \.block,
                                    role: user.isIgnored ? nil : .destructive),
                    details: .isWaiting(context.viewState.isProcessingIgnoreRequest),
                    kind: .button {
                        context.send(viewAction: user.isIgnored ? .processTapUnignore : .processTapIgnore)
                    })
                    .disabled(context.viewState.isProcessingIgnoreRequest)
        }
    }
    
    private var reportRoomSection: some View {
        Section {
            if context.viewState.reportRoomEnabled {
                ListRow(label: .action(title: L10n.actionReportRoom,
                                       icon: \.chatProblem,
                                       role: .destructive),
                        kind: .button { context.send(viewAction: .processTapReport) })
            }
        }
    }
    
    private var leaveRoomSection: some View {
        Section {
            ListRow(label: .action(title: L10n.screenRoomDetailsLeaveRoomTitle,
                                   icon: \.leave,
                                   role: .destructive),
                    kind: .button { context.send(viewAction: .processTapLeave) })
        }
    }
    
    @ViewBuilder
    private func leaveRoomAlertActions(_ item: LeaveRoomAlertItem) -> some View {
        Button(item.cancelTitle, role: .cancel) { }
        Button(item.confirmationTitle, role: .destructive) {
            context.send(viewAction: .confirmLeave)
        }
    }
    
    private func leaveRoomAlertMessage(_ item: LeaveRoomAlertItem) -> some View {
        Text(item.subtitle)
    }
    
    @ViewBuilder
    private func blockUserAlertActions(_ item: RoomDetailsScreenViewStateBindings.IgnoreUserAlertItem) -> some View {
        Button(item.cancelTitle, role: .cancel) { }
        Button(item.confirmationTitle,
               role: item.action == .ignore ? .destructive : nil) {
            context.send(viewAction: item.viewAction)
        }
    }
    
    private func blockUserAlertMessage(_ item: RoomDetailsScreenViewStateBindings.IgnoreUserAlertItem) -> some View {
        Text(item.description)
    }
}

// MARK: - Previews

import MatrixRustSDK

struct RoomDetailsScreen_Previews: PreviewProvider, TestablePreview {
    static let genericWorldReadableRoomViewModel = makeGenericRoomViewModel(historyVisibility: .worldReadable)
    static let genericJoinedRoomViewModel = makeGenericRoomViewModel(historyVisibility: .joined)
    static let simpleRoomViewModel = makeSimpleRoomViewModel()
    static let dmRoomViewModel = makeDMViewModel(verificationState: .notVerified)
    static let dmRoomVerifiedViewModel = makeDMViewModel(verificationState: .verified)
    static let dmRoomVerificationViolationViewModel = makeDMViewModel(verificationState: .verificationViolation)
    
    static var previews: some View {
        RoomDetailsScreen(context: genericJoinedRoomViewModel.context)
            .snapshotPreferences(expect: genericJoinedRoomViewModel.context.observe(\.viewState.permalink).map { $0 != nil })
            .previewDisplayName("Generic Room - Joined History Visibility")
            .previewLayout(.sizeThatFits)
            .frame(height: 1400)
        
        RoomDetailsScreen(context: genericWorldReadableRoomViewModel.context)
            .snapshotPreferences(expect: genericWorldReadableRoomViewModel.context.observe(\.viewState.permalink).map { $0 != nil })
            .previewDisplayName("Generic Room - World Readable History Visibility")
            .previewLayout(.sizeThatFits)
            .frame(height: 1400)
        
        RoomDetailsScreen(context: simpleRoomViewModel.context)
            .snapshotPreferences(expect: simpleRoomViewModel.context.observe(\.viewState.permalink).map { $0 != nil })
            .previewDisplayName("Simple Room")
            .previewLayout(.sizeThatFits)
            .frame(height: 1200)
        
        RoomDetailsScreen(context: dmRoomViewModel.context)
            .snapshotPreferences(expect: dmRoomViewModel.context.observe(\.viewState.accountOwner).map { $0 != nil })
            .previewDisplayName("DM Room")
            .previewLayout(.sizeThatFits)
            .frame(height: 1350)
        
        RoomDetailsScreen(context: dmRoomVerifiedViewModel.context)
            .snapshotPreferences(expect: dmRoomVerifiedViewModel.context.observe(\.viewState.dmRecipientInfo?.verificationState).map { $0 == .verified })
            .previewDisplayName("DM Room Verified")
            .previewLayout(.sizeThatFits)
            .frame(height: 1350)
        
        RoomDetailsScreen(context: dmRoomVerificationViolationViewModel.context)
            .snapshotPreferences(expect: dmRoomVerificationViolationViewModel.context.observe(\.viewState.accountOwner).map { $0 != nil })
            .previewDisplayName("DM Room Verification Violation")
            .previewLayout(.sizeThatFits)
            .frame(height: 1350)
    }
    
    private static func makeGenericRoomViewModel(historyVisibility: RoomHistoryVisibility) -> RoomDetailsScreenViewModel {
        let knockRequests: [KnockRequestProxyMock] = [.init()]
        
        let members: [RoomMemberProxyMock] = [
            .mockMeAdmin,
            .mockAlice,
            .mockBob,
            .mockCharlie
        ]
        
        let roomProxy = JoinedRoomProxyMock(.init(id: "room_a_id",
                                                  name: "Room A",
                                                  topic: """
                                                  Discussions about Element X iOS | https://github.com/vector-im/element-x-ios
                                                  
                                                  Feature Status: https://github.com/vector-im/element-x-ios/issues/1225
                                                  
                                                  App Store: https://apple.co/3r6LJHZ
                                                  TestFlight: https://testflight.apple.com/join/uZbeZCOi
                                                  """,
                                                  isDirect: false,
                                                  isEncrypted: true,
                                                  canonicalAlias: "#alias:domain.com",
                                                  historyVisibility: historyVisibility,
                                                  members: members,
                                                  knockRequestsState: .loaded(knockRequests),
                                                  joinRule: .knock))
        
        let notificationSettingsProxyMockConfiguration = NotificationSettingsProxyMockConfiguration()
        notificationSettingsProxyMockConfiguration.roomMode.isDefault = false
        
        let notificationSettingsProxy = NotificationSettingsProxyMock(with: notificationSettingsProxyMockConfiguration)
        
        return .init(roomProxy: roomProxy,
                     userSession: UserSessionMock(.init()),
                     analyticsService: AnalyticsServiceMock(.init()),
                     userIndicatorController: UserIndicatorControllerMock(),
                     notificationSettingsProxy: notificationSettingsProxy,
                     attributedStringBuilder: AttributedStringBuilder(mentionBuilder: MentionBuilder()),
                     appSettings: .volatile())
    }
    
    private static func makeSimpleRoomViewModel() -> RoomDetailsScreenViewModel {
        let knockRequests: [KnockRequestProxyMock] = [.init()]
        
        let members: [RoomMemberProxyMock] = [
            .mockMeAdmin,
            .mockAlice,
            .mockBob,
            .mockCharlie
        ]
        let roomProxy = JoinedRoomProxyMock(.init(id: "simple_room_id",
                                                  name: "Room A",
                                                  isDirect: false,
                                                  isEncrypted: false,
                                                  members: members,
                                                  knockRequestsState: .loaded(knockRequests),
                                                  joinRule: .knock))
        
        let notificationSettingsProxy = NotificationSettingsProxyMock(with: .init())
        
        return .init(roomProxy: roomProxy,
                     userSession: UserSessionMock(.init()),
                     analyticsService: AnalyticsServiceMock(.init()),
                     userIndicatorController: UserIndicatorControllerMock(),
                     notificationSettingsProxy: notificationSettingsProxy,
                     attributedStringBuilder: AttributedStringBuilder(mentionBuilder: MentionBuilder()),
                     appSettings: .volatile())
    }
    
    private static func makeDMViewModel(verificationState: UserIdentityVerificationState) -> RoomDetailsScreenViewModel {
        let members: [RoomMemberProxyMock] = [
            .mockMe,
            .mockDan
        ]
        
        let roomProxy = JoinedRoomProxyMock(.init(id: "dm_room_id",
                                                  name: "Dan",
                                                  topic: "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut labore et dolore magna aliqua.",
                                                  isDirect: true,
                                                  isEncrypted: true,
                                                  members: members,
                                                  heroes: [.mockDan]))
        
        let clientProxyMock = ClientProxyMock(.init())
        
        clientProxyMock.userIdentityForFallBackToServerClosure = { userID, _ in
            let identity = switch userID {
            case RoomMemberProxyMock.mockDan.userID:
                UserIdentityProxyMock(.init(verificationState: verificationState))
            default:
                UserIdentityProxyMock(.init())
            }
            
            return .success(identity)
        }
        
        let notificationSettingsProxy = NotificationSettingsProxyMock(with: .init())
        
        return .init(roomProxy: roomProxy,
                     userSession: UserSessionMock(.init(clientProxy: clientProxyMock)),
                     analyticsService: AnalyticsServiceMock(.init()),
                     userIndicatorController: UserIndicatorControllerMock(),
                     notificationSettingsProxy: notificationSettingsProxy,
                     attributedStringBuilder: AttributedStringBuilder(mentionBuilder: MentionBuilder()),
                     appSettings: .volatile())
    }
}
