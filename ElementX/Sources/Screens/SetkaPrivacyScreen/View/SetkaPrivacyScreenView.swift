//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

struct SetkaPrivacyScreenView: View {
    @ObservedObject var context: SetkaPrivacyScreenViewModel.Context

    var body: some View {
        Group {
            if context.viewState.isLoading {
                SetkaLoadingView(message: "Загрузка…")
            } else {
                content
            }
        }
        .navigationTitle("Приватность")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var content: some View {
        List {
            if let privacy = context.viewState.privacy {
                Section("Видимость") {
                    visibilityRow(title: "Последний вход", selection: privacy.lastSeenVisibility) { visibility in
                        context.send(viewAction: .setLastSeenVisibility(visibility))
                    }
                    visibilityRow(title: "Телефон", selection: privacy.phoneVisibility) { visibility in
                        context.send(viewAction: .setPhoneVisibility(visibility))
                    }
                    visibilityRow(title: "Email", selection: privacy.emailVisibility) { visibility in
                        context.send(viewAction: .setEmailVisibility(visibility))
                    }
                    visibilityRow(title: UntranslatedL10n.screenSetkaPrivacyCallVisibility, selection: privacy.callVisibility) { visibility in
                        context.send(viewAction: .setCallVisibility(visibility))
                    }
                }

                Section("Поиск") {
                    Toggle("Email доступен для поиска", isOn: Binding(
                        get: { privacy.discoverableEmail },
                        set: { _ in context.send(viewAction: .toggleDiscoverableEmail) }
                    ))
                    Toggle("Телефон доступен для поиска", isOn: Binding(
                        get: { privacy.discoverableMsisdn },
                        set: { _ in context.send(viewAction: .toggleDiscoverableMsisdn) }
                    ))
                }
            }

            if let error = context.viewState.error {
                Section {
                    Text(error)
                        .font(.compound.bodyMD)
                        .foregroundColor(.compound.textCriticalPrimary)
                }
            }
        }
        .compoundList()
        .refreshable {
            context.send(viewAction: .refresh)
        }
    }

    @ViewBuilder
    private func visibilityRow(title: String, selection: SetkaVisibility, onChange: @escaping (SetkaVisibility) -> Void) -> some View {
        NavigationLink {
            List {
                ForEach(SetkaVisibility.allCases, id: \.self) { visibility in
                    Button {
                        onChange(visibility)
                    } label: {
                        HStack {
                            Text(visibility.displayName)
                                .foregroundColor(.compound.textPrimary)
                            Spacer()
                            if visibility == selection {
                                Image(systemName: "checkmark")
                                    .foregroundColor(.compound.textActionAccent)
                            }
                        }
                    }
                }
            }
            .compoundList()
            .navigationTitle(title)
        } label: {
            HStack {
                Text(title)
                Spacer()
                Text(selection.displayName)
                    .foregroundColor(.compound.textSecondary)
            }
        }
    }
}
