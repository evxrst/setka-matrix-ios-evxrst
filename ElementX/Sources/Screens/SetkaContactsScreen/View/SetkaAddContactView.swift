//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

struct SetkaAddContactView: View {
    @ObservedObject var context: SetkaContactsScreenViewModel.Context
    var mediaProvider: MediaProviderProtocol?

    var body: some View {
        Form {
            Section {
                TextField("Поиск по имени, @id, email или телефону", text: $context.addSearchQuery)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onChange(of: context.addSearchQuery) { _, newValue in
                        context.send(viewAction: .searchUsers(newValue))
                    }
            }

            if context.viewState.isSearching {
                Section {
                    SetkaLoadingView(message: "Поиск…", style: .compact)
                }
            } else if !context.viewState.searchResults.isEmpty {
                Section("Результаты") {
                    ForEach(context.viewState.searchResults) { user in
                        Button {
                            context.selectedSearchUserID = user.userID
                            if context.addDisplayName.isEmpty {
                                context.addDisplayName = user.displayName ?? user.userID
                            }
                        } label: {
                            HStack(spacing: 12) {
                                LoadableAvatarImage(url: user.avatarURL,
                                                    name: user.displayName,
                                                    contentID: user.userID,
                                                    avatarSize: .user(on: .startChat),
                                                    mediaProvider: mediaProvider)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(user.displayName ?? user.userID)
                                        .font(.compound.bodyLGSemibold)
                                        .foregroundColor(.compound.textPrimary)
                                    Text(user.userID)
                                        .font(.compound.bodySM)
                                        .foregroundColor(.compound.textSecondary)
                                }
                                Spacer()
                                if context.selectedSearchUserID == user.userID {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(.compound.iconAccentTertiary)
                                }
                            }
                        }
                    }
                }
            }

            Section("Контакт") {
                TextField("Имя", text: $context.addDisplayName)
                TextField("Email", text: $context.addEmail)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Телефон", text: $context.addPhone)
                    .keyboardType(.phonePad)
            }

            if let error = context.viewState.error {
                Section {
                    Text(error)
                        .foregroundColor(.compound.textCriticalPrimary)
                }
            }
        }
        .navigationTitle("Добавить контакт")
        .navigationBarTitleDisplayMode(.inline)
        .setkaLoadingOverlay(context.viewState.isAddingContact, message: "Добавление…")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.actionCancel) {
                    context.send(viewAction: .dismissAddContact)
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                if context.viewState.isAddingContact {
                    ProgressView()
                        .tint(.compound.iconAccentPrimary)
                } else {
                    Button("Добавить") {
                        context.send(viewAction: .addContact)
                    }
                    .disabled(context.viewState.searchResults.isEmpty && context.addSearchQuery.count < 2)
                }
            }
        }
    }
}
