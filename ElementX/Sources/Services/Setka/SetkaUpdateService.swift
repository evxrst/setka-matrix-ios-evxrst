//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum SetkaUpdateService {
    static func checkForUpdate() async -> SetkaUpdateInfo? {
        guard let url = SetkaServer.updateManifestRequestURL() else { return nil }

        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15

        do {
            let (data, response) = try await SetkaTrafficURLSession.makeSession().data(for: request)
            guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
                return nil
            }

            let manifest = try JSONDecoder().decode(SetkaUpdateManifest.self, from: data)
            let installedVersionName = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
            let installedVersionCode = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0

            guard manifest.shouldOfferUpdate(installedVersionCode: installedVersionCode,
                                             installedVersionName: installedVersionName) else {
                return nil
            }

            return SetkaUpdateInfo(manifest: manifest,
                                   updateURL: manifest.resolvedUpdateURL())
        } catch {
            MXLog.info("Setka update check failed: \(error)")
            return nil
        }
    }
}
