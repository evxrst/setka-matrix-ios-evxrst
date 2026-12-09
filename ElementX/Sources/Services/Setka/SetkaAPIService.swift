//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum SetkaAPIError: Error, LocalizedError {
    case invalidURL
    case httpError(Int, String)
    case decodingError(Error)
    case networkError(Error)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Неверный URL запроса"
        case .httpError(let code, let details):
            return "Ошибка сервера (\(code)): \(details)"
        case .decodingError:
            return "Неверный ответ сервера"
        case .networkError(let error):
            if let localized = error as? LocalizedError, let description = localized.errorDescription {
                return description
            }
            return error.localizedDescription
        }
    }
}

protocol SetkaAPIServiceProtocol {
    func getSetkaProfile(for userID: String, isOwnUser: Bool) async -> Result<SetkaProfile, SetkaAPIError>
    func updateSetkaProfile(_ profile: SetkaProfileUpdate) async -> Result<SetkaProfile, SetkaAPIError>
    func getSubscription() async -> Result<SetkaPlusSubscription?, SetkaAPIError>
    func getPlans() async -> Result<[SetkaPlusPlan], SetkaAPIError>
    func getPlansCatalog() async -> Result<SetkaPlusCatalog, SetkaAPIError>
    func getCheckoutConfig() async -> Result<SetkaPlusCheckoutConfig, SetkaAPIError>
    func redeemVoucher(code: String) async -> Result<SetkaPlusVoucherRedemption, SetkaAPIError>
    func createPayment(plan: SetkaPlusPlan) async -> Result<SetkaPlusPaymentRequest, SetkaAPIError>
    func getPaymentStatus(paymentID: String) async -> Result<SetkaPlusPayment, SetkaAPIError>
    func getStickerPacks() async -> Result<[SetkaStickerPack], SetkaAPIError>
    func createStickerPack(name: String, kind: SetkaPackKind) async -> Result<SetkaStickerPack, SetkaAPIError>
    func saveStickerPack(_ pack: SetkaStickerPack) async -> Result<SetkaStickerPack, SetkaAPIError>
    func deleteStickerPack(packID: String) async -> Result<Void, SetkaAPIError>
    func shareStickerPack(packID: String) async -> Result<String, SetkaAPIError>
    func resolveSharedPack(token: String) async -> Result<SetkaStickerPack, SetkaAPIError>
    func importSharedPack(token: String) async -> Result<SetkaStickerPack, SetkaAPIError>
    func getPrivacy() async -> Result<SetkaPrivacy, SetkaAPIError>
    func setPrivacy(_ privacy: SetkaPrivacyUpdate) async -> Result<SetkaPrivacy, SetkaAPIError>
    func getThreePids() async -> Result<[SetkaThreePid], SetkaAPIError>
    func suggestedAccountEmail() async -> String?
    func requestEmailToken(email: String, sendAttempt: Int, clientSecret: String) async -> Result<(String, SetkaTokenResult), SetkaAPIError>
    func requestMsisdnToken(phoneNumber: String, sendAttempt: Int, clientSecret: String, country: String, email: String?) async -> Result<(String, SetkaTokenResult), SetkaAPIError>
    func submitEmailToken(sid: String, clientSecret: String, token: String) async -> Result<Void, SetkaAPIError>
    func submitMsisdnToken(sid: String, clientSecret: String, token: String) async -> Result<Void, SetkaAPIError>
    func addThreePidWithPassword(sid: String, clientSecret: String, password: String) async -> Result<Void, SetkaAPIError>
    func deleteThreePid(medium: String, address: String) async -> Result<Void, SetkaAPIError>
    func lookupMxid(medium: String, address: String) async -> Result<String?, SetkaAPIError>
    func getContactList() async -> Result<[SetkaContact], SetkaAPIError>
    func putContact(roomID: String, displayName: String?, email: String?, phone: String?) async -> Result<Void, SetkaAPIError>
    func deleteContact(roomID: String) async -> Result<Void, SetkaAPIError>
    func getPresenceStatus(for userID: String) async -> Result<String?, SetkaAPIError>
    func uploadMedia(data: Data, mimeType: String, filename: String) async -> Result<String, SetkaAPIError>
    func sendSticker(eventType: String, content: [String: Any], roomID: String) async -> Result<Void, SetkaAPIError>

    // Login verification + S/Key
    func getLoginVerificationStatus() async -> Result<SetkaLoginVerificationStatus, SetkaAPIError>
    func sendLoginVerificationEmail(_ email: String?) async -> Result<SetkaLoginVerificationEmailResult, SetkaAPIError>
    func verifyLoginCode(_ code: String) async -> Result<SetkaLoginVerificationResult, SetkaAPIError>
    func completeLoginFallback(method: SetkaLoginVerificationFallbackMethod, recoveryKey: String?) async -> Result<SetkaLoginVerificationResult, SetkaAPIError>
    func storeRecoveryKey(_ recoveryKey: String) async -> Result<SetkaLoginRecoveryStoreResult, SetkaAPIError>
    func fetchRecoveryKey() async -> Result<SetkaLoginRecoveryBackupResult, SetkaAPIError>
    func deleteRecoveryKey() async -> Result<SetkaLoginRecoveryDeleteResult, SetkaAPIError>

    /// Channels
    func getPublicChannels(limit: Int, since: String?, query: String?) async -> Result<SetkaPublicChannelsPage, SetkaAPIError>
    func publishChannel(roomID: String, categoryID: String?) async -> Result<Void, SetkaAPIError>
    func unpublishChannel(roomID: String) async -> Result<Void, SetkaAPIError>
    func subscribeToChannel(roomID: String) async -> Result<Void, SetkaAPIError>
    func unsubscribeFromChannel(roomID: String) async -> Result<Void, SetkaAPIError>

    /// Feed
    func getFeed(mode: SetkaFeedMode, limit: Int, since: String?, query: String?) async -> Result<SetkaFeedPage, SetkaAPIError>
    func searchFeedPosts(query: String, limit: Int, since: String?) async -> Result<SetkaFeedPage, SetkaAPIError>
    func getFeedCategories() async -> Result<[SetkaFeedCategory], SetkaAPIError>
    func toggleFeedPostLike(eventID: String) async -> Result<SetkaFeedLikeResult, SetkaAPIError>
    func recordFeedPostView(eventID: String) async -> Result<Int, SetkaAPIError>

    /// Bot client API (Setka Bot SDK protocol)
    func getBotCommands(botUserID: String) async -> Result<[SetkaBotCommand], SetkaAPIError>
    func relayBotMessage(botUserID: String, eventID: String, text: String) async -> Result<Void, SetkaAPIError>
}

extension SetkaAPIServiceProtocol {
    func getPublicChannels(limit: Int, since: String?) async -> Result<SetkaPublicChannelsPage, SetkaAPIError> {
        await getPublicChannels(limit: limit, since: since, query: nil)
    }

    func requestMsisdnToken(phoneNumber: String, sendAttempt: Int, clientSecret: String) async -> Result<(String, SetkaTokenResult), SetkaAPIError> {
        await requestMsisdnToken(phoneNumber: phoneNumber, sendAttempt: sendAttempt, clientSecret: clientSecret, country: "", email: nil)
    }
}

final class SetkaAPIService: SetkaAPIServiceProtocol {
    private let clientProxy: ClientProxyProtocol

    init(clientProxy: ClientProxyProtocol) {
        self.clientProxy = clientProxy
    }

    private func encodedUserID() -> String {
        SetkaContactHelper.matrixPathSegment(clientProxy.userID)
    }

    private func request(method: String, path: String, body: Data? = nil, contentType: String? = nil) async -> Result<Data, SetkaAPIError> {
        let result = await clientProxy.executeAuthenticatedRequest(method: method, path: path, body: body, contentType: contentType ?? "application/json")
        switch result {
        case .success(let data):
            return .success(data)
        case .failure(let proxyError):
            if case .sdkError(let error) = proxyError,
               let nsError = error as NSError?,
               nsError.domain == "SetkaAPI" {
                let details = (nsError.userInfo[NSLocalizedDescriptionKey] as? String) ?? nsError.localizedDescription
                return .failure(.httpError(nsError.code, details))
            }
            if case .sdkError(let error) = proxyError {
                return .failure(.networkError(error))
            }
            return .failure(.networkError(NSError(domain: "SetkaAPI",
                                                  code: 0,
                                                  userInfo: [NSLocalizedDescriptionKey: Self.clientProxyErrorDescription(proxyError)])))
        }
    }

    private static func clientProxyErrorDescription(_ error: ClientProxyError) -> String {
        switch error {
        case .invalidResponse:
            return "Сервер вернул некорректный ответ"
        case .forbiddenAccess:
            return "Доступ запрещен"
        case .invalidServerName:
            return "Неверное имя сервера"
        case .invalidMedia:
            return "Неверный медиафайл"
        case .failedResolvingRoomAlias:
            return "Не удалось разрешить алиас комнаты"
        case .failedRetrievingUserIdentity:
            return "Не удалось получить данные пользователя"
        case .failedUploadingMedia:
            return "Не удалось загрузить медиафайл"
        case .roomPreviewIsPrivate:
            return "Приватная комната недоступна для предпросмотра"
        case .roomNotInLocalStore:
            return "Комната не найдена в локальном хранилище"
        case .invalidInvite:
            return "Некорректное приглашение"
        case .sdkError(let underlyingError):
            return underlyingError.localizedDescription
        }
    }

    private func requestJSON<T: Decodable>(_ type: T.Type, method: String, path: String, body: Data? = nil) async -> Result<T, SetkaAPIError> {
        let result = await request(method: method, path: path, body: body)
        return result.flatMap { data in
            let payload = data.isEmpty ? Data("{}".utf8) : data
            do {
                return try .success(JSONDecoder().decode(T.self, from: payload))
            } catch {
                MXLog.error("Setka API decode failed (\(method) \(path)): \(error)")
                return .failure(.decodingError(error))
            }
        }
    }

    // MARK: - Setka Profile

    func getSetkaProfile(for userID: String, isOwnUser: Bool) async -> Result<SetkaProfile, SetkaAPIError> {
        let encoded = SetkaContactHelper.matrixPathSegment(userID)

        if isOwnUser {
            let path = "/_matrix/client/v3/user/\(encoded)/setka_profile"
            switch await requestJSON(SetkaProfile.self, method: "GET", path: path) {
            case .success(let profile):
                return .success(profile.normalized())
            case .failure(.httpError(404, _)):
                return .success(SetkaProfile())
            case .failure(let error):
                return .failure(error)
            }
        }

        // Public extras: GET /profile/{id}/setka_profile (setka_profile.py).
        // Some homeservers only expose the wrapped admin-style route — fall back to it on 404/empty.
        let publicPath = "/_matrix/client/v3/profile/\(encoded)/setka_profile"
        switch await requestJSON(SetkaProfile.self, method: "GET", path: publicPath) {
        case .success(let profile) where profile.hasProfileDecorations:
            return .success(profile.normalized())
        case .success(let profile):
            if case .success(let richer) = await fetchStructuredSetkaProfile(userID: userID),
               richer.hasProfileDecorations {
                MXLog.info("Setka profile for \(userID): public empty, using structured endpoint")
                return .success(richer)
            }
            MXLog.info("Setka profile for \(userID): public returned no decorations")
            return .success(profile.normalized())
        case .failure(.httpError(404, _)):
            MXLog.info("Setka profile for \(userID): public 404, trying structured endpoint")
            switch await fetchStructuredSetkaProfile(userID: userID) {
            case .success(let richer):
                return .success(richer)
            case .failure:
                return .success(SetkaProfile())
            }
        case .failure(let error):
            if case .success(let richer) = await fetchStructuredSetkaProfile(userID: userID) {
                MXLog.info("Setka profile for \(userID): public failed (\(error)), using structured endpoint")
                return .success(richer)
            }
            return .failure(error)
        }
    }

    /// GET /_matrix/client/v3/setka/users/{id}/profile → `{ "user_id", "profile": {…} }`
    private func fetchStructuredSetkaProfile(userID: String) async -> Result<SetkaProfile, SetkaAPIError> {
        let encoded = SetkaContactHelper.matrixPathSegment(userID)
        let path = "/_matrix/client/v3/setka/users/\(encoded)/profile"
        switch await requestJSON(SetkaStructuredProfileResponse.self, method: "GET", path: path) {
        case .success(let response):
            return .success(response.profile.normalized())
        case .failure(let error):
            return .failure(error)
        }
    }

    func updateSetkaProfile(_ profile: SetkaProfileUpdate) async -> Result<SetkaProfile, SetkaAPIError> {
        let path = "/_matrix/client/v3/user/\(encodedUserID())/setka_profile"
        do {
            let body = try JSONEncoder().encode(profile)
            switch await requestJSON(SetkaProfile.self, method: "PUT", path: path, body: body) {
            case .success(let updated):
                return .success(updated.normalized())
            case .failure(let error):
                return .failure(error)
            }
        } catch {
            return .failure(.networkError(error))
        }
    }

    // MARK: - Setka Plus Subscription

    func getSubscription() async -> Result<SetkaPlusSubscription?, SetkaAPIError> {
        let path = "/_matrix/client/v3/user/\(encodedUserID())/setka_plus/subscription"
        return await requestJSON(SetkaPlusSubscription?.self, method: "GET", path: path)
    }

    func getPlans() async -> Result<[SetkaPlusPlan], SetkaAPIError> {
        await getPlansCatalog().map(\.plans)
    }

    func getPlansCatalog() async -> Result<SetkaPlusCatalog, SetkaAPIError> {
        let path = "/_matrix/client/v3/user/\(encodedUserID())/setka_plus/plans"
        return await requestJSON(SetkaPlansCatalogResponse.self, method: "GET", path: path).map { $0.toCatalog() }
    }

    func getCheckoutConfig() async -> Result<SetkaPlusCheckoutConfig, SetkaAPIError> {
        let path = "/_matrix/client/v3/user/\(encodedUserID())/setka_plus/config"
        let result = await requestJSON(SetkaPlusCheckoutConfigResponse.self, method: "GET", path: path).map { $0.toDomain() }
        if case .success = result {
            return result
        }
        return await getPlansCatalog().map(\.checkoutConfig)
    }

    func redeemVoucher(code: String) async -> Result<SetkaPlusVoucherRedemption, SetkaAPIError> {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(.httpError(400, "Voucher code is empty"))
        }
        let path = "/_matrix/client/v3/user/\(encodedUserID())/setka_plus/vouchers/redeem"
        do {
            let body = try JSONEncoder().encode(["code": trimmed])
            return await requestJSON(SetkaPlusVoucherRedeemResponse.self, method: "POST", path: path, body: body).map { $0.toDomain() }
        } catch {
            return .failure(.networkError(error))
        }
    }

    func createPayment(plan: SetkaPlusPlan) async -> Result<SetkaPlusPaymentRequest, SetkaAPIError> {
        let path = "/_matrix/client/v3/user/\(encodedUserID())/setka_plus/payments/payanyway/create"
        do {
            let body = try JSONEncoder().encode(SetkaCreatePaymentBody(amount: plan.priceRub, description: plan.name, planId: plan.id))
            return await requestJSON(SetkaPlusPaymentRequest.self, method: "POST", path: path, body: body)
        } catch {
            return .failure(.networkError(error))
        }
    }

    func getPaymentStatus(paymentID: String) async -> Result<SetkaPlusPayment, SetkaAPIError> {
        let trimmedID = paymentID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty else {
            return .failure(.httpError(400, "Payment id is empty"))
        }
        let encodedID = trimmedID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? trimmedID
        let path = "/_matrix/client/v3/user/\(encodedUserID())/setka_plus/payments/\(encodedID)"
        return await requestJSON(SetkaPlusPaymentStatusResponse.self, method: "GET", path: path).map { $0.toDomain(fallbackPaymentID: trimmedID) }
    }

    // MARK: - Sticker Packs

    func getStickerPacks() async -> Result<[SetkaStickerPack], SetkaAPIError> {
        let path = "/_matrix/client/v3/user/\(encodedUserID())/setka_plus/sticker_packs"
        let result: Result<SetkaPacksResponse, SetkaAPIError> = await requestJSON(SetkaPacksResponse.self, method: "GET", path: path)
        return result.map { response in
            response.packs
                .map(SetkaManagedEmojiPackIDs.resolving)
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }

    func createStickerPack(name: String, kind: SetkaPackKind) async -> Result<SetkaStickerPack, SetkaAPIError> {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if kind == .emoji {
            return await createEmojiPack(name: trimmedName)
        }
        return await postPack(name: trimmedName, kind: kind.rawValue, type: nil)
    }

    /// Homeserver currently rejects `kind=emoji` (`M_FORBIDDEN` / “Emoji pack management is not available.”).
    /// Create with `type=emoji`. Never finish by writing a plain sticker pack: that is what reclassified emoji packs.
    private func createEmojiPack(name: String) async -> Result<SetkaStickerPack, SetkaAPIError> {
        let emojiKindResult = await postPack(name: name, kind: "emoji", type: "emoji")
        if case .success(let pack) = emojiKindResult {
            return .success(adoptingEmojiKind(pack))
        }
        if case .failure(let error) = emojiKindResult, !isRetryableEmojiPackWrite(error) {
            return emojiKindResult
        }

        switch await postPack(name: name, kind: nil, type: "emoji") {
        case .success(let pack):
            return .success(adoptingEmojiKind(pack))
        case .failure:
            break
        }

        switch await postPack(name: name, kind: "sticker", type: "emoji") {
        case .success(let pack):
            return .success(adoptingEmojiKind(pack))
        case .failure(let error):
            return .failure(error)
        }
    }

    private func postPack(name: String, kind: String?, type: String?) async -> Result<SetkaStickerPack, SetkaAPIError> {
        let path = "/_matrix/client/v3/user/\(encodedUserID())/setka_plus/sticker_packs"
        do {
            let body = try JSONEncoder().encode(SetkaCreatePackBody(name: name, kind: kind, type: type))
            return await requestJSON(SetkaStickerPack.self, method: "POST", path: path, body: body)
        } catch {
            return .failure(.networkError(error))
        }
    }

    private func isRetryableEmojiPackWrite(_ error: SetkaAPIError) -> Bool {
        switch error {
        case .httpError(let code, _):
            return code == 400 || code == 403 || code == 422
        default:
            return false
        }
    }

    func saveStickerPack(_ pack: SetkaStickerPack) async -> Result<SetkaStickerPack, SetkaAPIError> {
        if pack.kind == .sticker {
            return await putPack(pack, kind: pack.kind.rawValue, type: nil)
        }

        // Remember before the request. A contents-only write used to come back as a sticker pack,
        // and the list id has to stay emoji even when that response is still in flight.
        SetkaManagedEmojiPackIDs.remember(pack.id)

        switch await putPack(pack, kind: "emoji", type: "emoji") {
        case .success(let saved):
            return .success(adoptingEmojiKind(saved, submittedID: pack.id))
        case .failure(let error) where isRetryableEmojiPackWrite(error):
            break
        case .failure(let error):
            return .failure(error)
        }

        switch await putPack(pack, kind: nil, type: "emoji") {
        case .success(let saved):
            return .success(adoptingEmojiKind(saved, submittedID: pack.id))
        case .failure(let error) where isRetryableEmojiPackWrite(error):
            break
        case .failure(let error):
            return .failure(error)
        }

        // Do not fall back to kind=sticker. That write is what turned emoji packs into sticker packs.
        return await putPack(pack, kind: nil, type: nil).map { adoptingEmojiKind($0, submittedID: pack.id) }
    }

    private func putPack(_ pack: SetkaStickerPack, kind: String?, type: String?) async -> Result<SetkaStickerPack, SetkaAPIError> {
        let path = "/_matrix/client/v3/user/\(encodedUserID())/setka_plus/sticker_packs/\(pack.id)"
        do {
            let body = try JSONEncoder().encode(SetkaSavePackBody(name: pack.name.trimmingCharacters(in: .whitespacesAndNewlines),
                                                                  kind: kind,
                                                                  type: type,
                                                                  stickers: pack.stickers,
                                                                  iconMxcUrl: pack.iconMxcUrl))
            let result = await requestJSON(SetkaStickerPack.self, method: "PUT", path: path, body: body)
            return result.map { normalizeSavedPackResponse($0, using: pack) }
        } catch {
            return .failure(.networkError(error))
        }
    }

    private func adoptingEmojiKind(_ pack: SetkaStickerPack, submittedID: String? = nil) -> SetkaStickerPack {
        let emojiPack = pack.kind == .emoji ? pack : pack.withKind(.emoji)
        SetkaManagedEmojiPackIDs.remember(emojiPack.id)
        if let submittedID {
            SetkaManagedEmojiPackIDs.remember(submittedID)
        }
        return emojiPack
    }

    private func normalizeSavedPackResponse(_ responsePack: SetkaStickerPack, using submittedPack: SetkaStickerPack) -> SetkaStickerPack {
        var normalized = responsePack
        if normalized.iconMxcUrl?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true,
           let submittedIcon = submittedPack.iconMxcUrl,
           !submittedIcon.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            normalized.iconMxcUrl = submittedIcon
        }
        if normalized.stickers.isEmpty, !submittedPack.stickers.isEmpty {
            normalized.stickers = submittedPack.stickers
        }
        return normalized
    }

    func deleteStickerPack(packID: String) async -> Result<Void, SetkaAPIError> {
        let path = "/_matrix/client/v3/user/\(encodedUserID())/setka_plus/sticker_packs/\(packID)"
        let result = await request(method: "DELETE", path: path).map { _ in () }
        if case .success = result {
            SetkaManagedEmojiPackIDs.forget(packID)
        }
        return result
    }

    func shareStickerPack(packID: String) async -> Result<String, SetkaAPIError> {
        let path = "/_matrix/client/v3/user/\(encodedUserID())/setka_plus/sticker_packs/\(packID)/share"
        let result: Result<SetkaSharePackResponse, SetkaAPIError> = await requestJSON(SetkaSharePackResponse.self, method: "POST", path: path)
        return result.map { !$0.url.isEmpty ? $0.url : $0.token }
    }

    func resolveSharedPack(token: String) async -> Result<SetkaStickerPack, SetkaAPIError> {
        let path = "/_matrix/client/v3/user/\(encodedUserID())/setka_plus/shared_packs/\(SetkaContactHelper.matrixPathSegment(token))"
        let result: Result<SetkaSharedPackResponse, SetkaAPIError> = await requestJSON(SetkaSharedPackResponse.self, method: "GET", path: path)
        return result.map { SetkaManagedEmojiPackIDs.resolving($0.pack) }
    }

    func importSharedPack(token: String) async -> Result<SetkaStickerPack, SetkaAPIError> {
        let path = "/_matrix/client/v3/user/\(encodedUserID())/setka_plus/shared_packs/\(SetkaContactHelper.matrixPathSegment(token))/import"
        return await requestJSON(SetkaStickerPack.self, method: "POST", path: path).map(SetkaManagedEmojiPackIDs.resolving)
    }

    // MARK: - Privacy

    func getPrivacy() async -> Result<SetkaPrivacy, SetkaAPIError> {
        let path = "/_matrix/client/v3/user/\(encodedUserID())/setka_privacy"
        let result: Result<SetkaPrivacy, SetkaAPIError> = await requestJSON(SetkaPrivacy.self, method: "GET", path: path)
        switch result {
        case .success(let privacy):
            return .success(privacy)
        case .failure(.httpError(404, _)):
            return .success(SetkaPrivacy(discoverableEmail: false,
                                         discoverableMsisdn: false,
                                         emailVisibility: .everyone,
                                         phoneVisibility: .everyone,
                                         lastSeenVisibility: .everyone,
                                         callVisibility: .everyone))
        case .failure(let error):
            return .failure(error)
        }
    }

    func setPrivacy(_ privacy: SetkaPrivacyUpdate) async -> Result<SetkaPrivacy, SetkaAPIError> {
        let path = "/_matrix/client/v3/user/\(encodedUserID())/setka_privacy"
        do {
            let body = try JSONEncoder().encode(privacy)
            let result: Result<SetkaPrivacy, SetkaAPIError> = await requestJSON(SetkaPrivacy.self, method: "PUT", path: path, body: body)
            return result
        } catch {
            return .failure(.networkError(error))
        }
    }

    // MARK: - ThreePID Management

    func getThreePids() async -> Result<[SetkaThreePid], SetkaAPIError> {
        let path = "/_matrix/client/v3/account/3pid"
        let result: Result<SetkaThreePidsResponse, SetkaAPIError> = await requestJSON(SetkaThreePidsResponse.self, method: "GET", path: path)
        return result.map(\.threepids)
    }

    func suggestedAccountEmail() async -> String? {
        guard case .success(let profile) = await getSetkaProfile(for: clientProxy.userID, isOwnUser: true) else { return nil }
        let email = profile.email?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let email, !email.isEmpty else { return nil }
        return email
    }

    func requestEmailToken(email: String, sendAttempt: Int, clientSecret: String) async -> Result<(String, SetkaTokenResult), SetkaAPIError> {
        // The stock Matrix route is not mounted (`M_UNRECOGNIZED`). Setka sends the code itself.
        let path = "/_matrix/client/v3/setka/3pid/email/requestToken"
        do {
            let body = try JSONEncoder().encode(SetkaRequestEmailTokenBody(clientSecret: clientSecret, email: email, sendAttempt: sendAttempt))
            let result = await request(method: "POST", path: path, body: body)
            return result.flatMap { data in
                guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tokenResult = SetkaTokenResult(from: json) else {
                    return .failure(.decodingError(NSError(domain: "SetkaAPI", code: 0)))
                }
                return .success((clientSecret, tokenResult))
            }
        } catch {
            return .failure(.networkError(error))
        }
    }

    func requestMsisdnToken(phoneNumber: String, sendAttempt: Int, clientSecret: String, country: String = "", email: String? = nil) async -> Result<(String, SetkaTokenResult), SetkaAPIError> {
        let path = "/_matrix/client/v3/setka/3pid/msisdn/requestTokenEmail"
        do {
            let body = try JSONEncoder().encode(SetkaRequestMsisdnTokenBody(clientSecret: clientSecret,
                                                                            phoneNumber: phoneNumber,
                                                                            sendAttempt: sendAttempt,
                                                                            country: country,
                                                                            email: email))
            let result = await request(method: "POST", path: path, body: body)
            return result.flatMap { data in
                guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tokenResult = SetkaTokenResult(from: json) else {
                    return .failure(.decodingError(NSError(domain: "SetkaAPI", code: 0)))
                }
                return .success((clientSecret, tokenResult))
            }
        } catch {
            return .failure(.networkError(error))
        }
    }

    func submitEmailToken(sid: String, clientSecret: String, token: String) async -> Result<Void, SetkaAPIError> {
        let path = "/_matrix/client/v3/setka/3pid/email/submit_token"
        do {
            let body = try JSONEncoder().encode(SetkaSubmitTokenBody(clientSecret: clientSecret, sid: sid, token: token))
            return await request(method: "POST", path: path, body: body).map { _ in () }
        } catch {
            return .failure(.networkError(error))
        }
    }

    func submitMsisdnToken(sid: String, clientSecret: String, token: String) async -> Result<Void, SetkaAPIError> {
        let path = "/_matrix/client/v3/setka/3pid/msisdn/submit_token"
        do {
            let body = try JSONEncoder().encode(SetkaSubmitTokenBody(clientSecret: clientSecret, sid: sid, token: token))
            return await request(method: "POST", path: path, body: body).map { _ in () }
        } catch {
            return .failure(.networkError(error))
        }
    }

    func addThreePidWithPassword(sid: String, clientSecret: String, password: String) async -> Result<Void, SetkaAPIError> {
        let path = "/_matrix/client/v3/account/3pid/add"
        let auth: [String: Any] = [
            "type": "m.login.password",
            "identifier": ["type": "m.id.user", "user": clientProxy.userID],
            "password": password
        ]
        let body: [String: Any] = ["sid": sid, "client_secret": clientSecret, "auth": auth]
        guard let bodyData = try? JSONSerialization.data(withJSONObject: body) else {
            return .failure(.networkError(NSError(domain: "SetkaAPI", code: 0)))
        }
        let result = await request(method: "POST", path: path, body: bodyData)
        switch result {
        case .success:
            return .success(())
        case .failure(let error):
            if case .httpError(401, let details) = error,
               let data = details.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let flows = json["flows"] as? [[String: Any]],
               flows.contains(where: { $0["stages"] as? [String] == ["m.login.password"] }) {
                let auth: [String: Any] = [
                    "type": "m.login.password",
                    "identifier": ["type": "m.id.user", "user": clientProxy.userID],
                    "password": password
                ]
                let bodyWithSession: [String: Any] = ["sid": sid, "client_secret": clientSecret, "auth": auth]
                guard let bodyDataWithSession = try? JSONSerialization.data(withJSONObject: bodyWithSession) else {
                    return .failure(.networkError(NSError(domain: "SetkaAPI", code: 0)))
                }
                return await request(method: "POST", path: path, body: bodyDataWithSession).map { _ in () }
            }
            return .failure(error)
        }
    }

    func deleteThreePid(medium: String, address: String) async -> Result<Void, SetkaAPIError> {
        do {
            let body = try JSONEncoder().encode(SetkaDeleteThreePidBody(medium: medium, address: address))
            let setkaResult = await request(method: "POST", path: "/_matrix/client/v3/setka/3pid/delete", body: body).map { _ in () }
            if case .success = setkaResult { return setkaResult }
            if case .failure(.httpError(404, _)) = setkaResult {
                return await request(method: "POST", path: "/_matrix/client/v3/account/3pid/delete", body: body).map { _ in () }
            }
            return setkaResult
        } catch {
            return .failure(.networkError(error))
        }
    }

    func lookupMxid(medium: String, address: String) async -> Result<String?, SetkaAPIError> {
        do {
            let body = try JSONEncoder().encode(SetkaLookupBody(medium: medium, address: address))
            let result = await request(method: "POST", path: "/_matrix/client/v3/setka/3pid/lookup", body: body)
            return result.flatMap { data in
                guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    return .failure(.decodingError(NSError(domain: "SetkaAPI", code: 0)))
                }
                let mxid = (json["mxid"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                return .success(mxid)
            }
        } catch {
            return .failure(.networkError(error))
        }
    }

    // MARK: - Contact List

    func getContactList() async -> Result<[SetkaContact], SetkaAPIError> {
        let path = "/_matrix/client/v3/user/\(encodedUserID())/contact_list"
        let result: Result<SetkaContactListResponse, SetkaAPIError> = await requestJSON(SetkaContactListResponse.self, method: "GET", path: path)
        return result.map { response in
            response.rooms.map { roomID, value in
                SetkaContact(roomID: roomID, displayName: value.displayName, email: value.email, phone: value.phone)
            }.sorted {
                ($0.displayName ?? "").localizedCaseInsensitiveCompare($1.displayName ?? "") == .orderedAscending
            }
        }
    }

    func putContact(roomID: String, displayName: String?, email: String?, phone: String?) async -> Result<Void, SetkaAPIError> {
        let encodedRoomID = SetkaContactHelper.matrixPathSegment(roomID)
        let path = "/_matrix/client/v3/user/\(encodedUserID())/contact_list/rooms/\(encodedRoomID)"
        do {
            let body = try JSONEncoder().encode(SetkaContactBody(displayName: displayName, email: email, phone: phone))
            return await request(method: "PUT", path: path, body: body).map { _ in () }
        } catch {
            return .failure(.networkError(error))
        }
    }

    func deleteContact(roomID: String) async -> Result<Void, SetkaAPIError> {
        let encodedRoomID = SetkaContactHelper.matrixPathSegment(roomID)
        let path = "/_matrix/client/v3/user/\(encodedUserID())/contact_list/rooms/\(encodedRoomID)"
        return await request(method: "DELETE", path: path).map { _ in () }
    }

    // MARK: - Presence

    func getPresenceStatus(for userID: String) async -> Result<String?, SetkaAPIError> {
        let path = "/_matrix/client/v3/presence/\(SetkaContactHelper.matrixPathSegment(userID))/status"
        let result = await request(method: "GET", path: path)
        switch result {
        case .success(let data):
            guard let rawPayload = String(data: data, encoding: .utf8), !rawPayload.isEmpty else {
                return .failure(.decodingError(NSError(domain: "SetkaAPI", code: 0)))
            }
            return .success(rawPayload)
        case .failure(.httpError(404, _)):
            return .success(nil)
        case .failure(let error):
            return .failure(error)
        }
    }

    // MARK: - Media Upload

    func uploadMedia(data: Data, mimeType: String, filename: String) async -> Result<String, SetkaAPIError> {
        let encodedFilename = filename.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? filename
        let path = "/_matrix/media/v3/upload?filename=\(encodedFilename)"
        let result = await clientProxy.executeAuthenticatedRequest(method: "POST",
                                                                   path: path,
                                                                   body: data,
                                                                   contentType: mimeType)
        switch result {
        case .success(let responseData):
            guard let json = try? JSONSerialization.jsonObject(with: responseData) as? [String: Any],
                  let contentURI = json["content_uri"] as? String else {
                return .failure(.decodingError(NSError(domain: "SetkaAPI", code: 0)))
            }
            return .success(contentURI)
        case .failure(let error):
            return .failure(.networkError(error))
        }
    }

    // MARK: - Sticker Sending

    func sendSticker(eventType: String, content: [String: Any], roomID: String) async -> Result<Void, SetkaAPIError> {
        let encodedRoomID = SetkaContactHelper.matrixPathSegment(roomID)
        let encodedEventType = SetkaContactHelper.matrixPathSegment(eventType)
        let path = "/_matrix/client/v3/rooms/\(encodedRoomID)/send/\(encodedEventType)/\(UUID().uuidString)"
        do {
            let body = try JSONSerialization.data(withJSONObject: content)
            return await request(method: "PUT", path: path, body: body).map { _ in () }
        } catch {
            return .failure(.networkError(error))
        }
    }

    // MARK: - Login verification + S/Key

    func getLoginVerificationStatus() async -> Result<SetkaLoginVerificationStatus, SetkaAPIError> {
        let path = "/_matrix/client/v3/setka/login/status"
        return await requestJSON(SetkaLoginStatusResponse.self, method: "POST", path: path, body: Data("{}".utf8))
            .map { $0.toDomain() }
    }

    func sendLoginVerificationEmail(_ email: String?) async -> Result<SetkaLoginVerificationEmailResult, SetkaAPIError> {
        let path = "/_matrix/client/v3/setka/login/send_email"
        let body: Data
        if let email, !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            do {
                body = try JSONEncoder().encode(SetkaLoginSendEmailBody(email: email.trimmingCharacters(in: .whitespacesAndNewlines)))
            } catch {
                return .failure(.networkError(error))
            }
        } else {
            body = Data("{}".utf8)
        }
        return await requestJSON(SetkaLoginSendEmailResponse.self, method: "POST", path: path, body: body)
            .map { $0.toDomain() }
    }

    func verifyLoginCode(_ code: String) async -> Result<SetkaLoginVerificationResult, SetkaAPIError> {
        let path = "/_matrix/client/v3/setka/login/verify"
        do {
            let body = try JSONEncoder().encode(SetkaLoginVerifyBody(code: code))
            return await requestJSON(SetkaLoginResultResponse.self, method: "POST", path: path, body: body)
                .map { $0.toDomain() }
        } catch {
            return .failure(.networkError(error))
        }
    }

    func completeLoginFallback(method: SetkaLoginVerificationFallbackMethod, recoveryKey: String?) async -> Result<SetkaLoginVerificationResult, SetkaAPIError> {
        let path = "/_matrix/client/v3/setka/login/complete_fallback"
        do {
            let trimmedKey = recoveryKey?.trimmingCharacters(in: .whitespacesAndNewlines)
            let body = try JSONEncoder().encode(SetkaLoginFallbackBody(method: method.rawValue,
                                                                       recoveryKey: trimmedKey?.isEmpty == false ? trimmedKey : nil))
            return await requestJSON(SetkaLoginResultResponse.self, method: "POST", path: path, body: body)
                .map { $0.toDomain() }
        } catch {
            return .failure(.networkError(error))
        }
    }

    func storeRecoveryKey(_ recoveryKey: String) async -> Result<SetkaLoginRecoveryStoreResult, SetkaAPIError> {
        let path = "/_matrix/client/v3/setka/login/recovery/store"
        do {
            let body = try JSONEncoder().encode(SetkaLoginStoreRecoveryBody(recoveryKey: recoveryKey))
            return await requestJSON(SetkaLoginStoreRecoveryResponse.self, method: "POST", path: path, body: body)
                .map { $0.toDomain() }
        } catch {
            return .failure(.networkError(error))
        }
    }

    func fetchRecoveryKey() async -> Result<SetkaLoginRecoveryBackupResult, SetkaAPIError> {
        let path = "/_matrix/client/v3/setka/login/recovery/fetch"
        return await requestJSON(SetkaLoginFetchRecoveryResponse.self, method: "POST", path: path, body: Data("{}".utf8))
            .map { $0.toDomain() }
    }

    func deleteRecoveryKey() async -> Result<SetkaLoginRecoveryDeleteResult, SetkaAPIError> {
        let path = "/_matrix/client/v3/setka/login/recovery/delete"
        return await requestJSON(SetkaLoginDeleteRecoveryResponse.self, method: "POST", path: path, body: Data("{}".utf8))
            .map { $0.toDomain() }
    }

    // MARK: - Channels

    func getPublicChannels(limit: Int, since: String?, query: String?) async -> Result<SetkaPublicChannelsPage, SetkaAPIError> {
        var components = URLComponents()
        components.queryItems = [
            URLQueryItem(name: "limit", value: String(limit))
        ]
        if let since, !since.isEmpty {
            components.queryItems?.append(URLQueryItem(name: "since", value: since))
        }
        if let query, !query.isEmpty {
            components.queryItems?.append(URLQueryItem(name: "q", value: query))
        }
        let queryString = components.percentEncodedQuery.map { "?\($0)" } ?? ""
        let path = "/_matrix/client/v3/setka/channels/public\(queryString)"
        return await requestJSON(SetkaPublicChannelsPage.self, method: "GET", path: path)
    }

    func publishChannel(roomID: String, categoryID: String?) async -> Result<Void, SetkaAPIError> {
        let encoded = SetkaContactHelper.encodeMatrixPathSegment(roomID)
        let path = "/_matrix/client/v3/setka/channels/\(encoded)/publish"
        do {
            let body = try JSONEncoder().encode(SetkaChannelPublishBody(categoryID: categoryID))
            return await request(method: "POST", path: path, body: body).map { _ in () }
        } catch {
            return .failure(.networkError(error))
        }
    }

    func unpublishChannel(roomID: String) async -> Result<Void, SetkaAPIError> {
        let encoded = SetkaContactHelper.encodeMatrixPathSegment(roomID)
        let path = "/_matrix/client/v3/setka/channels/\(encoded)/publish"
        return await request(method: "DELETE", path: path).map { _ in () }
    }

    func subscribeToChannel(roomID: String) async -> Result<Void, SetkaAPIError> {
        let encoded = SetkaContactHelper.encodeMatrixPathSegment(roomID)
        let path = "/_matrix/client/v3/setka/channels/\(encoded)/subscribe"
        return await request(method: "POST", path: path, body: Data("{}".utf8)).map { _ in () }
    }

    func unsubscribeFromChannel(roomID: String) async -> Result<Void, SetkaAPIError> {
        let encoded = SetkaContactHelper.encodeMatrixPathSegment(roomID)
        let path = "/_matrix/client/v3/setka/channels/\(encoded)/subscribe"
        return await request(method: "DELETE", path: path).map { _ in () }
    }

    // MARK: - Feed

    func getFeed(mode: SetkaFeedMode, limit: Int, since: String?, query: String?) async -> Result<SetkaFeedPage, SetkaAPIError> {
        var components = URLComponents()
        components.queryItems = [
            URLQueryItem(name: "mode", value: mode.rawValue),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        if let since, !since.isEmpty {
            components.queryItems?.append(URLQueryItem(name: "since", value: since))
        }
        if let query, !query.isEmpty {
            components.queryItems?.append(URLQueryItem(name: "q", value: query))
        }
        let queryString = components.percentEncodedQuery.map { "?\($0)" } ?? ""
        let path = "/_matrix/client/v3/setka/feed\(queryString)"
        return await requestJSON(SetkaFeedPageResponse.self, method: "GET", path: path).map { $0.toDomain() }
    }

    func searchFeedPosts(query: String, limit: Int, since: String?) async -> Result<SetkaFeedPage, SetkaAPIError> {
        var components = URLComponents()
        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        if let since, !since.isEmpty {
            components.queryItems?.append(URLQueryItem(name: "since", value: since))
        }
        let queryString = components.percentEncodedQuery.map { "?\($0)" } ?? ""
        let path = "/_matrix/client/v3/setka/feed/search\(queryString)"
        return await requestJSON(SetkaFeedPageResponse.self, method: "GET", path: path).map { $0.toDomain() }
    }

    func getFeedCategories() async -> Result<[SetkaFeedCategory], SetkaAPIError> {
        let path = "/_matrix/client/v3/setka/feed/categories"
        return await requestJSON(SetkaFeedCategoriesResponse.self, method: "GET", path: path).map(\.categories)
    }

    func toggleFeedPostLike(eventID: String) async -> Result<SetkaFeedLikeResult, SetkaAPIError> {
        let encoded = SetkaContactHelper.encodeMatrixPathSegment(eventID)
        let path = "/_matrix/client/v3/setka/feed/posts/\(encoded)/like"
        return await requestJSON(SetkaFeedLikeResponse.self, method: "POST", path: path, body: Data("{}".utf8)).map { $0.toDomain() }
    }

    func recordFeedPostView(eventID: String) async -> Result<Int, SetkaAPIError> {
        let encoded = SetkaContactHelper.encodeMatrixPathSegment(eventID)
        let path = "/_matrix/client/v3/setka/feed/posts/\(encoded)/view"
        return await requestJSON(SetkaFeedViewResponse.self, method: "POST", path: path, body: Data("{}".utf8)).map(\.viewCount)
    }

    // MARK: - Bots

    func getBotCommands(botUserID: String) async -> Result<[SetkaBotCommand], SetkaAPIError> {
        var components = URLComponents()
        components.queryItems = [URLQueryItem(name: "bot_user_id", value: botUserID)]
        let queryString = components.percentEncodedQuery.map { "?\($0)" } ?? ""
        let path = "/_matrix/client/v3/setka/bot/commands\(queryString)"
        switch await requestJSON(SetkaBotCommandsResponse.self, method: "GET", path: path) {
        case .success(let response):
            return .success(response.domainCommands(botUserID: botUserID, botDisplayName: nil))
        case .failure(.httpError(404, _)):
            return .success([])
        case .failure(let error):
            return .failure(error)
        }
    }

    func relayBotMessage(botUserID: String, eventID: String, text: String) async -> Result<Void, SetkaAPIError> {
        let payload: [String: String] = [
            "bot_user_id": botUserID,
            "event_id": eventID,
            "text": text
        ]
        guard JSONSerialization.isValidJSONObject(payload),
              let body = try? JSONSerialization.data(withJSONObject: payload) else {
            return .failure(.invalidURL)
        }
        let path = "/_matrix/client/v3/setka/bot/message"
        switch await request(method: "POST", path: path, body: body) {
        case .success:
            return .success(())
        case .failure(.httpError(404, _)):
            return .success(())
        case .failure(let error):
            return .failure(error)
        }
    }
}
