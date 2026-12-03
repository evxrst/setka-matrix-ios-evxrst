//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum SetkaContactsScreenViewModelAction {
    case openChat(roomID: String)
    case showSettings
    case dismiss
}

enum SetkaContactsScreenViewAction {
    case refresh
    case selectContact(SetkaEnrichedContact)
    case editContact(SetkaEnrichedContact)
    case saveContact
    case confirmDelete(SetkaEnrichedContact)
    case deleteContact(SetkaEnrichedContact)
    case showAddContact
    case dismissAddContact
    case searchUsers(String)
    case addContact
    case addPhonebookSuggestion(SetkaPhonebookSuggestion)
    case addContactSuggestion(SetkaContactSuggestion)
    case syncPhonebook
    case dismiss
    case showSettings
}

struct SetkaEnrichedContact: Equatable, Identifiable {
    let contact: SetkaContact
    var userID: String?
    var avatarURL: URL?
    var resolvedDisplayName: String
    var presenceText: String?

    var id: String { contact.roomID }
}

/// A phonebook entry whose email/phone belongs to a Setka user.
struct SetkaPhonebookSuggestion: Equatable, Identifiable {
    let query: String
    let contactName: String
    let user: SetkaContactSearchResult

    var id: String { user.userID }
}

/// A phonebook entry with no Setka account — offered an invite link.
struct SetkaPhonebookInvite: Equatable, Identifiable {
    let id: String
    let name: String
    let address: String
}

enum SetkaPhonebookAccess: Equatable {
    case notDetermined
    case granted
    case denied
}

struct SetkaContactsScreenViewState: BindableState {
    var isLoading = true
    var isSaving = false
    var isSearching = false
    var isAddingContact = false
    var isSyncingPhonebook = false
    var didSyncPhonebook = false
    var contacts: [SetkaEnrichedContact] = []
    var searchResults: [SetkaContactSearchResult] = []
    var phonebookSuggestions: [SetkaPhonebookSuggestion] = []
    var phonebookInvites: [SetkaPhonebookInvite] = []
    var contactSuggestions: [SetkaContactSuggestion] = []
    var phonebookAccess: SetkaPhonebookAccess = .notDetermined
    /// Personal `share.setka-matrix.ru` link used in invite messages.
    var inviteLink: URL?
    var error: String?

    var bindings: SetkaContactsScreenViewStateBindings
}

struct SetkaContactsScreenViewStateBindings {
    var alertInfo: AlertInfo<SetkaContactsScreenAlertType>?
    var searchQuery = ""
    var showEditSheet = false
    var showAddSheet = false
    var editingRoomID = ""
    var editName = ""
    var editEmail = ""
    var editPhone = ""
    var addSearchQuery = ""
    var addDisplayName = ""
    var addEmail = ""
    var addPhone = ""
    var selectedSearchUserID: String?
}

enum SetkaContactsScreenAlertType: Hashable {
    case error
    case deleteConfirm(SetkaContact)
}
