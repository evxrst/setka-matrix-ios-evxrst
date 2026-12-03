//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

struct SetkaContactSearchResult: Equatable, Identifiable {
    let userID: String
    let displayName: String?
    let avatarURL: URL?

    var id: String { userID }
}

/// Resolves users by Matrix ID, display name, email, or phone — matching Android `onSearchUsers`.
@MainActor
final class SetkaContactSearchService {
    private let setkaAPIService: SetkaAPIServiceProtocol
    private let clientProxy: ClientProxyProtocol
    private let userDiscoveryService: UserDiscoveryServiceProtocol
    /// Successful 3PID lookups (including "not on Setka") so repeated phonebook syncs stay cheap.
    private var lookupCache: [String: SetkaContactSearchResult?] = [:]

    init(setkaAPIService: SetkaAPIServiceProtocol, clientProxy: ClientProxyProtocol) {
        self.setkaAPIService = setkaAPIService
        self.clientProxy = clientProxy
        userDiscoveryService = UserDiscoveryService(clientProxy: clientProxy)
    }

    func searchUsers(query: String) async -> [SetkaContactSearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return [] }

        if let medium = SetkaContactHelper.lookupMedium(for: trimmed) {
            switch await setkaAPIService.lookupMxid(medium: medium, address: trimmed) {
            case .success(let mxid?) where !mxid.isEmpty:
                return await profileResults(for: mxid)
            case .success:
                return []
            case .failure:
                return []
            }
        }

        switch await userDiscoveryService.searchProfiles(with: trimmed) {
        case .success(let profiles):
            return profiles.map {
                SetkaContactSearchResult(userID: $0.userID, displayName: $0.displayName, avatarURL: $0.avatarURL)
            }
        case .failure:
            return []
        }
    }

    /// Resolves a single email/phone. Returns `.success(nil)` when the address isn't registered.
    func lookupUser(address: String) async -> Result<SetkaContactSearchResult?, SetkaAPIError> {
        if let cached = lookupCache[address] {
            return .success(cached)
        }
        guard let medium = SetkaContactHelper.lookupMedium(for: address) else { return .success(nil) }

        switch await setkaAPIService.lookupMxid(medium: medium, address: address) {
        case .success(let mxid?) where !mxid.isEmpty:
            let user = await profileResults(for: mxid).first
            lookupCache[address] = user
            return .success(user)
        case .success:
            lookupCache[address] = .some(nil)
            return .success(nil)
        case .failure(let error):
            return .failure(error)
        }
    }

    private func profileResults(for userID: String) async -> [SetkaContactSearchResult] {
        switch await clientProxy.profile(for: userID) {
        case .success(let profile):
            return [SetkaContactSearchResult(userID: profile.userID, displayName: profile.displayName, avatarURL: profile.avatarURL)]
        case .failure:
            return [SetkaContactSearchResult(userID: userID, displayName: nil, avatarURL: nil)]
        }
    }
}
