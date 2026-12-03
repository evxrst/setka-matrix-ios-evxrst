//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation

final class SetkaThreePIDSettingsScreenViewModel: StateStoreViewModel<SetkaThreePIDSettingsScreenViewState, SetkaThreePIDSettingsScreenViewAction>, SetkaThreePIDSettingsScreenViewModelProtocol {
    private let setkaAPIService: SetkaAPIServiceProtocol

    private let actionsSubject = PassthroughSubject<SetkaThreePIDSettingsScreenViewModelAction, Never>()
    var actions: AnyPublisher<SetkaThreePIDSettingsScreenViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }

    init(setkaAPIService: SetkaAPIServiceProtocol) {
        self.setkaAPIService = setkaAPIService
        super.init(initialViewState: SetkaThreePIDSettingsScreenViewState(bindings: .init()))
        Task { await loadThreePids() }
    }

    override func process(viewAction: SetkaThreePIDSettingsScreenViewAction) {
        switch viewAction {
        case .refresh:
            Task { await loadThreePids() }
        case .addEmail(let email):
            Task { await addEmail(email) }
        case .addPhone(let phone):
            Task { await addPhone(phone) }
        case .submitVerification:
            Task { await submitVerification() }
        case .cancelVerification:
            state.pendingVerification = nil
            state.bindings.showVerifySheet = false
            state.bindings.verificationCode = ""
            state.bindings.password = ""
        case .deleteThreePid(let threePid):
            Task { await deleteThreePid(threePid) }
        case .dismiss:
            actionsSubject.send(.dismiss)
        }
    }

    private func loadThreePids() async {
        state.isLoading = true
        state.error = nil
        let result = await setkaAPIService.getThreePids()
        switch result {
        case .success(let threePids):
            state.threePids = threePids
        case .failure(let error):
            state.error = error.localizedDescription
        }
        state.isLoading = false
    }

    private func addEmail(_ email: String) async {
        state.error = nil
        let clientSecret = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let result = await setkaAPIService.requestEmailToken(email: email, sendAttempt: 1, clientSecret: clientSecret)
        switch result {
        case .success(let (secret, token)):
            state.bindings.showAddEmailSheet = false
            state.bindings.newEmail = ""
            startVerification(medium: .email, address: email, sid: token.sid, clientSecret: secret,
                              message: "Мы отправили письмо на \(email). Перейдите по ссылке из письма, затем введите пароль для подтверждения.")
        case .failure(let error):
            state.error = error.localizedDescription
        }
    }

    private func addPhone(_ phone: String) async {
        state.error = nil
        let clientSecret = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let result = await setkaAPIService.requestMsisdnToken(phoneNumber: phone, sendAttempt: 1, clientSecret: clientSecret)
        switch result {
        case .success(let (secret, token)):
            state.bindings.showAddPhoneSheet = false
            state.bindings.newPhone = ""
            startVerification(medium: .msisdn, address: phone, sid: token.sid, clientSecret: secret,
                              message: "Мы отправили код подтверждения на почту. Введите его и пароль, чтобы привязать \(phone).")
        case .failure(let error):
            state.error = error.localizedDescription
        }
    }

    private func startVerification(medium: SetkaThreePidMedium, address: String, sid: String, clientSecret: String, message: String) {
        state.pendingVerification = SetkaPendingThreePidVerification(medium: medium, address: address, sid: sid, clientSecret: clientSecret)
        state.bindings.verificationCode = ""
        state.bindings.password = ""
        state.successMessage = message
        state.bindings.showVerifySheet = true
    }

    private func submitVerification() async {
        guard let pending = state.pendingVerification else { return }
        let password = state.bindings.password
        let code = state.bindings.verificationCode.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !password.isEmpty else {
            state.error = "Введите пароль"
            return
        }
        if pending.medium == .msisdn, code.isEmpty {
            state.error = "Введите код подтверждения"
            return
        }

        state.isVerifying = true
        state.error = nil

        if pending.medium == .msisdn {
            let submitResult = await setkaAPIService.submitMsisdnToken(sid: pending.sid, clientSecret: pending.clientSecret, token: code)
            if case .failure(let error) = submitResult {
                state.error = error.localizedDescription
                state.isVerifying = false
                return
            }
        }

        let addResult = await setkaAPIService.addThreePidWithPassword(sid: pending.sid, clientSecret: pending.clientSecret, password: password)
        switch addResult {
        case .success:
            state.pendingVerification = nil
            state.bindings.showVerifySheet = false
            state.bindings.verificationCode = ""
            state.bindings.password = ""
            state.successMessage = "\(pending.address) успешно привязан"
            await loadThreePids()
        case .failure(let error):
            state.error = error.localizedDescription
        }

        state.isVerifying = false
    }

    private func deleteThreePid(_ threePid: SetkaThreePid) async {
        let result = await setkaAPIService.deleteThreePid(medium: threePid.medium.rawValue, address: threePid.address)
        switch result {
        case .success:
            await loadThreePids()
        case .failure(let error):
            state.error = error.localizedDescription
        }
    }
}
