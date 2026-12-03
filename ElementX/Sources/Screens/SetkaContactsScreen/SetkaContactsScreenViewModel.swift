//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation

final class SetkaContactsScreenViewModel: StateStoreViewModel<SetkaContactsScreenViewState, SetkaContactsScreenViewAction>, SetkaContactsScreenViewModelProtocol {
    private let setkaAPIService: SetkaAPIServiceProtocol
    private let clientProxy: ClientProxyProtocol
    private let searchService: SetkaContactSearchService

    private var searchTask: Task<Void, Never>?
    private var addSearchTask: Task<Void, Never>?

    private let actionsSubject = PassthroughSubject<SetkaContactsScreenViewModelAction, Never>()
    var actions: AnyPublisher<SetkaContactsScreenViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }

    init(setkaAPIService: SetkaAPIServiceProtocol, clientProxy: ClientProxyProtocol) {
        self.setkaAPIService = setkaAPIService
        self.clientProxy = clientProxy
        searchService = SetkaContactSearchService(setkaAPIService: setkaAPIService, clientProxy: clientProxy)
        super.init(initialViewState: SetkaContactsScreenViewState(inviteLink: SetkaServer.userSharePermalink(userID: clientProxy.userID),
                                                                  bindings: .init()))
        state.phonebookAccess = Self.currentPhonebookAccess()
        Task {
            await clientProxy.waitForHomeserverReachability()
            await loadContacts()
            if state.phonebookAccess == .granted {
                await syncPhonebookIfNeeded()
            }
        }
    }

    override func process(viewAction: SetkaContactsScreenViewAction) {
        switch viewAction {
        case .refresh:
            Task {
                await loadContacts()
                await syncPhonebookIfNeeded(force: true)
            }
        case .selectContact(let contact):
            actionsSubject.send(.openChat(roomID: contact.contact.roomID))
        case .editContact(let contact):
            state.bindings.editingRoomID = contact.contact.roomID
            state.bindings.editName = contact.contact.displayName ?? contact.resolvedDisplayName
            state.bindings.editEmail = contact.contact.email ?? ""
            state.bindings.editPhone = contact.contact.phone ?? ""
            state.bindings.showEditSheet = true
        case .saveContact:
            Task { await saveContact() }
        case .confirmDelete(let contact):
            state.bindings.alertInfo = .init(id: .deleteConfirm(contact.contact))
        case .deleteContact(let contact):
            Task { await deleteContact(contact.contact) }
        case .showAddContact:
            resetAddForm()
            state.bindings.showAddSheet = true
        case .dismissAddContact:
            state.bindings.showAddSheet = false
            resetAddForm()
        case .searchUsers(let query):
            scheduleAddSearch(query)
        case .addContact:
            Task { await addSelectedContact() }
        case .addPhonebookSuggestion(let suggestion):
            Task { await addPhonebookSuggestion(suggestion) }
        case .addContactSuggestion(let suggestion):
            Task { await addContactSuggestion(suggestion) }
        case .syncPhonebook:
            Task { await syncPhonebookIfNeeded(force: true) }
        case .dismiss:
            actionsSubject.send(.dismiss)
        case .showSettings:
            actionsSubject.send(.showSettings)
        }
    }

    private func resetAddForm() {
        state.bindings.addSearchQuery = ""
        state.bindings.addDisplayName = ""
        state.bindings.addEmail = ""
        state.bindings.addPhone = ""
        state.bindings.selectedSearchUserID = nil
        state.searchResults = []
    }

    private func scheduleAddSearch(_ query: String) {
        addSearchTask?.cancel()
        addSearchTask = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            await performAddSearch(query)
        }
    }

    private func performAddSearch(_ query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            state.searchResults = []
            return
        }

        state.isSearching = true
        state.searchResults = await searchService.searchUsers(query: trimmed)
        state.isSearching = false

        if SetkaContactHelper.isEmailQuery(trimmed), state.bindings.addEmail.isEmpty {
            state.bindings.addEmail = trimmed
        }
        if SetkaContactHelper.isE164PhoneQuery(trimmed), state.bindings.addPhone.isEmpty {
            state.bindings.addPhone = trimmed
        }
        if state.bindings.addDisplayName.isEmpty, let first = state.searchResults.first?.displayName {
            state.bindings.addDisplayName = first
        }
    }

    private func addSelectedContact() async {
        guard let userID = state.bindings.selectedSearchUserID ?? state.searchResults.first?.userID else {
            state.error = "Выберите пользователя"
            return
        }

        let displayName = trimmedOrNil(state.bindings.addDisplayName)
        guard displayName != nil else {
            state.error = "Укажите имя контакта"
            return
        }

        guard let user = state.searchResults.first(where: { $0.userID == userID }) ?? state.searchResults.first else {
            state.error = "Пользователь не найден"
            return
        }

        state.isAddingContact = true
        state.error = nil

        switch await clientProxy.createDirectRoom(with: userID, expectedRoomName: user.displayName) {
        case .success(let roomID):
            let result = await setkaAPIService.putContact(roomID: roomID,
                                                          displayName: displayName,
                                                          email: trimmedOrNil(state.bindings.addEmail),
                                                          phone: trimmedOrNil(state.bindings.addPhone))
            switch result {
            case .success:
                state.bindings.showAddSheet = false
                resetAddForm()
                await loadContacts()
                actionsSubject.send(.openChat(roomID: roomID))
            case .failure(let error):
                await abandonCreatedRoom(roomID)
                state.error = error.localizedDescription
            }
        case .failure:
            state.error = "Не удалось создать чат"
        }

        state.isAddingContact = false
    }

    private func addPhonebookSuggestion(_ suggestion: SetkaPhonebookSuggestion) async {
        state.isAddingContact = true
        state.error = nil

        switch await clientProxy.createDirectRoom(with: suggestion.user.userID, expectedRoomName: suggestion.user.displayName) {
        case .success(let roomID):
            let email = SetkaContactHelper.isEmailQuery(suggestion.query) ? suggestion.query : nil
            let phone = SetkaContactHelper.isE164PhoneQuery(suggestion.query) ? suggestion.query : nil
            let displayName = suggestion.contactName.isEmpty ? (suggestion.user.displayName ?? suggestion.query) : suggestion.contactName
            let result = await setkaAPIService.putContact(roomID: roomID,
                                                          displayName: displayName,
                                                          email: email,
                                                          phone: phone)
            if case .failure(let error) = result {
                await abandonCreatedRoom(roomID)
                state.error = error.localizedDescription
            } else {
                state.phonebookSuggestions.removeAll { $0.id == suggestion.id }
                await loadContacts()
                actionsSubject.send(.openChat(roomID: roomID))
            }
        case .failure:
            state.error = "Не удалось создать чат"
        }

        state.isAddingContact = false
    }

    private func addContactSuggestion(_ suggestion: SetkaContactSuggestion) async {
        state.isAddingContact = true
        state.error = nil

        let roomID: String
        if let existingRoomID = suggestion.roomID {
            roomID = existingRoomID
        } else {
            switch await clientProxy.createDirectRoom(with: suggestion.userID, expectedRoomName: suggestion.displayName) {
            case .success(let createdRoomID):
                roomID = createdRoomID
            case .failure:
                state.error = "Не удалось создать чат"
                state.isAddingContact = false
                return
            }
        }

        let createdRoom = suggestion.roomID == nil
        let result = await setkaAPIService.putContact(roomID: roomID,
                                                      displayName: suggestion.displayName,
                                                      email: nil,
                                                      phone: nil)
        switch result {
        case .success:
            state.contactSuggestions.removeAll { $0.id == suggestion.id }
            await loadContacts()
            actionsSubject.send(.openChat(roomID: roomID))
        case .failure(let error):
            if createdRoom {
                await abandonCreatedRoom(roomID)
            }
            state.error = error.localizedDescription
        }

        state.isAddingContact = false
    }

    /// A failed contact save must not leave the empty direct room that was just created.
    private func abandonCreatedRoom(_ roomID: String) async {
        guard case let .joined(room) = await clientProxy.roomForIdentifier(roomID) else { return }
        _ = await room.leaveRoom()
    }

    private func refreshContactSuggestions(existingContacts: [SetkaEnrichedContact]) {
        let rooms = clientProxy.roomSummaryProvider.roomListPublisher.value
        var existingRoomIDs = Set<String>()
        var existingUserIDs = Set<String>()
        var existingNames = Set<String>()
        for contact in existingContacts {
            for key in SetkaContactHelper.roomIDLookupKeys(contact.contact.roomID) {
                existingRoomIDs.insert(key)
            }
            if let userID = contact.userID {
                existingUserIDs.insert(userID)
            }
            for name in [contact.resolvedDisplayName, contact.contact.displayName ?? ""] {
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty, !trimmed.hasPrefix("!"), trimmed.lowercased() != "контакт" {
                    existingNames.insert(trimmed.lowercased())
                }
            }
        }
        for room in rooms where room.isDirect {
            let heroName = room.heroes.first?.displayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let matchesContact = existingRoomIDs.contains(room.id)
                || existingNames.contains(room.name.lowercased())
                || (!heroName.isEmpty && existingNames.contains(heroName.lowercased()))
            if matchesContact, let userID = room.heroes.first?.userID {
                existingUserIDs.insert(userID)
                for key in SetkaContactHelper.roomIDLookupKeys(room.id) {
                    existingRoomIDs.insert(key)
                }
            }
        }
        state.contactSuggestions = SetkaContactSuggestionService.buildSuggestions(existingContactRoomIDs: existingRoomIDs,
                                                                                  existingUserIDs: existingUserIDs,
                                                                                  existingDisplayNames: existingNames,
                                                                                  rooms: rooms,
                                                                                  ownUserID: clientProxy.userID)
    }

    private static func currentPhonebookAccess() -> SetkaPhonebookAccess {
        switch SetkaPhonebookService.authorizationStatus() {
        case .notDetermined: .notDetermined
        case .authorized, .limited: .granted
        default: .denied
        }
    }

    private func syncPhonebookIfNeeded(force: Bool = false) async {
        guard !state.isSyncingPhonebook, force || !state.didSyncPhonebook else { return }

        if state.phonebookAccess == .notDetermined || Self.currentPhonebookAccess() == .notDetermined {
            state.phonebookAccess = await SetkaPhonebookService.requestAccess() ? .granted : .denied
        } else {
            state.phonebookAccess = Self.currentPhonebookAccess()
        }
        guard state.phonebookAccess == .granted else {
            state.didSyncPhonebook = true
            return
        }

        state.isSyncingPhonebook = true
        defer {
            state.didSyncPhonebook = true
            state.isSyncingPhonebook = false
        }

        let phonebook = await SetkaPhonebookService.readContacts()
        let addresses = SetkaPhonebookService.lookupAddresses(for: phonebook)
        let resolved = await resolve(addresses: addresses)

        let contactUserIDs = Set(state.contacts.compactMap(\.userID))
        let contactNames = Set(state.contacts.map { $0.resolvedDisplayName.lowercased() }.filter { !$0.hasPrefix("!") && $0 != "контакт" })
        var suggestions: [SetkaPhonebookSuggestion] = []
        var suggestedUserIDs = Set<String>()
        var invites: [SetkaPhonebookInvite] = []

        for contact in phonebook {
            if let match = contact.addresses.lazy.compactMap({ address in resolved[address]?.map { (address, $0) } }).first {
                let (address, user) = match
                let matchedName = user.displayName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard user.userID != clientProxy.userID,
                      !contactUserIDs.contains(user.userID),
                      matchedName.map({ !contactNames.contains($0) }) ?? true,
                      suggestedUserIDs.insert(user.userID).inserted else {
                    continue
                }
                suggestions.append(SetkaPhonebookSuggestion(query: address, contactName: contact.name, user: user))
            } else if contact.addresses.allSatisfy({ resolved[$0] != nil }), let address = contact.primaryAddress {
                // Only invite people whose every address was checked and none is on Setka.
                invites.append(SetkaPhonebookInvite(id: contact.id, name: contact.name, address: address))
            }
        }

        state.phonebookSuggestions = suggestions
        state.phonebookInvites = invites
    }

    /// Looks up addresses with bounded concurrency. Missing keys mean the lookup failed or was skipped.
    private func resolve(addresses: [String]) async -> [String: SetkaContactSearchResult?] {
        let maxConcurrentLookups = 6
        var resolved: [String: SetkaContactSearchResult?] = [:]
        await withTaskGroup(of: (String, Result<SetkaContactSearchResult?, SetkaAPIError>).self) { group in
            var iterator = addresses.makeIterator()
            for _ in 0..<maxConcurrentLookups {
                guard let address = iterator.next() else { break }
                group.addTask { [searchService] in await (address, searchService.lookupUser(address: address)) }
            }
            for await (address, result) in group {
                if case .success(let user) = result {
                    resolved[address] = .some(user)
                }
                if let next = iterator.next() {
                    group.addTask { [searchService] in await (next, searchService.lookupUser(address: next)) }
                }
            }
        }
        return resolved
    }

    private func saveContact() async {
        let roomID = state.bindings.editingRoomID
        guard !roomID.isEmpty else { return }
        state.isSaving = true
        state.error = nil

        let result = await setkaAPIService.putContact(roomID: roomID,
                                                      displayName: trimmedOrNil(state.bindings.editName),
                                                      email: trimmedOrNil(state.bindings.editEmail),
                                                      phone: trimmedOrNil(state.bindings.editPhone))
        switch result {
        case .success:
            state.bindings.showEditSheet = false
            await loadContacts()
        case .failure(let error):
            state.error = error.localizedDescription
        }

        state.isSaving = false
    }

    private func loadContacts() async {
        state.isLoading = true
        state.error = nil
        defer { state.isLoading = false }

        let result = await setkaAPIService.getContactList()
        switch result {
        case .success(let contacts):
            let enriched = contacts.map { enrich($0) }
                .sorted { $0.resolvedDisplayName.lowercased() < $1.resolvedDisplayName.lowercased() }
            state.contacts = enriched
            var names: [String: String] = [:]
            for contact in contacts {
                guard let name = contact.displayName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
                    continue
                }
                for key in SetkaContactHelper.roomIDLookupKeys(contact.roomID) {
                    names[key] = name
                }
            }
            SetkaAppServices.shared.setContactDisplayNames(names)
            refreshContactSuggestions(existingContacts: enriched)
            Task { await enrichPresence(for: enriched) }
        case .failure(let error):
            state.error = error.localizedDescription
        }
    }

    private func enrich(_ contact: SetkaContact) -> SetkaEnrichedContact {
        let roomID = contact.roomID.removingPercentEncoding ?? contact.roomID
        let lookupKeys = Set(SetkaContactHelper.roomIDLookupKeys(roomID))
        let summary = clientProxy.roomSummaryForIdentifier(roomID)
            ?? clientProxy.roomSummaryForIdentifier(contact.roomID)
            ?? clientProxy.roomSummaryProvider.roomListPublisher.value.first { room in
                lookupKeys.contains(room.id) || SetkaContactHelper.roomIDLookupKeys(room.id).contains(where: lookupKeys.contains)
            }
        let hero = summary?.heroes.first
        let savedName = contact.displayName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        let heroName = hero?.displayName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        var resolvedName = savedName ?? heroName ?? hero?.userID ?? ""
        if resolvedName.isEmpty || resolvedName.hasPrefix("!") {
            resolvedName = heroName ?? "Контакт"
        }
        return SetkaEnrichedContact(contact: contact,
                                    userID: hero?.userID,
                                    avatarURL: hero?.avatarURL ?? summary?.avatarURL,
                                    resolvedDisplayName: resolvedName,
                                    presenceText: nil)
    }

    private func enrichPresence(for contacts: [SetkaEnrichedContact]) async {
        var presenceByUserID: [String: String] = [:]
        await withTaskGroup(of: (String, String?).self) { group in
            for userID in Set(contacts.compactMap(\.userID)) {
                group.addTask { [setkaAPIService] in
                    guard case .success(let raw) = await setkaAPIService.getPresenceStatus(for: userID) else { return (userID, nil) }
                    return (userID, raw)
                }
            }
            for await (userID, raw) in group {
                if let text = raw.flatMap({ presenceFromRaw($0) }) {
                    presenceByUserID[userID] = text
                }
            }
        }
        // Apply onto current state so a reload during the fetch isn't overwritten with stale rows.
        for index in state.contacts.indices {
            if let userID = state.contacts[index].userID, let text = presenceByUserID[userID] {
                state.contacts[index].presenceText = text
            }
        }
    }

    private func presenceFromRaw(_ raw: String) -> String? {
        guard let data = raw.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        
        let presence = (json["presence"] as? String)?.lowercased() ?? ""
        let currentlyActive = json["currently_active"] as? Bool ?? false
        let lastActiveAgo = json["last_active_ago"] as? Int ?? -1
        
        if presence == "online" || currentlyActive {
            return "В сети"
        }
        
        if lastActiveAgo >= 0, lastActiveAgo <= (21 * 24 * 60 * 60 * 1000) {
            return "Был(-а) недавно"
        }
        
        return "Был(-а) давно"
    }

    private func deleteContact(_ contact: SetkaContact) async {
        let result = await setkaAPIService.deleteContact(roomID: contact.roomID)
        switch result {
        case .success:
            state.bindings.alertInfo = nil
            await loadContacts()
        case .failure(let error):
            state.error = error.localizedDescription
        }
    }

    private func trimmedOrNil(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
