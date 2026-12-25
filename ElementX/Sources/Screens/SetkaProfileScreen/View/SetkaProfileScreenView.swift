//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import Mantis
import PhotosUI
import SwiftUI
import UIKit

struct SetkaProfileScreenView: View {
    @ObservedObject var context: SetkaProfileScreenViewModel.Context
    var mediaProvider: MediaProviderProtocol?
    var clientProxy: ClientProxyProtocol?

    @State private var backgroundPickerItem: PhotosPickerItem?
    @State private var avatarPickerItem: PhotosPickerItem?
    @State private var avatarCropImage: UIImage?
    @State private var copyNotice: String?

    var body: some View {
        Group {
            if context.viewState.isLoading {
                SetkaLoadingView(message: "Загрузка профиля…")
            } else if let error = context.viewState.error, context.viewState.profile == nil {
                VStack(spacing: 16) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.largeTitle)
                        .foregroundColor(.compound.textSecondary)
                    Text(error)
                        .font(.compound.bodyMD)
                        .foregroundColor(.compound.textSecondary)
                        .multilineTextAlignment(.center)
                    Button(L10n.actionRetry) {
                        context.send(viewAction: .refresh)
                    }
                    .buttonStyle(.compound(.secondary))
                }
                .padding()
            } else {
                profileContent
            }
        }
        .navigationTitle(context.viewState.isOwnUser ? "Мой профиль" : "Профиль")
        .navigationBarTitleDisplayMode(.inline)
        .setkaLoadingOverlay(context.viewState.isSaving, message: "Сохранение…")
        .navigationDestination(isPresented: $context.isEditingProfile) {
            editProfileDestination
        }
        .sheet(item: $context.showEmojiPickerFor) { target in
            emojiPickerSheet(for: target)
        }
        .fullScreenCover(isPresented: $context.showPlusPromo) {
            if let clientProxy {
                SetkaPlusPromoView(clientProxy: clientProxy)
            }
        }
    }

    private var editProfileDestination: some View {
        Form {
            Section {
                editPreviewHeader
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)

            Section("Медиа") {
                if context.viewState.canEditAvatar {
                    PhotosPicker(selection: $avatarPickerItem, matching: .images) {
                        Label("Изменить аватар", systemImage: "camera.fill")
                    }
                }
                
                if context.viewState.isPlusActive {
                    PhotosPicker(selection: $backgroundPickerItem, matching: .images) {
                        Label("Изменить фон профиля", systemImage: "photo.on.rectangle")
                    }
                } else {
                    Button {
                        context.showPlusPromo = true
                    } label: {
                        Label("Фон профиля — Сетка Плюс", systemImage: "photo.on.rectangle")
                    }
                }
            }

            if context.viewState.canEditDisplayName {
                Section("Имя") {
                    TextField("Отображаемое имя", text: $context.editDisplayName)
                }
            }

            Section("О себе") {
                TextField("Расскажите о себе", text: $context.editBio, axis: .vertical)
                    .lineLimit(3...6)
            }

            Section("Цвет профиля") {
                TextField("#RRGGBB", text: $context.editColorHex)
                    .autocapitalization(.none)
                    .autocorrectionDisabled()
                if let color = SetkaCustomization.parseColor(context.viewState.bindings.editColorHex) {
                    HStack {
                        Circle()
                            .fill(color)
                            .frame(width: 24, height: 24)
                        Text("Предпросмотр")
                            .font(.compound.bodyMD)
                            .foregroundColor(.compound.textSecondary)
                    }
                }
            }

            if context.viewState.canEditAvatar,
               context.viewState.avatarURL != nil || context.viewState.bindings.pendingAvatarData != nil {
                Section {
                    Button("Убрать аватар", role: .destructive) {
                        context.send(viewAction: .clearAvatar)
                    }
                }
            }

            if context.viewState.isPlusActive, hasBackground {
                Section {
                    Button("Убрать фон профиля", role: .destructive) {
                        context.send(viewAction: .clearBackground)
                    }
                }
            }
        }
        .compoundList()
        .navigationTitle("Редактирование")
        .navigationBarTitleDisplayMode(.inline)
        .setkaLoadingOverlay(context.viewState.isSaving, message: "Сохранение…")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if context.viewState.isSaving {
                    ProgressView()
                        .tint(.compound.iconAccentPrimary)
                } else {
                    Button(L10n.actionSave) {
                        context.send(viewAction: .saveProfile)
                    }
                }
            }
        }
        .onChange(of: backgroundPickerItem) { _, newItem in
            guard let newItem else { return }
            Task { await loadPickedBackground(newItem) }
        }
        .onChange(of: avatarPickerItem) { _, newItem in
            guard let newItem else { return }
            Task { await loadPickedAvatar(newItem) }
        }
        .fullScreenCover(isPresented: Binding(get: { avatarCropImage != nil },
                                              set: { if !$0 { avatarCropImage = nil } })) {
            if let avatarCropImage {
                SetkaAvatarCropper(image: avatarCropImage) { cropped in
                    guard let data = cropped.jpegData(compressionQuality: 0.9) else { return }
                    context.send(viewAction: .setAvatarImage(data: data, mimeType: "image/jpeg"))
                    self.avatarCropImage = nil
                } onCancel: {
                    self.avatarCropImage = nil
                }
                .ignoresSafeArea()
            }
        }
    }

    private func emojiPickerSheet(for target: SetkaProfileEmojiTarget) -> some View {
        SetkaProfileEmojiPickerView(title: target == .badge ? "Эмодзи-бейдж" : "Эмодзи-статус",
                                    emojiPacks: context.viewState.emojiPacks,
                                    mediaProvider: mediaProvider,
                                    currentMxc: target == .badge
                                        ? context.viewState.bindings.editBadgeEmojiMxc
                                        : context.viewState.bindings.editStatusEmojiMxc) { mxc in
            switch target {
            case .badge:
                context.send(viewAction: .setBadgeEmoji(mxc))
            case .status:
                context.send(viewAction: .setStatusEmoji(mxc))
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var editPreviewHeader: some View {
        SetkaProfileHeaderView(displayName: context.viewState.displayName ?? context.viewState.userID,
                               colorHex: context.viewState.bindings.editColorHex,
                               backgroundMxc: editPreviewBackgroundMxc,
                               pendingBackgroundData: context.viewState.bindings.pendingBackgroundData,
                               badgeEmojiMxc: context.viewState.bindings.editBadgeEmojiMxc,
                               statusEmojiMxc: context.viewState.bindings.editStatusEmojiMxc,
                               mediaProvider: mediaProvider,
                               onBadgeTap: {
                                   if context.viewState.isPlusActive {
                                       context.send(viewAction: .openEmojiPicker(.badge))
                                   } else {
                                       context.showPlusPromo = true
                                   }
                               },
                               onStatusTap: {
                                   if context.viewState.isPlusActive {
                                       context.send(viewAction: .openEmojiPicker(.status))
                                   } else {
                                       context.showPlusPromo = true
                                   }
                               }) {
            editProfileAvatar
        }
    }

    private var profileContent: some View {
        List {
            Section {
                SetkaProfileHeaderView(displayName: context.viewState.displayName ?? context.viewState.userID,
                                       colorHex: context.viewState.profile?.color,
                                       backgroundMxc: context.viewState.profile?.backgroundMxc,
                                       badgeEmojiMxc: context.viewState.profile?.badgeEmojiMxc,
                                       statusEmojiMxc: context.viewState.profile?.statusEmojiMxc,
                                       subtitle: context.viewState.presenceText,
                                       detailsText: context.viewState.userID,
                                       mediaProvider: mediaProvider,
                                       onBadgeTap: context.viewState.isOwnUser ? { context.send(viewAction: .openEmojiPicker(.badge)) } : nil,
                                       onStatusTap: context.viewState.isOwnUser ? { context.send(viewAction: .openEmojiPicker(.status)) } : nil,
                                       onDetailsTap: copyUsername,
                                       avatar: {
                                           profileAvatar(size: .user(on: .memberDetails))
                                       })
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)

            if context.viewState.isOwnUser, context.viewState.profile != nil {
                Section {
                    ListRow(label: .action(title: "Редактировать профиль", icon: \.edit),
                            kind: .button {
                                context.send(viewAction: .edit)
                            })
                }
            }

            if let profile = context.viewState.profile {
                if let bio = profile.bio, !bio.isEmpty {
                    Section("О себе") {
                        Text(bio)
                            .font(.compound.bodyMD)
                    }
                }

                if let email = profile.email, !email.isEmpty {
                    Section("Email") {
                        Text(email)
                            .font(.compound.bodyMD)
                    }
                }

                if let phone = profile.phone, !phone.isEmpty {
                    Section("Телефон") {
                        Text(phone)
                            .font(.compound.bodyMD)
                    }
                }
            }
        }
        .compoundList()
        .overlay(alignment: .bottom) {
            if let copyNotice {
                Text(copyNotice)
                    .font(.compound.bodySMSemibold)
                    .foregroundStyle(Color.compound.textOnSolidPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.compound.bgActionPrimaryRest, in: Capsule())
                    .padding(.bottom, 24)
                    .transition(.opacity)
            }
        }
        .scrollContentBackground(.hidden)
        .background {
            SetkaProfilePageWallpaper(backgroundMxc: context.viewState.profile?.backgroundMxc,
                                      colorHex: context.viewState.profile?.color,
                                      mediaProvider: mediaProvider)
        }
        .refreshable {
            context.send(viewAction: .refresh)
        }
    }

    @ViewBuilder
    private func profileAvatar(size: Avatars.Size) -> some View {
        if let data = context.viewState.bindings.pendingAvatarData,
           let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size.value, height: size.value)
                .clipShape(Circle())
        } else {
            LoadableAvatarImage(url: context.viewState.avatarURL,
                                name: context.viewState.displayName,
                                contentID: context.viewState.userID,
                                avatarSize: size,
                                mediaProvider: mediaProvider)
        }
    }

    private func copyUsername() {
        let userID = context.viewState.userID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !userID.isEmpty else { return }
        UIPasteboard.general.string = userID
        withAnimation(.easeOut(duration: 0.2)) {
            copyNotice = L10n.commonCopiedToClipboard
        }
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.2)) {
                    if copyNotice == L10n.commonCopiedToClipboard {
                        copyNotice = nil
                    }
                }
            }
        }
    }

    private var editProfileAvatar: some View {
        profileAvatar(size: .user(on: .memberDetails))
    }

    private var hasBackground: Bool {
        context.viewState.bindings.pendingBackgroundData != nil
            || !(context.viewState.bindings.editBackgroundMxc?.isEmpty ?? true)
    }

    private var editPreviewBackgroundMxc: String? {
        context.viewState.bindings.editBackgroundMxc
    }

    private func loadPickedBackground(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self) else { return }
        let mimeType = item.supportedContentTypes.first?.preferredMIMEType ?? "image/jpeg"
        await MainActor.run {
            context.send(viewAction: .setBackgroundImage(data: data, mimeType: mimeType))
            backgroundPickerItem = nil
        }
    }

    private func loadPickedAvatar(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data) else { return }
        await MainActor.run {
            avatarCropImage = image
            avatarPickerItem = nil
        }
    }
}

/// Square crop with the rule-of-thirds grid before a profile photo is saved.
private struct SetkaAvatarCropper: UIViewControllerRepresentable {
    let image: UIImage
    var onCrop: (UIImage) -> Void
    var onCancel: () -> Void

    func makeUIViewController(context: Context) -> CropViewController {
        var config = Mantis.Config()
        config.presetFixedRatioType = .alwaysUsingOnePresetFixedRatio(ratio: 1)
        config.cropToolbarConfig.toolbarButtonOptions = [.reset]
        let controller = Mantis.cropViewController(image: image, config: config)
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: CropViewController, context: Context) { }

    func makeCoordinator() -> Coordinator {
        Coordinator(onCrop: onCrop, onCancel: onCancel)
    }

    final class Coordinator: NSObject, CropViewControllerDelegate {
        let onCrop: (UIImage) -> Void
        let onCancel: () -> Void

        init(onCrop: @escaping (UIImage) -> Void, onCancel: @escaping () -> Void) {
            self.onCrop = onCrop
            self.onCancel = onCancel
        }

        func cropViewControllerDidCrop(_ cropViewController: CropViewController,
                                       cropped: UIImage,
                                       transformation: Transformation,
                                       cropInfo: CropInfo) {
            onCrop(cropped)
        }

        func cropViewControllerDidCancel(_ cropViewController: CropViewController, original: UIImage) {
            onCancel()
        }
    }
}

extension SetkaProfileEmojiTarget: Identifiable {
    var id: Self {
        self
    }
}
