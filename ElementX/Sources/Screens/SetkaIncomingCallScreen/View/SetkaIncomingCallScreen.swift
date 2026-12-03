//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct SetkaIncomingCallScreen: View {
    @Bindable var context: SetkaIncomingCallViewModel.Context
    
    var body: some View {
        ZStack {
            Color.compound.bgCanvasDefault
                .ignoresSafeArea()
            
            VStack(spacing: 0) {
                Spacer(minLength: 48)
                
                RoomAvatarImage(avatar: context.viewState.avatar,
                                avatarSize: .custom(140),
                                mediaProvider: context.mediaProvider)
                
                Text(context.viewState.roomName)
                    .font(.compound.headingMDBold)
                    .foregroundStyle(.compound.textPrimary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 24)
                    .padding(.horizontal, 24)
                
                Text(UntranslatedL10n.screenIncomingCallSubtitle)
                    .font(.compound.bodyLG)
                    .foregroundStyle(.compound.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 8)
                    .padding(.horizontal, 24)
                
                Spacer()
                
                HStack(spacing: 48) {
                    callActionButton(title: L10n.actionAccept,
                                     icon: context.viewState.isVoiceCall ? \.voiceCallSolid : \.videoCallSolid,
                                     background: .compound.iconSuccessPrimary) {
                        context.send(viewAction: .accept)
                    }
                    
                    callActionButton(title: L10n.actionReject,
                                     icon: \.endCall,
                                     background: .compound.iconCriticalPrimary) {
                        context.send(viewAction: .decline)
                    }
                }
                .padding(.bottom, 64)
            }
        }
        .interactiveDismissDisabled()
    }
    
    private func callActionButton(title: String,
                                  icon: KeyPath<CompoundIcons, Image>,
                                  background: Color,
                                  action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 16) {
                CompoundIcon(icon, size: .medium, relativeTo: .compound.bodyLG)
                    .foregroundStyle(.compound.iconOnSolidPrimary)
                    .frame(width: 64, height: 64)
                    .background(background, in: Circle())
                
                Text(title)
                    .font(.compound.bodyLGSemibold)
                    .foregroundStyle(.compound.textPrimary)
            }
            .frame(width: 120)
        }
        .buttonStyle(.plain)
    }
}

struct SetkaIncomingCallScreen_Previews: PreviewProvider, TestablePreview {
    static let viewModel = SetkaIncomingCallViewModel(roomID: "!room:example.com",
                                                      roomName: "Алиса",
                                                      avatar: .room(id: "!room:example.com", name: "Алиса", avatarURL: nil),
                                                      isVoiceCall: false,
                                                      mediaProvider: MediaProviderMock(.init()))
    
    static var previews: some View {
        SetkaIncomingCallScreen(context: viewModel.context)
    }
}
