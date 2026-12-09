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

    init(setkaAPIService: SetkaAPIServiceProtocol, allowsSkip: Bool = false, suggestedEmail: String? = nil) {
        self.setkaAPIService = setkaAPIService
        var initial = SetkaThreePIDSettingsScreenViewState(bindings: .init())
        initial.allowsSkip = allowsSkip
        initial.suggestedEmail = suggestedEmail
        if let suggestedEmail, !suggestedEmail.isEmpty {
            initial.bindings.newEmail = suggestedEmail
        }
        super.init(initialViewState: initial)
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
            state.error = Self.friendlyMessage(for: error)
        }
        if let profileEmail = await profileEmail(), state.threePids.contains(where: { $0.medium == .email && $0.address.caseInsensitiveCompare(profileEmail) == .orderedSame }) == false {
            state.suggestedEmail = profileEmail
            if state.bindings.newEmail.isEmpty {
                state.bindings.newEmail = profileEmail
            }
        }
        state.isLoading = false
    }

    private func profileEmail() async -> String? {
        await setkaAPIService.suggestedAccountEmail() ?? state.suggestedEmail
    }

    private func addEmail(_ email: String) async {
        state.error = nil
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard Self.isValidEmail(trimmed) else {
            state.error = "Введите почту целиком, например name@mail.ru"
            return
        }
        let clientSecret = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let result = await setkaAPIService.requestEmailToken(email: trimmed, sendAttempt: 1, clientSecret: clientSecret)
        switch result {
        case .success(let (secret, token)):
            state.bindings.showAddEmailSheet = false
            state.bindings.newEmail = ""
            startVerification(medium: .email, address: trimmed, sid: token.sid, clientSecret: secret,
                              message: "Мы отправили код на \(trimmed). Введите его, чтобы привязать почту.")
        case .failure(let error):
            state.error = Self.friendlyMessage(for: error)
        }
    }

    private func addPhone(_ phone: String) async {
        state.error = nil
        guard let e164 = Self.e164Phone(phone) else {
            state.error = "Номер должен быть в международном формате и начинаться с +. Например +79991234567"
            return
        }
        guard let email = boundEmail ?? state.suggestedEmail else {
            state.error = "Сначала подтвердите почту. Код для телефона приходит на неё, без почты сервер отклоняет номер."
            return
        }
        let clientSecret = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let result = await setkaAPIService.requestMsisdnToken(phoneNumber: e164,
                                                              sendAttempt: 1,
                                                              clientSecret: clientSecret,
                                                              country: "",
                                                              email: email)
        switch result {
        case .success(let (secret, token)):
            state.bindings.showAddPhoneSheet = false
            state.bindings.newPhone = ""
            startVerification(medium: .msisdn, address: e164, sid: token.sid, clientSecret: secret,
                              message: "Код для \(e164) отправлен на \(email). Введите его, чтобы привязать номер.")
        case .failure(let error):
            state.error = Self.friendlyMessage(for: error)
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
        let code = state.bindings.verificationCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else {
            state.error = "Введите код подтверждения"
            return
        }

        state.isVerifying = true
        state.error = nil

        // Setka binds the address when the code is submitted. The stock `/account/3pid/add` route is not mounted.
        let submitResult: Result<Void, SetkaAPIError> = if pending.medium == .email {
            await setkaAPIService.submitEmailToken(sid: pending.sid, clientSecret: pending.clientSecret, token: code)
        } else {
            await setkaAPIService.submitMsisdnToken(sid: pending.sid, clientSecret: pending.clientSecret, token: code)
        }

        switch submitResult {
        case .success:
            state.pendingVerification = nil
            state.bindings.showVerifySheet = false
            state.bindings.verificationCode = ""
            state.bindings.password = ""
            state.successMessage = "\(pending.address) успешно привязан"
            await loadThreePids()
        case .failure(let error):
            state.error = Self.friendlyMessage(for: error)
        }

        state.isVerifying = false
    }

    private func deleteThreePid(_ threePid: SetkaThreePid) async {
        let result = await setkaAPIService.deleteThreePid(medium: threePid.medium.rawValue, address: threePid.address)
        switch result {
        case .success:
            await loadThreePids()
        case .failure(let error):
            state.error = Self.friendlyMessage(for: error)
        }
    }

    private var boundEmail: String? {
        state.threePids.first { $0.medium == .email }?.address
    }

    private static func isValidEmail(_ email: String) -> Bool {
        let pattern = #"^[A-Z0-9a-z._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$"#
        return email.range(of: pattern, options: .regularExpression) != nil
    }

    /// 8XXXXXXXXXX and 7XXXXXXXXXX become +7…, anything else must already start with +.
    private static func e164Phone(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = trimmed.filter(\.isNumber)
        let normalized: String
        if trimmed.hasPrefix("+") {
            normalized = "+" + digits
        } else if digits.count == 11, digits.hasPrefix("8") {
            normalized = "+7" + digits.dropFirst()
        } else if digits.count == 11, digits.hasPrefix("7") {
            normalized = "+" + digits
        } else if digits.count == 10 {
            normalized = "+7" + digits
        } else {
            return nil
        }
        guard normalized.range(of: #"^\+[1-9]\d{7,14}$"#, options: .regularExpression) != nil else { return nil }
        return normalized
    }

    private static func friendlyMessage(for error: SetkaAPIError) -> String {
        let raw = error.localizedDescription
        if raw.contains("E.164") || raw.contains("start with") {
            return "Номер должен начинаться с + и кода страны. Например +79991234567"
        }
        if raw.contains("Missing email") || raw.contains("M_MISSING_PARAM") {
            return "Серверу нужна подтверждённая почта: код для телефона уходит на неё."
        }
        if raw.contains("M_UNKNOWN") || raw.contains("HTTP 500") || raw.contains("(500)") {
            return "Сервер не смог отправить письмо. Подождите минуту и попробуйте ещё раз. Если почта уже подтверждалась на auth.setka-matrix.ru, она подставится сама."
        }
        if raw.contains("M_THREEPID_IN_USE") || raw.contains("in use") {
            return "Эта почта или номер уже привязаны к другому аккаунту."
        }
        return raw
    }
}
