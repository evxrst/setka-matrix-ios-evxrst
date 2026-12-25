//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct UserProfileScreen: View {
    @Bindable var context: UserProfileScreenViewModel.Context
    
    var body: some View {
        Form {
            headerSection
            
            setkaProfileSection
        }
        .compoundList()
        .scrollContentBackground(.hidden)
        .background {
            SetkaProfilePageWallpaper(backgroundMxc: context.viewState.setkaBackgroundMxcUrl,
                                      colorHex: context.viewState.setkaColor,
                                      mediaProvider: context.mediaProvider)
        }
        .navigationTitle(L10n.screenRoomMemberDetailsTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .alert(item: $context.alertInfo)
        .sheet(item: $context.inviteConfirmationUser) { userToInvite in
            SendInviteConfirmationView(userToInvite: userToInvite,
                                       mediaProvider: context.mediaProvider) {
                context.send(viewAction: .createDirectChat)
            }
        }
        .track(screen: .User)
        .interactiveQuickLook(item: $context.mediaPreviewItem, allowEditing: false)
    }
    
    // MARK: - Private
    
    private var headerSection: some View {
        Section {
            VStack(spacing: 16) {
                SetkaProfileHeaderView(displayName: context.viewState.userProfile?.displayName ?? context.viewState.userID,
                                       colorHex: context.viewState.setkaColor,
                                       backgroundMxc: context.viewState.setkaBackgroundMxcUrl,
                                       badgeEmojiMxc: context.viewState.setkaBadgeEmojiMxcUrl,
                                       statusEmojiMxc: context.viewState.setkaStatusEmojiMxcUrl,
                                       subtitle: context.viewState.setkaPresenceText,
                                       detailsText: context.viewState.userID,
                                       mediaProvider: context.mediaProvider,
                                       onDetailsTap: {
                                           context.send(viewAction: .copyProfileValue(context.viewState.userID))
                                       },
                                       avatar: {
                                           if let userProfile = context.viewState.userProfile {
                                               LoadableAvatarImage(url: userProfile.avatarURL,
                                                                   name: userProfile.displayName,
                                                                   contentID: userProfile.userID,
                                                                   avatarSize: .user(on: .memberDetails),
                                                                   mediaProvider: context.mediaProvider) { url in
                                                   context.send(viewAction: .displayAvatar(url))
                                               }
                                           } else {
                                               LoadableAvatarImage(url: nil,
                                                                   name: nil,
                                                                   contentID: context.viewState.userID,
                                                                   avatarSize: .user(on: .memberDetails),
                                                                   mediaProvider: context.mediaProvider)
                                           }
                                       })
                otherUserFooter
            }
        }
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
    }
    
    private var otherUserFooter: some View {
        HStack(spacing: 8) {
            if context.viewState.userProfile != nil, !context.viewState.isOwnUser {
                Button {
                    context.send(viewAction: .openDirectChat)
                } label: {
                    CompoundIcon(\.chat)
                }
                .buttonStyle(FormActionButtonStyle(title: L10n.commonMessage))
                .accessibilityIdentifier(A11yIdentifiers.roomMemberDetailsScreen.directChat)
            }
            
            if let roomID = context.viewState.dmRoomID {
                Button {
                    context.send(viewAction: .startCall(roomID: roomID, isVoiceCall: true))
                } label: {
                    CompoundIcon(\.voiceCall)
                }
                .accessibilityLabel(L10n.a11yStartVoiceCall)
                .buttonStyle(FormActionButtonStyle(title: L10n.actionCall))
                
                Button {
                    context.send(viewAction: .startCall(roomID: roomID, isVoiceCall: false))
                } label: {
                    CompoundIcon(\.videoCall)
                }
                .accessibilityLabel(L10n.a11yStartVideoCall)
                .buttonStyle(FormActionButtonStyle(title: L10n.commonVideo))
            }
            
            if let permalink = context.viewState.permalink {
                ShareLink(item: permalink) {
                    CompoundIcon(\.shareIos)
                }
                .buttonStyle(FormActionButtonStyle(title: L10n.actionShare))
            }
        }
        .padding(.top, 32)
    }
    
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if context.viewState.isPresentedModally {
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.actionDone) {
                    context.send(viewAction: .dismiss)
                }
            }
        }
    }
    
    @ViewBuilder
    private var setkaProfileSection: some View {
        let infoRows = profileInfoRows
        if !infoRows.isEmpty {
            Section("Информация") {
                VStack(spacing: 0) {
                    ForEach(Array(infoRows.enumerated()), id: \.offset) { index, row in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(row.value)
                                .font(.compound.bodyLGSemibold)
                                .foregroundColor(.compound.textPrimary)
                                .frame(maxWidth: .infinity, alignment: .leading)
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
                        
                        if index < infoRows.count - 1 {
                            Divider()
                                .padding(.leading, 16)
                        }
                    }
                }
                .background(Color.compound.bgSubtleSecondary)
                .clipShape(RoundedRectangle(cornerRadius: 20))
            }
        }
    }
    
    private var profileInfoRows: [(title: String, value: String)] {
        var rows: [(title: String, value: String)] = []
        
        if let phone = context.viewState.setkaPhone?.trimmingCharacters(in: .whitespacesAndNewlines), !phone.isEmpty {
            rows.append(("Телефон", phone))
        }
        
        if let email = context.viewState.setkaEmail?.trimmingCharacters(in: .whitespacesAndNewlines), !email.isEmpty {
            rows.append(("Почта", email))
        }
        
        if let bio = context.viewState.setkaBio?.trimmingCharacters(in: .whitespacesAndNewlines), !bio.isEmpty {
            rows.append(("О себе", bio))
        }
        
        return rows
    }
}

// MARK: - Previews

struct UserProfileScreen_Previews: PreviewProvider, TestablePreview {
    static let verifiedUserViewModel = makeViewModel(userID: RoomMemberProxyMock.mockDan.userID)
    static let otherUserViewModel = makeViewModel(userID: RoomMemberProxyMock.mockAlice.userID)
    static let accountOwnerViewModel = makeViewModel(userID: RoomMemberProxyMock.mockMe.userID)
    
    static var previews: some View {
        UserProfileScreen(context: verifiedUserViewModel.context)
            .snapshotPreferences(expect: verifiedUserViewModel.context.observe(\.viewState.isVerified).map { $0 != nil })
            .previewDisplayName("Verified User")
        
        UserProfileScreen(context: otherUserViewModel.context)
            .snapshotPreferences(expect: otherUserViewModel.context.observe(\.viewState.isVerified).map { $0 != nil })
            .previewDisplayName("Other User")
        
        UserProfileScreen(context: accountOwnerViewModel.context)
            .snapshotPreferences(expect: accountOwnerViewModel.context.observe(\.viewState.isVerified).map { $0 != nil })
            .previewDisplayName("Account Owner")
    }
    
    static func makeViewModel(userID: String) -> UserProfileScreenViewModel {
        let clientProxyMock = ClientProxyMock(.init())
        
        clientProxyMock.userIdentityForFallBackToServerClosure = { userID, _ in
            let identity = switch userID {
            case RoomMemberProxyMock.mockDan.userID:
                UserIdentityProxyMock(.init(verificationState: .verified))
            default:
                UserIdentityProxyMock(.init())
            }
            
            return .success(identity)
        }
        
        if userID != RoomMemberProxyMock.mockMe.userID {
            clientProxyMock.directRoomForUserIDReturnValue = .success("roomID")
        }
        
        return UserProfileScreenViewModel(userID: userID,
                                          isPresentedModally: false,
                                          userSession: UserSessionMock(.init(clientProxy: clientProxyMock)),
                                          userIndicatorController: UserIndicatorControllerMock(),
                                          analytics: AnalyticsServiceMock(.init()),
                                          appSettings: .volatile())
    }
}
