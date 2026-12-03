//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

struct SetkaAppSettingsHook: AppSettingsHookProtocol {
    func configure(_ appSettings: AppSettings) -> AppSettings {
        appSettings.override(accountProviders: [SetkaServer.homeserverName],
                             allowOtherAccountProviders: false,
                             hideBrandChrome: appSettings.hideBrandChrome,
                             pushGatewayBaseURL: SetkaServer.pushGatewayURL,
                             oAuthRedirectURL: SetkaServer.oAuthRedirectURL,
                             websiteURL: appSettings.websiteURL,
                             logoURL: appSettings.logoURL,
                             copyrightURL: appSettings.copyrightURL,
                             acceptableUseURL: appSettings.acceptableUseURL,
                             privacyURL: appSettings.privacyURL,
                             encryptionURL: appSettings.encryptionURL,
                             deviceVerificationURL: appSettings.deviceVerificationURL,
                             chatBackupDetailsURL: appSettings.chatBackupDetailsURL,
                             identityPinningViolationDetailsURL: appSettings.identityPinningViolationDetailsURL,
                             historySharingDetailsURL: appSettings.historySharingDetailsURL,
                             elementWebHosts: ["web.setka-matrix.ru", SetkaServer.shareHost, SetkaServer.homeserverName, SetkaServer.legacyHomeserverName],
                             accountProvisioningHost: appSettings.accountProvisioningHost,
                             bugReportApplicationID: appSettings.bugReportApplicationID,
                             analyticsTermsURL: appSettings.analyticsTermsURL,
                             mapTilerConfiguration: AppSettings.bundledMapTilerConfiguration)
        appSettings.setCustomPusherAppID(SetkaServer.pushPusherAppID)
        SetkaCustomizationStore.shared.migrateThemeMode(into: appSettings)
        return appSettings
    }
}
