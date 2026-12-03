//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

struct SetkaSettingsHubView: View {
    let clientProxy: ClientProxyProtocol
    let contactsViewModel: SetkaContactsScreenViewModel
    let appSettings: AppSettings
    var mediaProvider: MediaProviderProtocol?

    @State private var navigateTo: SetkaDestination?

    enum SetkaDestination: Hashable {
        case profile
        case plus
        case privacy
        case threePIDs
        case contacts
        case stickerPacks
        case customization
    }

    var body: some View {
        List {
            Section("Профиль") {
                Button {
                    navigateTo = .profile
                } label: {
                    Label("Мой профиль", systemImage: "person.circle")
                        .foregroundColor(.compound.textPrimary)
                }
            }

            Section("Подписка") {
                Button {
                    navigateTo = .plus
                } label: {
                    Label("Сетка Плюс", systemImage: "star.circle")
                        .foregroundColor(.compound.textPrimary)
                }
            }

            Section("Коммуникация") {
                Button {
                    navigateTo = .contacts
                } label: {
                    Label("Контакты", systemImage: "person.2")
                        .foregroundColor(.compound.textPrimary)
                }

                Button {
                    navigateTo = .stickerPacks
                } label: {
                    Label("Стикеры и эмодзи", systemImage: "face.smiling")
                        .foregroundColor(.compound.textPrimary)
                }
            }

            Section("Настройки") {
                Button {
                    navigateTo = .privacy
                } label: {
                    Label("Приватность", systemImage: "lock.shield")
                        .foregroundColor(.compound.textPrimary)
                }

                Button {
                    navigateTo = .threePIDs
                } label: {
                    Label("Email и телефон", systemImage: "envelope")
                        .foregroundColor(.compound.textPrimary)
                }

                Button {
                    navigateTo = .customization
                } label: {
                    Label("Оформление", systemImage: "paintbrush")
                        .foregroundColor(.compound.textPrimary)
                }
            }
        }
        .compoundList()
        .navigationTitle("Сетка")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $navigateTo) { destination in
            switch destination {
            case .profile:
                SetkaProfileScreenView(context: makeProfileViewModel().context,
                                       mediaProvider: mediaProvider,
                                       clientProxy: clientProxy)
            case .plus:
                SetkaPlusScreenView(context: makeSetkaPlusViewModel().context)
            case .privacy:
                SetkaPrivacyScreenView(context: makePrivacyViewModel().context)
            case .threePIDs:
                SetkaThreePIDSettingsScreenView(context: makeThreePIDViewModel().context)
            case .contacts:
                SetkaContactsScreenView(context: contactsViewModel.context, mediaProvider: mediaProvider)
            case .stickerPacks:
                SetkaStickerPacksScreenView(context: makeStickerPacksViewModel().context, roomID: nil, mediaProvider: mediaProvider)
            case .customization:
                SetkaCustomizationScreenView(context: makeCustomizationViewModel().context)
            }
        }
    }

    private func makeProfileViewModel() -> SetkaProfileScreenViewModel {
        SetkaProfileScreenViewModel(userID: clientProxy.userID,
                                    isOwnUser: true,
                                    setkaAPIService: SetkaAPIService(clientProxy: clientProxy),
                                    clientProxy: clientProxy)
    }

    private func makeSetkaPlusViewModel() -> SetkaPlusScreenViewModel {
        SetkaPlusScreenViewModel(setkaAPIService: SetkaAPIService(clientProxy: clientProxy))
    }

    private func makePrivacyViewModel() -> SetkaPrivacyScreenViewModel {
        SetkaPrivacyScreenViewModel(setkaAPIService: SetkaAPIService(clientProxy: clientProxy))
    }

    private func makeThreePIDViewModel() -> SetkaThreePIDSettingsScreenViewModel {
        SetkaThreePIDSettingsScreenViewModel(setkaAPIService: SetkaAPIService(clientProxy: clientProxy))
    }

    private func makeStickerPacksViewModel() -> SetkaStickerPacksScreenViewModel {
        SetkaStickerPacksScreenViewModel(setkaAPIService: SetkaAPIService(clientProxy: clientProxy))
    }

    private func makeCustomizationViewModel() -> SetkaCustomizationScreenViewModel {
        SetkaCustomizationScreenViewModel(store: .shared,
                                          appSettings: appSettings,
                                          setkaAPIService: SetkaAPIService(clientProxy: clientProxy))
    }
}
