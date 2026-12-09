//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum SetkaVisibility: String, Codable, CaseIterable {
    case everyone
    case contacts
    case nobody

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = SetkaVisibility(rawValue: raw) ?? .everyone
    }

    var displayName: String {
        switch self {
        case .everyone: "Все"
        case .contacts: "Контакты"
        case .nobody: "Никто"
        }
    }
}

struct SetkaPrivacy: Codable, Equatable {
    var discoverableEmail: Bool
    var discoverableMsisdn: Bool
    var emailVisibility: SetkaVisibility
    var phoneVisibility: SetkaVisibility
    var lastSeenVisibility: SetkaVisibility
    var callVisibility: SetkaVisibility

    enum CodingKeys: String, CodingKey {
        case discoverableEmail = "discoverable_email"
        case discoverableMsisdn = "discoverable_msisdn"
        case emailVisibility = "email_visibility"
        case phoneVisibility = "phone_visibility"
        case lastSeenVisibility = "last_seen_visibility"
        case callVisibility = "call_visibility"
    }

    init(discoverableEmail: Bool,
         discoverableMsisdn: Bool,
         emailVisibility: SetkaVisibility,
         phoneVisibility: SetkaVisibility,
         lastSeenVisibility: SetkaVisibility,
         callVisibility: SetkaVisibility = .everyone) {
        self.discoverableEmail = discoverableEmail
        self.discoverableMsisdn = discoverableMsisdn
        self.emailVisibility = emailVisibility
        self.phoneVisibility = phoneVisibility
        self.lastSeenVisibility = lastSeenVisibility
        self.callVisibility = callVisibility
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        discoverableEmail = try container.decodeIfPresent(Bool.self, forKey: .discoverableEmail) ?? false
        discoverableMsisdn = try container.decodeIfPresent(Bool.self, forKey: .discoverableMsisdn) ?? false
        emailVisibility = try container.decodeIfPresent(SetkaVisibility.self, forKey: .emailVisibility) ?? .everyone
        phoneVisibility = try container.decodeIfPresent(SetkaVisibility.self, forKey: .phoneVisibility) ?? .everyone
        lastSeenVisibility = try container.decodeIfPresent(SetkaVisibility.self, forKey: .lastSeenVisibility) ?? .everyone
        callVisibility = try container.decodeIfPresent(SetkaVisibility.self, forKey: .callVisibility) ?? .everyone
    }
}

struct SetkaPrivacyUpdate: Codable {
    var discoverableEmail: Bool?
    var discoverableMsisdn: Bool?
    var emailVisibility: SetkaVisibility?
    var phoneVisibility: SetkaVisibility?
    var lastSeenVisibility: SetkaVisibility?
    var callVisibility: SetkaVisibility?

    enum CodingKeys: String, CodingKey {
        case discoverableEmail = "discoverable_email"
        case discoverableMsisdn = "discoverable_msisdn"
        case emailVisibility = "email_visibility"
        case phoneVisibility = "phone_visibility"
        case lastSeenVisibility = "last_seen_visibility"
        case callVisibility = "call_visibility"
    }
}

enum SetkaThreePidMedium: String, Codable {
    case email
    case msisdn
}

struct SetkaThreePid: Codable, Equatable, Hashable, Identifiable {
    let medium: SetkaThreePidMedium
    let address: String

    var id: String {
        "\(medium.rawValue):\(address)"
    }
}

struct SetkaThreePidsResponse: Codable {
    let threepids: [SetkaThreePid]
}

struct SetkaTokenResult: Codable {
    let sid: String
    let msisdn: String?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sid = try container.decode(String.self, forKey: .sid)
        msisdn = try container.decodeIfPresent(String.self, forKey: .msisdn)
    }

    init(sid: String, msisdn: String? = nil) {
        self.sid = sid
        self.msisdn = msisdn
    }

    init?(from json: [String: Any]) {
        guard let sid = json["sid"] as? String else { return nil }
        self.sid = sid
        msisdn = json["msisdn"] as? String
    }
}

struct SetkaRequestEmailTokenBody: Codable {
    let clientSecret: String
    let email: String
    let sendAttempt: Int

    enum CodingKeys: String, CodingKey {
        case email
        case clientSecret = "client_secret"
        case sendAttempt = "send_attempt"
    }
}

struct SetkaRequestMsisdnTokenBody: Codable {
    let clientSecret: String
    let phoneNumber: String
    let sendAttempt: Int
    let country: String
    let email: String?

    enum CodingKeys: String, CodingKey {
        case phoneNumber = "phone_number"
        case clientSecret = "client_secret"
        case sendAttempt = "send_attempt"
        case country
        case email
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(clientSecret, forKey: .clientSecret)
        try container.encode(phoneNumber, forKey: .phoneNumber)
        try container.encode(sendAttempt, forKey: .sendAttempt)
        try container.encode(country, forKey: .country)
        try container.encodeIfPresent(email, forKey: .email)
    }
}

struct SetkaSubmitTokenBody: Codable {
    let clientSecret: String
    let sid: String
    let token: String

    enum CodingKeys: String, CodingKey {
        case sid, token
        case clientSecret = "client_secret"
    }
}

struct SetkaAddThreePidBody: Codable {
    let sid: String
    let clientSecret: String

    enum CodingKeys: String, CodingKey {
        case sid
        case clientSecret = "client_secret"
    }
}

struct SetkaDeleteThreePidBody: Codable {
    let medium: String
    let address: String
}

struct SetkaLookupBody: Codable {
    let medium: String
    let address: String
}
