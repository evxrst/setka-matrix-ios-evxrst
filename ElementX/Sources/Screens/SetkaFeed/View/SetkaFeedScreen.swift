//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Compound
import SwiftUI

struct SetkaFeedScreen: View {
    @ObservedObject var viewModel: SetkaFeedViewModel
    let userSession: UserSessionProtocol
    let mediaProvider: MediaProviderProtocol?
    let onShowSettings: () -> Void
    let onStartChat: () -> Void

    @State private var showSetkaPlusPromo = false
    @State private var userAvatarURL: URL?
    @State private var userDisplayName: String?
    @State private var requiresExtraAccountSetup = false

    private var clientProxy: ClientProxyProtocol {
        userSession.clientProxy
    }

    var body: some View {
        SetkaFeedView(model: viewModel, mediaProvider: mediaProvider)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black.ignoresSafeArea())
            .navigationTitle(UntranslatedL10n.screenHomeTabChannels)
            .navigationBarTitleDisplayMode(.inline)
            .setkaStandardScreenChrome()
            .toolbar {
                SetkaTabToolbar.content(userAvatarURL: userAvatarURL,
                                        userDisplayName: userDisplayName,
                                        userID: clientProxy.userID,
                                        requiresExtraAccountSetup: requiresExtraAccountSetup,
                                        mediaProvider: mediaProvider,
                                        onShowSettings: onShowSettings,
                                        onShowSetkaPlus: { showSetkaPlusPromo = true },
                                        onStartChat: onStartChat)
            }
            .onReceive(clientProxy.userAvatarURLPublisher.receive(on: DispatchQueue.main)) { userAvatarURL = $0 }
            .onReceive(clientProxy.userDisplayNamePublisher.receive(on: DispatchQueue.main)) { userDisplayName = $0 }
            .onReceive(userSession.sessionSecurityStatePublisher.receive(on: DispatchQueue.main)) { securityState in
                switch securityState.recoveryState {
                case .disabled, .incomplete:
                    requiresExtraAccountSetup = true
                default:
                    requiresExtraAccountSetup = false
                }
            }
            .sheet(isPresented: $showSetkaPlusPromo) {
                SetkaPlusPromoView(clientProxy: clientProxy)
            }
    }
}

struct SetkaFeedScreen_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        Text("SetkaFeedScreen")
    }
}
