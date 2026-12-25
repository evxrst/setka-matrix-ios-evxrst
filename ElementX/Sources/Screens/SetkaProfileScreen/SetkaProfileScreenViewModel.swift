//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation

final class SetkaProfileScreenViewModel: StateStoreViewModel<SetkaProfileScreenViewState, SetkaProfileScreenViewAction>, SetkaProfileScreenViewModelProtocol {
    private let setkaAPIService: SetkaAPIServiceProtocol
    private let clientProxy: ClientProxyProtocol?
    private let mediaUploadingPreprocessor: MediaUploadingPreprocessor?
    private let userID: String
    private let isOwnUser: Bool

    private let actionsSubject = PassthroughSubject<SetkaProfileScreenViewModelAction, Never>()
    var actions: AnyPublisher<SetkaProfileScreenViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }

    init(userID: String,
         isOwnUser: Bool,
         setkaAPIService: SetkaAPIServiceProtocol,
         clientProxy: ClientProxyProtocol? = nil,
         mediaUploadingPreprocessor: MediaUploadingPreprocessor? = nil) {
        self.userID = userID
        self.isOwnUser = isOwnUser
        self.setkaAPIService = setkaAPIService
        self.clientProxy = clientProxy
        self.mediaUploadingPreprocessor = mediaUploadingPreprocessor

        super.init(initialViewState: SetkaProfileScreenViewState(userID: userID,
                                                                 isOwnUser: isOwnUser,
                                                                 bindings: .init()))
        Task { await loadProfile() }
    }

    override func process(viewAction: SetkaProfileScreenViewAction) {
        switch viewAction {
        case .refresh:
            Task { await loadProfile() }
        case .edit:
            populateEditBindings()
            state.bindings.isEditingProfile = true
            Task { await loadPlusAndEmojiPacks() }
        case .saveProfile:
            Task { await saveProfile() }
        case .setBadgeEmoji(let mxc):
            state.bindings.editBadgeEmojiMxc = mxc
            state.bindings.showEmojiPickerFor = nil
        case .setStatusEmoji(let mxc):
            state.bindings.editStatusEmojiMxc = mxc
            state.bindings.showEmojiPickerFor = nil
        case .clearBadgeEmoji:
            state.bindings.editBadgeEmojiMxc = ""
        case .clearStatusEmoji:
            state.bindings.editStatusEmojiMxc = ""
        case .setBackgroundImage(let data, let mimeType):
            guard state.isPlusActive else {
                state.bindings.showPlusPromo = true
                return
            }
            state.bindings.pendingBackgroundData = data
            state.bindings.pendingBackgroundMimeType = mimeType
            state.bindings.editBackgroundMxc = nil
        case .setAvatarImage(let data, let mimeType):
            guard state.canEditAvatar else { return }
            state.bindings.pendingAvatarData = data
            state.bindings.pendingAvatarMimeType = mimeType
            state.bindings.removeAvatar = false
        case .clearAvatar:
            guard state.canEditAvatar else { return }
            state.bindings.pendingAvatarData = nil
            state.bindings.pendingAvatarMimeType = nil
            state.bindings.removeAvatar = true
        case .clearBackground:
            state.bindings.pendingBackgroundData = nil
            state.bindings.pendingBackgroundMimeType = nil
            state.bindings.editBackgroundMxc = ""
        case .openEmojiPicker(let target):
            guard state.isPlusActive else {
                state.bindings.showPlusPromo = true
                return
            }
            state.bindings.showEmojiPickerFor = target
        case .closeEmojiPicker:
            state.bindings.showEmojiPickerFor = nil
        case .dismiss:
            actionsSubject.send(.dismiss)
        }
    }

    private func populateEditBindings() {
        state.bindings.editDisplayName = state.displayName ?? ""
        state.bindings.editBio = state.profile?.bio ?? ""
        state.bindings.editColorHex = state.profile?.color ?? ""
        state.bindings.editBadgeEmojiMxc = state.profile?.badgeEmojiMxc
        state.bindings.editStatusEmojiMxc = state.profile?.statusEmojiMxc
        state.bindings.editBackgroundMxc = state.profile?.backgroundMxc
        state.bindings.pendingBackgroundData = nil
        state.bindings.pendingBackgroundMimeType = nil
        state.bindings.pendingAvatarData = nil
        state.bindings.pendingAvatarMimeType = nil
        state.bindings.removeAvatar = false
    }

    private func loadPlusAndEmojiPacks() async {
        async let subscription = setkaAPIService.getSubscription()
        async let packs = setkaAPIService.getStickerPacks()

        if case .success(let sub) = await subscription {
            state.isPlusActive = sub?.isActive == true
        }
        if case .success(let allPacks) = await packs {
            state.emojiPacks = allPacks.filter { $0.kind == .emoji }
        }
    }

    private func saveProfile() async {
        state.isSaving = true
        state.error = nil

        if let matrixError = await saveMatrixProfileIfNeeded() {
            state.error = matrixError
            state.isSaving = false
            return
        }

        var backgroundMxc = state.bindings.editBackgroundMxc
        if let data = state.bindings.pendingBackgroundData {
            let mimeType = state.bindings.pendingBackgroundMimeType ?? "image/jpeg"
            let ext = mimeType.components(separatedBy: "/").last ?? "jpg"
            switch await setkaAPIService.uploadMedia(data: data, mimeType: mimeType, filename: "profile-bg.\(ext)") {
            case .success(let mxc):
                backgroundMxc = mxc
            case .failure(let error):
                state.error = error.localizedDescription
                state.isSaving = false
                return
            }
        }

        let trimmedBio = state.bindings.editBio.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedColor = state.bindings.editColorHex.trimmingCharacters(in: .whitespacesAndNewlines)
        let update = SetkaProfileUpdate(bio: trimmedBio,
                                        color: trimmedColor,
                                        badgeEmojiMxc: state.bindings.editBadgeEmojiMxc ?? "",
                                        statusEmojiMxc: state.bindings.editStatusEmojiMxc ?? "",
                                        backgroundMxc: backgroundMxc ?? "")

        let result = await setkaAPIService.updateSetkaProfile(update)
        switch result {
        case .success(let profile):
            state.profile = profile
            state.bindings.isEditingProfile = false
            state.bindings.pendingBackgroundData = nil
            state.bindings.pendingBackgroundMimeType = nil
            state.bindings.pendingAvatarData = nil
            state.bindings.pendingAvatarMimeType = nil
            state.bindings.removeAvatar = false
            await loadProfile()
        case .failure(let error):
            state.error = error.localizedDescription
        }

        state.isSaving = false
    }

    private func loadProfile() async {
        state.isLoading = true
        state.error = nil

        if let clientProxy {
            if case .success(let matrixProfile) = await clientProxy.profile(for: userID) {
                state.displayName = matrixProfile.displayName ?? userID
                state.avatarURL = matrixProfile.avatarURL
            } else {
                state.displayName = userID
            }

            if isOwnUser {
                state.canEditAvatar = await clientProxy.capabilities.canChangeAvatar()
                state.canEditDisplayName = await clientProxy.capabilities.canChangeDisplayName()
            }
        } else {
            state.displayName = userID
        }

        state.isLoading = false

        if isOwnUser {
            await loadPlusAndEmojiPacks()
        }

        let profileResult = await setkaAPIService.getSetkaProfile(for: userID, isOwnUser: isOwnUser)
        switch profileResult {
        case .success(let profile):
            state.profile = profile
            let presenceResult = await setkaAPIService.getPresenceStatus(for: userID)
            switch presenceResult {
            case .success(let raw):
                state.presenceText = SetkaPresence.text(fromRaw: raw)
                    ?? profile.presenceState.flatMap(SetkaPresence.text(fromState:))
            case .failure:
                state.presenceText = profile.presenceState.flatMap(SetkaPresence.text(fromState:))
            }
        case .failure(let error):
            state.error = error.localizedDescription
            if state.profile == nil {
                state.profile = SetkaProfile()
            }
        }
    }

    private func saveMatrixProfileIfNeeded() async -> String? {
        guard isOwnUser, let clientProxy else { return nil }

        let trimmedName = state.bindings.editDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let nameChanged = state.canEditDisplayName && trimmedName != (state.displayName ?? "")
        let avatarChanged = state.bindings.pendingAvatarData != nil || state.bindings.removeAvatar

        guard nameChanged || avatarChanged else { return nil }

        if nameChanged {
            switch await clientProxy.setUserDisplayName(trimmedName) {
            case .success:
                break
            case .failure(let error):
                return error.localizedDescription
            }
        }

        if state.bindings.removeAvatar {
            switch await clientProxy.removeUserAvatar() {
            case .success:
                break
            case .failure(let error):
                return error.localizedDescription
            }
        } else if let data = state.bindings.pendingAvatarData,
                  let mediaUploadingPreprocessor {
            let mimeType = state.bindings.pendingAvatarMimeType ?? "image/jpeg"
            let ext = mimeType.components(separatedBy: "/").last ?? "jpg"
            let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("setka-avatar-\(UUID().uuidString).\(ext)")
            do {
                try data.write(to: tempURL)
                guard case .success(let maxUploadSize) = await clientProxy.maxMediaUploadSize else {
                    return L10n.screenEditProfileError
                }
                switch await mediaUploadingPreprocessor.processMedia(at: tempURL, maxUploadSize: maxUploadSize) {
                case .success(let mediaInfo):
                    switch await clientProxy.setUserAvatar(media: mediaInfo) {
                    case .success:
                        break
                    case .failure(let error):
                        return error.localizedDescription
                    }
                case .failure:
                    return L10n.screenEditProfileError
                }
            } catch {
                return error.localizedDescription
            }
        }

        return nil
    }
}
