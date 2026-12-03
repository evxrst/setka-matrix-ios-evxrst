//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Compound
import SwiftUI

struct SetkaContactsScreenView: View {
    @ObservedObject var context: SetkaContactsScreenViewModel.Context
    var userSession: UserSessionProtocol?
    var mediaProvider: MediaProviderProtocol?

    @State private var userAvatarURL: URL?
    @State private var userDisplayName: String?
    @State private var requiresExtraAccountSetup = false

    private var clientProxy: ClientProxyProtocol? {
        userSession?.clientProxy
    }

    var body: some View {
        Group {
            if context.viewState.isLoading {
                SetkaLoadingView(message: "Загрузка контактов…")
            } else {
                content
            }
        }
        .navigationTitle("Контакты")
        .searchable(text: $context.searchQuery, prompt: "Поиск контактов")
        .toolbarBloom(hasSearchBar: true)
        .setkaLoadingOverlay(context.viewState.isSaving || context.viewState.isAddingContact,
                             message: context.viewState.isAddingContact ? "Добавление…" : "Сохранение…")
        .toolbar {
            if let clientProxy {
                ToolbarItem(placement: .navigationBarLeading) {
                    SetkaSettingsAvatarButton(isBadged: requiresExtraAccountSetup) {
                        context.send(viewAction: .showSettings)
                    } avatar: {
                        LoadableAvatarImage(url: userAvatarURL,
                                            name: userDisplayName,
                                            contentID: clientProxy.userID,
                                            avatarSize: .user(on: .chats),
                                            mediaProvider: mediaProvider)
                    }
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    context.send(viewAction: .showAddContact)
                } label: {
                    Image(systemName: "person.badge.plus")
                }
                .accessibilityLabel("Добавить контакт")
            }
        }
        .modifier(SetkaContactsTabToolbarSessionObserver(userSession: userSession,
                                                         userAvatarURL: $userAvatarURL,
                                                         userDisplayName: $userDisplayName,
                                                         requiresExtraAccountSetup: $requiresExtraAccountSetup))
        .sheet(isPresented: $context.showEditSheet) {
            editSheet
        }
        .sheet(isPresented: $context.showAddSheet) {
            ElementNavigationStack {
                SetkaAddContactView(context: context, mediaProvider: mediaProvider)
            }
            .presentationDetents([.large])
        }
        .alert(item: $context.alertInfo) { alert in
            switch alert.id {
            case .deleteConfirm(let contact):
                Alert(title: Text("Удалить контакт?"),
                      message: Text("«\(contact.displayName ?? contact.roomID)» будет удалён из списка."),
                      primaryButton: .destructive(Text("Удалить")) {
                          context.send(viewAction: .deleteContact(SetkaEnrichedContact(contact: contact,
                                                                                       userID: nil,
                                                                                       avatarURL: nil,
                                                                                       resolvedDisplayName: contact.displayName ?? contact.roomID,
                                                                                       presenceText: nil)))
                      },
                      secondaryButton: .cancel())
            default:
                Alert(title: Text("Ошибка"), dismissButton: .default(Text("OK")))
            }
        }
    }

    private var editSheet: some View {
        ElementNavigationStack {
            Form {
                Section("Имя") {
                    TextField("Имя контакта", text: $context.editName)
                }
                Section("Email") {
                    TextField("Email", text: $context.editEmail)
                        .keyboardType(.emailAddress)
                        .autocapitalization(.none)
                        .autocorrectionDisabled()
                }
                Section("Телефон") {
                    TextField("Телефон", text: $context.editPhone)
                        .keyboardType(.phonePad)
                }
            }
            .navigationTitle("Изменить контакт")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.actionCancel) {
                        context.showEditSheet = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if context.viewState.isSaving {
                        ProgressView()
                            .tint(.compound.iconAccentPrimary)
                    } else {
                        Button(L10n.actionSave) {
                            context.send(viewAction: .saveContact)
                        }
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private var searchQuery: String {
        context.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func matchesSearch(_ values: String?...) -> Bool {
        guard !searchQuery.isEmpty else { return true }
        return values.contains { $0?.lowercased().contains(searchQuery) ?? false }
    }

    @ViewBuilder
    private var content: some View {
        let viewState = context.viewState
        let filteredContacts = viewState.contacts.filter {
            matchesSearch($0.resolvedDisplayName, $0.contact.email, $0.contact.phone)
        }
        let filteredPhonebook = viewState.phonebookSuggestions.filter {
            matchesSearch($0.contactName, $0.user.displayName, $0.query)
        }
        let filteredInvites = viewState.phonebookInvites.filter {
            matchesSearch($0.name, $0.address)
        }

        List {
            if !filteredContacts.isEmpty {
                Section("Мои контакты") {
                    ForEach(filteredContacts) { contact in
                        contactRow(contact)
                    }
                }
            }

            phonebookAccessSection

            if !filteredPhonebook.isEmpty {
                Section {
                    ForEach(filteredPhonebook) { suggestion in
                        phonebookRow(suggestion)
                    }
                } header: {
                    Text("Возможные контакты")
                } footer: {
                    Text("Эти люди из вашей телефонной книги уже есть в Сетке.")
                }
            }

            if searchQuery.isEmpty, !viewState.contactSuggestions.isEmpty {
                Section("Рекомендации") {
                    ForEach(viewState.contactSuggestions) { suggestion in
                        suggestionRow(suggestion)
                    }
                }
            }

            if viewState.inviteLink != nil, !filteredInvites.isEmpty {
                Section("Пригласить в Сетку") {
                    ForEach(filteredInvites) { invite in
                        inviteRow(invite)
                    }
                }
            }

            if filteredContacts.isEmpty, filteredPhonebook.isEmpty, filteredInvites.isEmpty,
               viewState.contactSuggestions.isEmpty || !searchQuery.isEmpty,
               !viewState.isSyncingPhonebook {
                if searchQuery.isEmpty {
                    ContentUnavailableView("Нет контактов",
                                           systemImage: "person.2",
                                           description: Text("Нажмите +, чтобы добавить контакт"))
                } else {
                    ContentUnavailableView.search(text: context.searchQuery)
                }
            }

            if let error = viewState.error {
                Section {
                    Text(error)
                        .font(.compound.bodyMD)
                        .foregroundColor(.compound.textCriticalPrimary)
                }
            }
        }
        .compoundList()
        .onScrollPhaseChange { _, phase in
            SetkaScrollMotion.setScrolling(phase != .idle)
        }
        .refreshable {
            context.send(viewAction: .refresh)
        }
    }

    @ViewBuilder
    private var phonebookAccessSection: some View {
        switch context.viewState.phonebookAccess {
        case .notDetermined:
            Section {
                ListRow(label: .default(title: "Найти друзей из контактов",
                                        description: "Покажем, кто из вашей телефонной книги уже в Сетке",
                                        icon: \.userAdd),
                        kind: .button { context.send(viewAction: .syncPhonebook) })
            }
        case .denied:
            Section {
                ListRow(label: .default(title: "Нет доступа к контактам",
                                        description: "Разрешите доступ в Настройках iOS, чтобы находить друзей",
                                        icon: \.settings),
                        kind: .button {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        })
            }
        case .granted:
            if context.viewState.isSyncingPhonebook {
                Section {
                    SetkaLoadingView(message: "Ищем друзей в контактах…", style: .compact)
                }
            }
        }
    }

    private func inviteRow(_ invite: SetkaPhonebookInvite) -> some View {
        HStack(spacing: 12) {
            PlaceholderAvatarImage(name: invite.name, contentID: invite.id)
                .frame(width: Avatars.Size.user(on: .startChat).value,
                       height: Avatars.Size.user(on: .startChat).value)
                .clipShape(.circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(invite.name)
                    .font(.compound.bodyLGSemibold)
                    .foregroundColor(.compound.textPrimary)
                    .lineLimit(1)
                Text(invite.address)
                    .font(.compound.bodySM)
                    .foregroundColor(.compound.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if let inviteLink = context.viewState.inviteLink {
                ShareLink(item: L10n.inviteFriendsText(InfoPlistReader.main.bundleDisplayName, inviteLink.absoluteString)) {
                    Text("Пригласить")
                        .font(.compound.bodySMSemibold)
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private func contactRow(_ contact: SetkaEnrichedContact) -> some View {
        Button {
            context.send(viewAction: .selectContact(contact))
        } label: {
            HStack(spacing: 12) {
                LoadableAvatarImage(url: contact.avatarURL,
                                    name: contact.resolvedDisplayName,
                                    contentID: contact.userID ?? contact.contact.roomID,
                                    avatarSize: .user(on: .startChat),
                                    mediaProvider: mediaProvider)
                VStack(alignment: .leading, spacing: 4) {
                    Text(contact.resolvedDisplayName)
                        .font(.compound.bodyLGSemibold)
                        .foregroundColor(.compound.textPrimary)
                    if let presence = contact.presenceText {
                        Text(presence)
                            .font(.compound.bodySM)
                            .foregroundColor(.compound.textActionAccent)
                    }
                    if let email = contact.contact.email, !email.isEmpty {
                        Text(email)
                            .font(.compound.bodySM)
                            .foregroundColor(.compound.textSecondary)
                    }
                    if let phone = contact.contact.phone, !phone.isEmpty {
                        Text(phone)
                            .font(.compound.bodySM)
                            .foregroundColor(.compound.textSecondary)
                    }
                }
                Spacer()
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                context.send(viewAction: .selectContact(contact))
            } label: {
                Label("Открыть чат", systemImage: "message")
            }
            Button {
                context.send(viewAction: .editContact(contact))
            } label: {
                Label("Изменить", systemImage: "pencil")
            }
            Button(role: .destructive) {
                context.send(viewAction: .confirmDelete(contact))
            } label: {
                Label("Удалить", systemImage: "trash")
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                context.send(viewAction: .confirmDelete(contact))
            } label: {
                Label("Удалить", systemImage: "trash")
            }
        }
        .swipeActions(edge: .leading) {
            Button {
                context.send(viewAction: .editContact(contact))
            } label: {
                Label("Изменить", systemImage: "pencil")
            }
            .tint(.compound.textActionAccent)
        }
    }

    private func suggestionRow(_ suggestion: SetkaContactSuggestion) -> some View {
        HStack(spacing: 12) {
            LoadableAvatarImage(url: suggestion.avatarURL,
                                name: suggestion.displayName,
                                contentID: suggestion.userID,
                                avatarSize: .user(on: .startChat),
                                mediaProvider: mediaProvider)
            VStack(alignment: .leading, spacing: 2) {
                Text(suggestion.displayName)
                    .font(.compound.bodyLGSemibold)
                Text(suggestion.reason)
                    .font(.compound.bodySM)
                    .foregroundColor(.compound.textSecondary)
            }
            Spacer()
            Button("Добавить") {
                context.send(viewAction: .addContactSuggestion(suggestion))
            }
            .font(.compound.bodySMSemibold)
            .disabled(context.viewState.isAddingContact)
        }
    }

    private func phonebookRow(_ suggestion: SetkaPhonebookSuggestion) -> some View {
        HStack(spacing: 12) {
            LoadableAvatarImage(url: suggestion.user.avatarURL,
                                name: suggestion.contactName,
                                contentID: suggestion.user.userID,
                                avatarSize: .user(on: .startChat),
                                mediaProvider: mediaProvider)
            VStack(alignment: .leading, spacing: 2) {
                Text(suggestion.contactName)
                    .font(.compound.bodyLGSemibold)
                    .foregroundColor(.compound.textPrimary)
                    .lineLimit(1)
                Text(suggestion.user.displayName.map { "\($0) · \(suggestion.query)" } ?? suggestion.query)
                    .font(.compound.bodySM)
                    .foregroundColor(.compound.textSecondary)
                    .lineLimit(1)
            }
            Spacer()
            Button("Добавить") {
                context.send(viewAction: .addPhonebookSuggestion(suggestion))
            }
            .font(.compound.bodySMSemibold)
            .disabled(context.viewState.isAddingContact)
        }
    }
}

private struct SetkaContactsTabToolbarSessionObserver: ViewModifier {
    let userSession: UserSessionProtocol?
    @Binding var userAvatarURL: URL?
    @Binding var userDisplayName: String?
    @Binding var requiresExtraAccountSetup: Bool

    func body(content: Content) -> some View {
        if let userSession {
            content
                .onReceive(userSession.clientProxy.userAvatarURLPublisher.receive(on: DispatchQueue.main)) { userAvatarURL = $0 }
                .onReceive(userSession.clientProxy.userDisplayNamePublisher.receive(on: DispatchQueue.main)) { userDisplayName = $0 }
                .onReceive(userSession.sessionSecurityStatePublisher.receive(on: DispatchQueue.main)) { securityState in
                    switch securityState.recoveryState {
                    case .disabled, .incomplete:
                        requiresExtraAccountSetup = true
                    default:
                        requiresExtraAccountSetup = false
                    }
                }
        } else {
            content
        }
    }
}
