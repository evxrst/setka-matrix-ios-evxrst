//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Contacts
import Foundation

struct SetkaPhonebookContact: Equatable, Identifiable {
    let id: String
    let name: String
    /// Normalized E.164 phones followed by lowercased emails.
    let addresses: [String]

    var primaryAddress: String? { addresses.first }
}

/// Reads device contacts and produces normalized lookup queries for 3PID discovery.
enum SetkaPhonebookService {
    /// Caps server lookups per sync so huge address books don't flood the API.
    static let maxLookups = 300

    static func authorizationStatus() -> CNAuthorizationStatus {
        CNContactStore.authorizationStatus(for: .contacts)
    }

    static func requestAccess() async -> Bool {
        await withCheckedContinuation { continuation in
            CNContactStore().requestAccess(for: .contacts) { granted, _ in
                continuation.resume(returning: granted)
            }
        }
    }

    /// Enumerates the address book off the main thread (it blocks while Contacts loads).
    static func readContacts() async -> [SetkaPhonebookContact] {
        await Task.detached(priority: .userInitiated) {
            enumerateContacts()
        }.value
    }

    /// Unique addresses ordered so every contact gets its first address checked before anyone's second.
    static func lookupAddresses(for contacts: [SetkaPhonebookContact]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        let maxDepth = contacts.map(\.addresses.count).max() ?? 0
        for depth in 0..<maxDepth {
            for contact in contacts where depth < contact.addresses.count {
                let address = contact.addresses[depth]
                if seen.insert(address).inserted {
                    result.append(address)
                    if result.count >= maxLookups { return result }
                }
            }
        }
        return result
    }

    private static func enumerateContacts() -> [SetkaPhonebookContact] {
        let store = CNContactStore()
        let keys: [CNKeyDescriptor] = [
            CNContactFormatter.descriptorForRequiredKeys(for: .fullName),
            CNContactPhoneNumbersKey as CNKeyDescriptor,
            CNContactEmailAddressesKey as CNKeyDescriptor
        ]
        let request = CNContactFetchRequest(keysToFetch: keys)
        request.sortOrder = .userDefault

        var contacts: [SetkaPhonebookContact] = []
        try? store.enumerateContacts(with: request) { contact, _ in
            var addresses: [String] = []
            for phone in contact.phoneNumbers {
                if let normalized = SetkaContactHelper.normalizePhone(phone.value.stringValue), !addresses.contains(normalized) {
                    addresses.append(normalized)
                }
            }
            for email in contact.emailAddresses {
                let trimmed = (email.value as String).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if SetkaContactHelper.isEmailQuery(trimmed), !addresses.contains(trimmed) {
                    addresses.append(trimmed)
                }
            }
            guard !addresses.isEmpty else { return }

            let name = CNContactFormatter.string(from: contact, style: .fullName)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            contacts.append(SetkaPhonebookContact(id: contact.identifier,
                                                  name: name?.isEmpty == false ? name ?? "" : addresses[0],
                                                  addresses: addresses))
        }
        return contacts
    }
}
