//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

struct SetkaLoginVerificationStatus: Equatable {
    var required = false
    var verified = false
    var ip = ""
    var region = ""
    var expiresAt: Int64 = 0
    var emailAvailable = false
    var emailHint = ""
    var recoveryBackupAvailable = false
}

struct SetkaLoginVerificationEmailResult: Equatable {
    var sent = false
    var email = ""
}

enum SetkaLoginVerificationFallbackMethod: String {
    case emoji
    case recoveryKey = "recovery_key"
}

struct SetkaLoginVerificationResult: Equatable {
    var verified = false
    var method = ""
    var recoveryBackupAvailable = false
}

struct SetkaLoginRecoveryBackupResult: Equatable {
    var available = false
    var recoveryKey = ""
}

struct SetkaLoginRecoveryStoreResult: Equatable {
    var stored = false
}

struct SetkaLoginRecoveryDeleteResult: Equatable {
    var deleted = false
}

enum SetkaServerRecoverySyncState: Equatable {
    case unknown
    case checking
    case synced
    case serverBackupMissing
    case uploading
    case loginNotVerified
    case error
}

enum SetkaLoginRecoveryEvaluation: Equatable {
    /// Session already has local recovery and a server backup; skip emoji and key rotation.
    case proceedWithoutFreshKey
    /// Server key restored locally; publish a fresh key after login completes.
    case proceedWithFreshKey
    /// Server key missing or rejected; show emoji verification.
    case needsVerification
}

// MARK: - Codable wire types

struct SetkaLoginStatusResponse: Decodable {
    var required = false
    var verified = false
    var ip = ""
    var region = ""
    var expiresAt: Int64 = 0
    var emailAvailable = false
    var emailHint = ""
    var recoveryBackupAvailable = false

    enum CodingKeys: String, CodingKey {
        case required, verified, ip, region
        case expiresAt = "expires_at"
        case emailAvailable = "email_available"
        case emailHint = "email_hint"
        case recoveryBackupAvailable = "recovery_backup_available"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        required = try container.decodeIfPresent(Bool.self, forKey: .required) ?? false
        verified = try container.decodeIfPresent(Bool.self, forKey: .verified) ?? false
        ip = try container.decodeIfPresent(String.self, forKey: .ip) ?? ""
        region = try container.decodeIfPresent(String.self, forKey: .region) ?? ""
        expiresAt = try container.decodeIfPresent(Int64.self, forKey: .expiresAt) ?? 0
        emailAvailable = try container.decodeIfPresent(Bool.self, forKey: .emailAvailable) ?? false
        emailHint = try container.decodeIfPresent(String.self, forKey: .emailHint) ?? ""
        recoveryBackupAvailable = try container.decodeIfPresent(Bool.self, forKey: .recoveryBackupAvailable) ?? false
    }

    func toDomain() -> SetkaLoginVerificationStatus {
        .init(required: required,
              verified: verified,
              ip: ip,
              region: region,
              expiresAt: expiresAt,
              emailAvailable: emailAvailable,
              emailHint: emailHint,
              recoveryBackupAvailable: recoveryBackupAvailable)
    }
}

struct SetkaLoginSendEmailResponse: Decodable {
    var sent = false
    var email = ""

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sent = try container.decodeIfPresent(Bool.self, forKey: .sent) ?? false
        email = try container.decodeIfPresent(String.self, forKey: .email) ?? ""
    }

    enum CodingKeys: String, CodingKey {
        case sent, email
    }

    func toDomain() -> SetkaLoginVerificationEmailResult {
        .init(sent: sent, email: email)
    }
}

struct SetkaLoginResultResponse: Decodable {
    var verified = false
    var method = ""
    var recoveryBackupAvailable = false

    enum CodingKeys: String, CodingKey {
        case verified, method
        case recoveryBackupAvailable = "recovery_backup_available"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        verified = try container.decodeIfPresent(Bool.self, forKey: .verified) ?? false
        method = try container.decodeIfPresent(String.self, forKey: .method) ?? ""
        recoveryBackupAvailable = try container.decodeIfPresent(Bool.self, forKey: .recoveryBackupAvailable) ?? false
    }

    func toDomain() -> SetkaLoginVerificationResult {
        .init(verified: verified, method: method, recoveryBackupAvailable: recoveryBackupAvailable)
    }
}

struct SetkaLoginStoreRecoveryResponse: Decodable {
    var stored = false

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        stored = try container.decodeIfPresent(Bool.self, forKey: .stored) ?? false
    }

    enum CodingKeys: String, CodingKey {
        case stored
    }

    func toDomain() -> SetkaLoginRecoveryStoreResult {
        .init(stored: stored)
    }
}

struct SetkaLoginFetchRecoveryResponse: Decodable {
    var available = false
    var recoveryKey = ""

    enum CodingKeys: String, CodingKey {
        case available
        case recoveryKey = "recovery_key"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        available = try container.decodeIfPresent(Bool.self, forKey: .available) ?? false
        recoveryKey = try container.decodeIfPresent(String.self, forKey: .recoveryKey) ?? ""
    }

    func toDomain() -> SetkaLoginRecoveryBackupResult {
        .init(available: available, recoveryKey: recoveryKey)
    }
}

struct SetkaLoginDeleteRecoveryResponse: Decodable {
    var deleted = false

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        deleted = try container.decodeIfPresent(Bool.self, forKey: .deleted) ?? false
    }

    enum CodingKeys: String, CodingKey {
        case deleted
    }

    func toDomain() -> SetkaLoginRecoveryDeleteResult {
        .init(deleted: deleted)
    }
}

struct SetkaLoginVerifyBody: Encodable {
    let code: String
}

struct SetkaLoginFallbackBody: Encodable {
    let method: String
    let recoveryKey: String?

    enum CodingKeys: String, CodingKey {
        case method
        case recoveryKey = "recovery_key"
    }
}

struct SetkaLoginStoreRecoveryBody: Encodable {
    let recoveryKey: String

    enum CodingKeys: String, CodingKey {
        case recoveryKey = "recovery_key"
    }
}

struct SetkaLoginSendEmailBody: Encodable {
    let email: String
}
