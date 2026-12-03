//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

/// Client for Setka Lite alternate-sync endpoints (`/_matrix/client/v3/setka_lite/*`).
final class SetkaLiteAPIClient {
    private let clientProxy: ClientProxyProtocol

    init(clientProxy: ClientProxyProtocol) {
        self.clientProxy = clientProxy
    }

    func fetchConfig() async -> Result<SetkaLiteConfig, SetkaAPIError> {
        await requestJSON(SetkaLiteConfig.self, path: "/_matrix/client/v3/setka_lite/config")
    }

    func ping() async -> Result<TimeInterval, SetkaAPIError> {
        let started = Date()
        switch await requestData(path: "/_matrix/client/v3/setka_lite/ping") {
        case .success:
            return .success(Date().timeIntervalSince(started) * 1000)
        case .failure(let error):
            return .failure(error)
        }
    }

    func probe(size: Int = 16_384) async -> Result<SetkaLiteProbeResult, SetkaAPIError> {
        let started = Date()
        switch await requestData(path: "/_matrix/client/v3/setka_lite/probe?size=\(size)") {
        case .success(let data):
            let elapsedMs = max(Date().timeIntervalSince(started) * 1000, 1)
            let kbps = (Double(data.count) * 8.0) / elapsedMs
            return .success(.init(rttMs: elapsedMs, throughputKbps: kbps))
        case .failure(let error):
            return .failure(error)
        }
    }

    func fetchRooms(limit: Int, since: String?) async -> Result<SetkaLiteRoomsPage, SetkaAPIError> {
        var path = "/_matrix/client/v3/setka_lite/rooms?limit=\(limit)"
        if let since, !since.isEmpty {
            path += "&since=\(since.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? since)"
        }
        return await requestJSON(SetkaLiteRoomsPage.self, path: path)
    }

    func fetchRoomEvents(roomID: String, limit: Int, before: String?) async -> Result<SetkaLiteEventsPage, SetkaAPIError> {
        let encodedRoom = SetkaContactHelper.encodeMatrixPathSegment(roomID)
        var path = "/_matrix/client/v3/setka_lite/rooms/\(encodedRoom)/events?limit=\(limit)"
        if let before, !before.isEmpty {
            path += "&before=\(before.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? before)"
        }
        return await requestJSON(SetkaLiteEventsPage.self, path: path)
    }

    private func requestData(path: String) async -> Result<Data, SetkaAPIError> {
        switch await clientProxy.executeAuthenticatedRequest(method: "GET", path: path, body: nil, contentType: nil) {
        case .success(let data):
            return .success(data)
        case .failure(let error):
            return .failure(.networkError(error))
        }
    }

    private func requestJSON<T: Decodable>(_ type: T.Type, path: String) async -> Result<T, SetkaAPIError> {
        switch await requestData(path: path) {
        case .success(let data):
            do {
                return .success(try JSONDecoder().decode(T.self, from: data.isEmpty ? Data("{}".utf8) : data))
            } catch {
                return .failure(.decodingError(error))
            }
        case .failure(let error):
            return .failure(error)
        }
    }
}
