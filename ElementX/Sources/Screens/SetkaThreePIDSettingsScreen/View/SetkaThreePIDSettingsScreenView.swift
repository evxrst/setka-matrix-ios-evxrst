//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

struct SetkaThreePIDSettingsScreenView: View {
    @ObservedObject var context: SetkaThreePIDSettingsScreenViewModel.Context
    @Environment(\.dismiss) private var dismiss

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
            if context.viewState.allowsSkip {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Позже") {
                        dismiss()
                    }
                }
            }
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

                Section("Код подтверждения") {
                    TextField("Код из письма", text: $context.verificationCode)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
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

    private var content: some View {
        List {
            let emails = context.viewState.threePids.filter { $0.medium == .email }
            let phones = context.viewState.threePids.filter { $0.medium == .msisdn }

            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Почта нужна, чтобы войти и получать коды", systemImage: "1.circle.fill")
                    Label("Телефон можно не добавлять", systemImage: "2.circle")
                    Label("Код на номер приходит на почту, номер пишите с +", systemImage: "3.circle")
                }
                .font(.compound.bodySM)
                .foregroundStyle(Color.compound.textSecondary)
                .padding(.vertical, 4)
            }

            if emails.isEmpty {
                Section("Почта") {
                    if let suggested = context.viewState.suggestedEmail, !suggested.isEmpty {
                        Label(suggested, systemImage: "checkmark.seal")
                            .font(.compound.bodyMD)
                        Text("Эта почта уже есть во входе через auth.setka-matrix.ru. Подтвердите её кодом из письма.")
                            .font(.compound.bodySM)
                            .foregroundStyle(Color.compound.textSecondary)
                    }
                    TextField("name@mail.ru", text: $context.newEmail)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                    Button("Отправить код на почту") {
                        context.send(viewAction: .addEmail(context.newEmail))
                    }
                    .disabled(context.newEmail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            Section("Добавить телефон") {
                TextField("+79991234567", text: $context.newPhone)
                    .keyboardType(.phonePad)
                    .textContentType(.telephoneNumber)
                Text(emails.isEmpty && context.viewState.suggestedEmail == nil
                    ? "Сначала подтвердите почту. Без неё сервер не примет номер."
                    : "8 999… мы сами превратим в +7999…. Код придёт на почту.")
                    .font(.compound.bodySM)
                    .foregroundStyle(Color.compound.textSecondary)
                Button("Отправить код") {
                    context.send(viewAction: .addPhone(context.newPhone))
                }
                .disabled(context.newPhone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if !emails.isEmpty {
                Section("Привязанная почта") {
                    ForEach(emails) { threePid in
                        HStack(spacing: 8) {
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
                Section("Привязанные номера") {
                    ForEach(phones) { threePid in
                        HStack(spacing: 8) {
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

            if context.viewState.threePids.isEmpty, context.viewState.suggestedEmail == nil {
                Section {
                    Text("Пока ничего не привязано. Почту можно подтвердить сейчас или нажать «Позже» и вернуться из настроек.")
                        .font(.compound.bodySM)
                        .foregroundStyle(Color.compound.textSecondary)
                }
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
