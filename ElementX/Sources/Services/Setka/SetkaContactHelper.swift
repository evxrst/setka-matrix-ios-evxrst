//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum SetkaContactHelper {
    static func isEmailQuery(_ query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.hasPrefix("@") && trimmed.contains("@") && trimmed.contains(".")
    }

    static func isE164PhoneQuery(_ query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("+") else { return false }
        let digits = trimmed.dropFirst()
        return !digits.isEmpty && digits.allSatisfy(\.isNumber) && trimmed.count >= 8
    }

    static func lookupMedium(for query: String) -> String? {
        if isEmailQuery(query) { return "email" }
        if isE164PhoneQuery(query) { return "msisdn" }
        return nil
    }

    /// Normalizes phone numbers to E.164, matching the Android Setka client.
    static func normalizePhone(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = trimmed.filter(\.isNumber)
        guard !digits.isEmpty else { return nil }

        if trimmed.hasPrefix("+") {
            return "+\(digits)"
        }
        if digits.count == 11, digits.hasPrefix("8") {
            return "+7" + String(digits.dropFirst())
        }
        if digits.count == 11, digits.hasPrefix("7") {
            return "+\(digits)"
        }
        if digits.count == 10 {
            return "+7\(digits)"
        }
        return nil
    }

    /// Encodes Matrix IDs for URL path segments (matches Android `URLEncoder.encode` / `Uri.encode`).
    static func encodeMatrixPathSegment(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    /// Matrix IDs in Setka REST URL paths. Prefer the unencoded form used by the Matrix SDK
    /// (`@user:server`); `executeAuthenticatedRequest` falls back to Android-style encoding on failure.
    static func matrixPathSegment(_ value: String) -> String {
        value
    }

    /// Unencoded Matrix ID for fallback when percent-encoding breaks routing on a network stack.
    static func unencodedMatrixPathSegment(_ value: String) -> String {
        value
    }

    static func roomIDLookupKeys(_ roomID: String) -> [String] {
        let decoded = roomID.removingPercentEncoding ?? roomID
        return Array(Set([roomID, decoded, encodeMatrixPathSegment(roomID), encodeMatrixPathSegment(decoded)]))
    }

    static func contactDisplayName(from map: [String: String], roomID: String) -> String? {
        for key in roomIDLookupKeys(roomID) {
            if let name = map[key]?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                return name
            }
        }
        return nil
    }
}
