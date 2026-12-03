//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum SetkaPackKind: String, Codable, Equatable {
    case sticker
    case emoji

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = raw.lowercased() == "emoji" ? .emoji : .sticker
    }

    static func from(kindRaw: String?, typeRaw: String?) -> SetkaPackKind {
        if kindRaw?.lowercased() == "emoji" || typeRaw?.lowercased() == "emoji" {
            return .emoji
        }
        return .sticker
    }
}

struct SetkaPlusSubscription: Codable, Equatable {
    let tier: String
    let planName: String?
    let status: String
    let isActive: Bool
    let startedAt: Int64
    let expiresAt: Int64
    let updatedAt: Int64
    let amountRub: Double?
    let durationDays: Int?

    enum CodingKeys: String, CodingKey {
        case tier, status, active
        case planName = "plan_name"
        case isActive = "is_active"
        case startedAt = "started_at"
        case expiresAt = "expires_at"
        case updatedAt = "updated_at"
        case amountRub = "price_rub"
        case durationDays = "duration_days"
    }

    init(tier: String = "setka_plus",
         planName: String? = nil,
         status: String = "inactive",
         isActive: Bool = false,
         startedAt: Int64 = 0,
         expiresAt: Int64 = 0,
         updatedAt: Int64 = 0,
         amountRub: Double? = nil,
         durationDays: Int? = nil) {
        self.tier = tier
        self.planName = planName
        self.status = status
        self.isActive = isActive
        self.startedAt = startedAt
        self.expiresAt = expiresAt
        self.updatedAt = updatedAt
        self.amountRub = amountRub
        self.durationDays = durationDays
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        tier = try container.decodeIfPresent(String.self, forKey: .tier) ?? "setka_plus"
        planName = try container.decodeIfPresent(String.self, forKey: .planName)
        status = try container.decodeIfPresent(String.self, forKey: .status) ?? "inactive"
        isActive = try container.decodeIfPresent(Bool.self, forKey: .isActive)
            ?? container.decodeIfPresent(Bool.self, forKey: .active)
            ?? false
        startedAt = try container.decodeIfPresent(Int64.self, forKey: .startedAt) ?? 0
        expiresAt = try container.decodeIfPresent(Int64.self, forKey: .expiresAt) ?? 0
        updatedAt = try container.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
        amountRub = try container.decodeIfPresent(Double.self, forKey: .amountRub)
        durationDays = try container.decodeIfPresent(Int.self, forKey: .durationDays)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(tier, forKey: .tier)
        try container.encodeIfPresent(planName, forKey: .planName)
        try container.encode(status, forKey: .status)
        try container.encode(isActive, forKey: .isActive)
        try container.encode(startedAt, forKey: .startedAt)
        try container.encode(expiresAt, forKey: .expiresAt)
        try container.encode(updatedAt, forKey: .updatedAt)
        try container.encodeIfPresent(amountRub, forKey: .amountRub)
        try container.encodeIfPresent(durationDays, forKey: .durationDays)
    }

    static func decode(from data: Data) -> SetkaPlusSubscription? {
        guard !data.isEmpty else { return nil }
        let decoder = JSONDecoder()
        if let subscription = try? decoder.decode(SetkaPlusSubscription.self, from: data) {
            return subscription
        }
        struct SubscriptionWrapper: Decodable {
            let subscription: SetkaPlusSubscription?
        }
        if let wrapped = try? decoder.decode(SubscriptionWrapper.self, from: data) {
            return wrapped.subscription
        }
        MXLog.error("Setka Plus subscription decode failed for payload: \(String(data: data, encoding: .utf8) ?? "<binary>")")
        return nil
    }
}

struct SetkaPlusPlan: Codable, Equatable, Identifiable {
    let id: String
    let name: String
    let priceRub: Double
    let durationDays: Int
    let features: [String]
    let active: Bool
    let isDefault: Bool
    let sortOrder: Int

    enum CodingKeys: String, CodingKey {
        case id, name, features, active
        case priceRub = "price_rub"
        case durationDays = "duration_days"
        case isDefault = "is_default"
        case sortOrder = "sort_order"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        priceRub = try container.decode(Double.self, forKey: .priceRub)
        durationDays = try container.decode(Int.self, forKey: .durationDays)
        features = try container.decodeIfPresent([String].self, forKey: .features) ?? []
        active = try container.decodeIfPresent(Bool.self, forKey: .active) ?? true
        isDefault = try container.decodeIfPresent(Bool.self, forKey: .isDefault) ?? false
        sortOrder = try container.decodeIfPresent(Int.self, forKey: .sortOrder) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(priceRub, forKey: .priceRub)
        try container.encode(durationDays, forKey: .durationDays)
        try container.encode(features, forKey: .features)
        try container.encode(active, forKey: .active)
        try container.encode(isDefault, forKey: .isDefault)
        try container.encode(sortOrder, forKey: .sortOrder)
    }
}

struct SetkaPlansResponse: Codable {
    let plans: [SetkaPlusPlan]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        plans = try container.decodeIfPresent([SetkaPlusPlan].self, forKey: .plans) ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case plans
    }
}

struct SetkaPlusPaymentRequest: Codable, Equatable {
    let paymentId: String
    let checkoutUrl: String?

    enum CodingKeys: String, CodingKey {
        case paymentId = "payment_id"
        case checkoutUrl = "checkout_url"
    }

    init(paymentId: String, checkoutUrl: String?) {
        self.paymentId = paymentId
        self.checkoutUrl = checkoutUrl
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        paymentId = try container.decodeIfPresent(String.self, forKey: .paymentId) ?? ""
        checkoutUrl = try container.decodeIfPresent(String.self, forKey: .checkoutUrl)
    }
}

struct SetkaCreatePaymentBody: Codable {
    let amount: Double
    let description: String
    let planId: String

    enum CodingKeys: String, CodingKey {
        case amount, description
        case planId = "plan_id"
    }
}

struct SetkaSticker: Codable, Equatable, Hashable, Identifiable {
    let id: String
    let name: String
    let mxcUrl: String
    let mimeType: String?
    let width: Int?
    let height: Int?
    let size: Int64?
    /// Shortcode (`:name:`) for a custom emoji. The homeserver uses it to keep the pack as emoji.
    let emoji: String?

    enum CodingKeys: String, CodingKey {
        case id, name, width, height, size, emoji
        case mxcUrl = "mxc_url"
        case mimeType = "mime_type"
    }

    var isEmojiShortcode: Bool {
        let token = emoji ?? name
        return token.count > 2 && token.hasPrefix(":") && token.hasSuffix(":")
    }

    init(id: String,
         name: String,
         mxcUrl: String,
         mimeType: String?,
         width: Int?,
         height: Int?,
         size: Int64?,
         emoji: String? = nil) {
        self.id = id
        self.name = name
        self.mxcUrl = mxcUrl
        self.mimeType = mimeType
        self.width = width
        self.height = height
        self.size = size
        self.emoji = emoji
    }
}

struct SetkaStickerPack: Codable, Equatable, Hashable, Identifiable {
    let id: String
    var name: String
    let kind: SetkaPackKind
    var stickers: [SetkaSticker]
    var iconMxcUrl: String?
    let ownerUserID: String?
    let creatorUserID: String?
    let isOwned: Bool?
    let canEdit: Bool?
    let isReadOnly: Bool?
    let createdAt: Int64?
    let updatedAt: Int64?

    enum CodingKeys: String, CodingKey {
        case id, name, kind, type, stickers
        case iconMxcUrl = "icon_mxc_url"
        case ownerUserID = "owner_user_id"
        case creatorUserID = "creator_user_id"
        case isOwned = "is_owned"
        case canEdit = "can_edit"
        case isReadOnly = "is_read_only"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
    
    init(id: String,
         name: String,
         kind: SetkaPackKind,
         stickers: [SetkaSticker],
         iconMxcUrl: String? = nil,
         ownerUserID: String? = nil,
         creatorUserID: String? = nil,
         isOwned: Bool? = nil,
         canEdit: Bool? = nil,
         isReadOnly: Bool? = nil,
         createdAt: Int64?,
         updatedAt: Int64?) {
        self.id = id
        self.name = name
        self.kind = kind
        self.stickers = stickers
        self.iconMxcUrl = iconMxcUrl
        self.ownerUserID = ownerUserID
        self.creatorUserID = creatorUserID
        self.isOwned = isOwned
        self.canEdit = canEdit
        self.isReadOnly = isReadOnly
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        let kindRaw = try container.decodeIfPresent(String.self, forKey: .kind)
        let typeRaw = try container.decodeIfPresent(String.self, forKey: .type)
        stickers = try container.decodeIfPresent([SetkaSticker].self, forKey: .stickers) ?? []
        let decodedKind = SetkaPackKind.from(kindRaw: kindRaw, typeRaw: typeRaw)
        // A save used to fall back to kind=sticker. Emoji uploads keep `:shortcode:` names, so the pack stays emoji.
        if decodedKind != .emoji, !stickers.isEmpty, stickers.allSatisfy(\.isEmojiShortcode) {
            kind = .emoji
        } else {
            kind = decodedKind
        }
        iconMxcUrl = try container.decodeIfPresent(String.self, forKey: .iconMxcUrl)
        ownerUserID = try container.decodeIfPresent(String.self, forKey: .ownerUserID)
        creatorUserID = try container.decodeIfPresent(String.self, forKey: .creatorUserID)
        isOwned = try container.decodeIfPresent(Bool.self, forKey: .isOwned)
        canEdit = try container.decodeIfPresent(Bool.self, forKey: .canEdit)
        isReadOnly = try container.decodeIfPresent(Bool.self, forKey: .isReadOnly)
        createdAt = try container.decodeIfPresent(Int64.self, forKey: .createdAt)
        updatedAt = try container.decodeIfPresent(Int64.self, forKey: .updatedAt)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(kind, forKey: .kind)
        try container.encode(stickers, forKey: .stickers)
        try container.encodeIfPresent(iconMxcUrl, forKey: .iconMxcUrl)
        try container.encodeIfPresent(ownerUserID, forKey: .ownerUserID)
        try container.encodeIfPresent(creatorUserID, forKey: .creatorUserID)
        try container.encodeIfPresent(isOwned, forKey: .isOwned)
        try container.encodeIfPresent(canEdit, forKey: .canEdit)
        try container.encodeIfPresent(isReadOnly, forKey: .isReadOnly)
        try container.encodeIfPresent(createdAt, forKey: .createdAt)
        try container.encodeIfPresent(updatedAt, forKey: .updatedAt)
    }

    func withKind(_ kind: SetkaPackKind) -> SetkaStickerPack {
        SetkaStickerPack(id: id,
                         name: name,
                         kind: kind,
                         stickers: stickers,
                         iconMxcUrl: iconMxcUrl,
                         ownerUserID: ownerUserID,
                         creatorUserID: creatorUserID,
                         isOwned: isOwned,
                         canEdit: canEdit,
                         isReadOnly: isReadOnly,
                         createdAt: createdAt,
                         updatedAt: updatedAt)
    }
}

extension SetkaStickerPack {
    var isEditableByCurrentUser: Bool {
        if let canEdit {
            return canEdit
        }
        if let isReadOnly {
            return !isReadOnly
        }
        if let isOwned {
            return isOwned
        }
        return true
    }
}

struct SetkaPacksResponse: Codable {
    let packs: [SetkaStickerPack]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        packs = try container.decodeIfPresent([SetkaStickerPack].self, forKey: .packs) ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case packs
    }
}

struct SetkaCreatePackBody: Encodable {
    let name: String
    let kind: String?
    let type: String?

    enum CodingKeys: String, CodingKey {
        case name, kind, type
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(kind, forKey: .kind)
        try container.encodeIfPresent(type, forKey: .type)
    }
}

struct SetkaSavePackBody: Encodable {
    let name: String
    let kind: String?
    let type: String?
    let stickers: [SetkaSticker]
    let iconMxcUrl: String?

    enum CodingKeys: String, CodingKey {
        case name
        case kind
        case type
        case stickers
        case iconMxcUrl = "icon_mxc_url"
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(kind, forKey: .kind)
        try container.encodeIfPresent(type, forKey: .type)
        try container.encode(stickers, forKey: .stickers)
        try container.encodeIfPresent(iconMxcUrl, forKey: .iconMxcUrl)
    }
}

enum SetkaManagedEmojiPackIDs {
    private static let defaultsKey = "setka.managedEmojiPackIDs"

    static func remember(_ packID: String) {
        guard !packID.isEmpty else { return }
        var ids = load()
        guard ids.insert(packID).inserted else { return }
        save(ids)
    }

    static func forget(_ packID: String) {
        var ids = load()
        guard ids.remove(packID) != nil else { return }
        save(ids)
    }

    static func resolving(_ pack: SetkaStickerPack) -> SetkaStickerPack {
        let shortcodes = !pack.stickers.isEmpty && pack.stickers.allSatisfy(\.isEmojiShortcode)
        if pack.kind == .emoji || shortcodes || load().contains(pack.id) {
            remember(pack.id)
            return pack.kind == .emoji ? pack : pack.withKind(.emoji)
        }
        return pack
    }

    private static func load() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: defaultsKey) ?? [])
    }

    private static func save(_ ids: Set<String>) {
        UserDefaults.standard.set(Array(ids), forKey: defaultsKey)
    }
}

struct SetkaSharePackResponse: Codable {
    let token: String
    let url: String
}

struct SetkaSharedPackResponse: Codable {
    let pack: SetkaStickerPack
}
