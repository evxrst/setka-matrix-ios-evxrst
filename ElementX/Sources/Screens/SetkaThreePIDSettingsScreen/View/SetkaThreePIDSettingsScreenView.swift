//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

struct SetkaThreePIDSettingsScreenView: View {
    @ObservedObject var context: SetkaThreePIDSettingsScreenViewModel.Context

    var body: some View {
        Group {
            if context.viewState.isLoading {
                SetkaLoadingView(message: "Загрузка…")
            } else {
                content
            }
        }
        .navigationTitle("Email и телефон")
        .navigationBarTitleDisplayMode(.inline)
        .alert(item: $context.alertInfo)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Добавить email") {
                        context.showAddEmailSheet = true
                    }
                    Button("Добавить телефон") {
                        context.showAddPhoneSheet = true
                    }
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $context.showAddEmailSheet) {
            ElementNavigationStack {
                Form {
                    TextField("Email", text: $context.newEmail)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .autocapitalization(.none)
                }
                .navigationTitle("Добавить email")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Отмена") {
                            context.showAddEmailSheet = false
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Добавить") {
                            context.send(viewAction: .addEmail(context.newEmail))
                        }
                        .disabled(context.newEmail.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $context.showAddPhoneSheet) {
            ElementNavigationStack {
                Form {
                    TextField("Телефон", text: $context.newPhone)
                        .keyboardType(.phonePad)
                        .textContentType(.telephoneNumber)
                }
                .navigationTitle("Добавить телефон")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Отмена") {
                            context.showAddPhoneSheet = false
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Добавить") {
                            context.send(viewAction: .addPhone(context.newPhone))
                        }
                        .disabled(context.newPhone.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $context.showVerifySheet) {
            verifySheet
        }
    }

    @ViewBuilder
    private var verifySheet: some View {
        ElementNavigationStack {
            Form {
                if let message = context.viewState.successMessage {
                    Section {
                        Text(message)
                            .font(.compound.bodyMD)
                            .foregroundColor(.compound.textSecondary)
                    }
                }

                if context.viewState.pendingVerification?.medium == .msisdn {
                    Section("Код подтверждения") {
                        TextField("Код из письма", text: $context.verificationCode)
                            .keyboardType(.numberPad)
                    }
                }

                Section("Пароль") {
                    SecureField("Пароль аккаунта", text: $context.password)
                        .textContentType(.password)
                }

                if let error = context.viewState.error {
                    Section {
                        Text(error)
                            .font(.compound.bodyMD)
                            .foregroundColor(.compound.textCriticalPrimary)
                    }
                }
            }
            .navigationTitle("Подтверждение")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(context.viewState.isVerifying)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.actionCancel) {
                        context.send(viewAction: .cancelVerification)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if context.viewState.isVerifying {
                        ProgressView()
                            .tint(.compound.iconAccentPrimary)
                    } else {
                        Button("Подтвердить") {
                            context.send(viewAction: .submitVerification)
                        }
                    }
                }
            }
        }
        .presentationDetents([.medium])
        .setkaLoadingOverlay(context.viewState.isVerifying, message: "Проверка…")
    }

    private func deleteAlert(for threePid: SetkaThreePid, title: String) -> AlertInfo<SetkaThreePIDSettingsScreenAlertType> {
        AlertInfo(id: .deleteConfirm(threePid),
                  title: title,
                  message: "Вы уверены, что хотите удалить \(threePid.address)?",
                  primaryButton: .init(title: "Удалить", role: .destructive) {
                      context.send(viewAction: .deleteThreePid(threePid))
                  },
                  secondaryButton: .init(title: L10n.actionCancel, role: .cancel, action: nil))
    }

    @ViewBuilder
    private var content: some View {
        List {
            let emails = context.viewState.threePids.filter { $0.medium == .email }
            let phones = context.viewState.threePids.filter { $0.medium == .msisdn }

            if !emails.isEmpty {
                Section("Email") {
                    ForEach(emails) { threePid in
                        HStack {
                            Image(systemName: "envelope")
                            Text(threePid.address)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                context.alertInfo = deleteAlert(for: threePid, title: "Удалить email?")
                            } label: {
                                Label("Удалить", systemImage: "trash")
                            }
                        }
                    }
                }
            }

            if !phones.isEmpty {
                Section("Телефон") {
                    ForEach(phones) { threePid in
                        HStack {
                            Image(systemName: "phone")
                            Text(threePid.address)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                context.alertInfo = deleteAlert(for: threePid, title: "Удалить телефон?")
                            } label: {
                                Label("Удалить", systemImage: "trash")
                            }
                        }
                    }
                }
            }

            if context.viewState.threePids.isEmpty {
                ContentUnavailableView("Нет привязанных данных",
                                       systemImage: "envelope.open",
                                       description: Text("Добавьте email или телефон"))
            }

            if let error = context.viewState.error {
                Section {
                    Text(error)
                        .font(.compound.bodyMD)
                        .foregroundColor(.compound.textCriticalPrimary)
                }
            }

            if let success = context.viewState.successMessage {
                Section {
                    Text(success)
                        .font(.compound.bodyMD)
                        .foregroundColor(.compound.textSuccessPrimary)
                }
            }
        }
        .compoundList()
        .refreshable {
            context.send(viewAction: .refresh)
        }
    }
}
