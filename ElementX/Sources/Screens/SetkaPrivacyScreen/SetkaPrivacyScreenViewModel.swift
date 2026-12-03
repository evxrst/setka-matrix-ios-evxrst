//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation

final class SetkaPrivacyScreenViewModel: StateStoreViewModel<SetkaPrivacyScreenViewState, SetkaPrivacyScreenViewAction>, SetkaPrivacyScreenViewModelProtocol {
    private let setkaAPIService: SetkaAPIServiceProtocol

    private let actionsSubject = PassthroughSubject<SetkaPrivacyScreenViewModelAction, Never>()
    var actions: AnyPublisher<SetkaPrivacyScreenViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }

    init(setkaAPIService: SetkaAPIServiceProtocol) {
        self.setkaAPIService = setkaAPIService

        super.init(initialViewState: SetkaPrivacyScreenViewState(bindings: .init()))
        Task { await loadPrivacy() }
    }

    override func process(viewAction: SetkaPrivacyScreenViewAction) {
        switch viewAction {
        case .refresh:
            Task { await loadPrivacy() }
        case .toggleDiscoverableEmail:
            Task { await updatePrivacy(discoverableEmail: !(state.privacy?.discoverableEmail ?? true)) }
        case .toggleDiscoverableMsisdn:
            Task { await updatePrivacy(discoverableMsisdn: !(state.privacy?.discoverableMsisdn ?? true)) }
        case .setEmailVisibility(let visibility):
            Task { await updatePrivacy(emailVisibility: visibility) }
        case .setPhoneVisibility(let visibility):
            Task { await updatePrivacy(phoneVisibility: visibility) }
        case .setLastSeenVisibility(let visibility):
            Task { await updatePrivacy(lastSeenVisibility: visibility) }
        case .setCallVisibility(let visibility):
            Task { await updatePrivacy(callVisibility: visibility) }
        case .dismiss:
            actionsSubject.send(.dismiss)
        }
    }

    private func loadPrivacy() async {
        state.isLoading = true
        state.error = nil
        let result = await setkaAPIService.getPrivacy()
        switch result {
        case .success(let privacy):
            state.privacy = privacy
        case .failure(let error):
            state.error = error.localizedDescription
        }
        state.isLoading = false
    }

    private func updatePrivacy(discoverableEmail: Bool? = nil,
                               discoverableMsisdn: Bool? = nil,
                               emailVisibility: SetkaVisibility? = nil,
                               phoneVisibility: SetkaVisibility? = nil,
                               lastSeenVisibility: SetkaVisibility? = nil,
                               callVisibility: SetkaVisibility? = nil) async {
        let update = SetkaPrivacyUpdate(discoverableEmail: discoverableEmail,
                                        discoverableMsisdn: discoverableMsisdn,
                                        emailVisibility: emailVisibility,
                                        phoneVisibility: phoneVisibility,
                                        lastSeenVisibility: lastSeenVisibility,
                                        callVisibility: callVisibility)
        let result = await setkaAPIService.setPrivacy(update)
        switch result {
        case .success(let privacy):
            state.privacy = privacy
        case .failure(let error):
            state.error = error.localizedDescription
        }
    }
}
