//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation

/// Server-stored Setka recovery key (S/Key) sync, matching Android `SetkaServerRecoveryService`.
@MainActor
final class SetkaServerRecoveryService: ObservableObject {
    @Published private(set) var syncState: SetkaServerRecoverySyncState = .unknown

    private let setkaAPIService: SetkaAPIServiceProtocol
    private let secureBackupController: SecureBackupControllerProtocol
    private let pendingRecoveryKeyStore: SetkaPendingRecoveryKeyStore
    private let isSetkaSession: Bool
    private var syncTask: Task<Void, Never>?
    private var bootstrapFirstDeviceLogin: Bool
    private var didAttemptFirstDeviceLoginBootstrap = false

    private var publishFreshKeyAfterLogin = false
    /// Prevents regenerating a recovery key in a tight loop when server backup is missing.
    private var didAttemptFreshKeyPublishThisSession = false
    /// Last recovery key successfully applied from the server (for `complete_fallback`).
    private var lastAppliedServerRecoveryKey: String?

    init(setkaAPIService: SetkaAPIServiceProtocol,
         secureBackupController: SecureBackupControllerProtocol,
         userIDServerName: String?,
         bootstrapFirstDeviceLogin: Bool = false,
         pendingRecoveryKeyStore: SetkaPendingRecoveryKeyStore = .shared) {
        self.setkaAPIService = setkaAPIService
        self.secureBackupController = secureBackupController
        self.pendingRecoveryKeyStore = pendingRecoveryKeyStore
        isSetkaSession = SetkaServer.isSetkaHomeserver(userIDServerName)
        self.bootstrapFirstDeviceLogin = bootstrapFirstDeviceLogin
        // Initial sync is kicked off by `SetkaAppServices.configure` via `syncWhenReady()`
        // so we don't race a second refresh before authenticated transport is ready.
    }

    var isEnabledForSession: Bool {
        isSetkaSession
    }

    var serverBackupEnabled: Bool {
        syncState == .synced
    }

    func shouldPublishFreshKeyAfterLogin() -> Bool {
        publishFreshKeyAfterLogin
    }

    func markFreshKeyPublished() {
        publishFreshKeyAfterLogin = false
    }

    func fetchLoginVerificationStatus() async -> SetkaLoginVerificationStatus? {
        await fetchLoginStatusWithRetry(updateStateOnFailure: false)
    }

    /// Checks whether login can proceed silently and whether a fresh key should be uploaded afterwards.
    func evaluateLoginRecovery() async -> SetkaLoginRecoveryEvaluation {
        guard isSetkaSession else { return .proceedWithoutFreshKey }

        await awaitEncryptionReady()

        guard let status = await fetchLoginStatusWithRetry(updateStateOnFailure: false) else {
            // Status endpoint flakes often at cold start — don't trap the user if crypto is already unlocked.
            if secureBackupController.recoveryState.value == .enabled {
                syncState = .synced
                publishFreshKeyAfterLogin = false
                return .proceedWithoutFreshKey
            }
            // Parity with Android: if status is unreachable but S/Key is on the server, restore silently.
            if await applyServerRecoveryKeyForLogin() {
                await markLoginVerifiedWithAppliedRecoveryKey()
                publishFreshKeyAfterLogin = true
                return .proceedWithFreshKey
            }
            if let bootstrapResult = await attemptFirstDeviceLoginBootstrap() {
                return bootstrapResult
            }
            return .needsVerification
        }

        let recoveryState = secureBackupController.recoveryState.value
        let loginVerified = !status.required || status.verified

        if loginVerified {
            if recoveryState == .enabled {
                syncState = .synced
                publishFreshKeyAfterLogin = false
                return .proceedWithoutFreshKey
            }
            if status.recoveryBackupAvailable, await applyServerRecoveryKeyForLogin() {
                publishFreshKeyAfterLogin = true
                return .proceedWithFreshKey
            }
            syncState = .synced
            publishFreshKeyAfterLogin = false
            return .proceedWithoutFreshKey
        }

        guard status.recoveryBackupAvailable else {
            if let bootstrapResult = await attemptFirstDeviceLoginBootstrap() {
                return bootstrapResult
            }
            publishFreshKeyAfterLogin = false
            return .needsVerification
        }

        if await applyServerRecoveryKeyForLogin() {
            // Mark this login verified on Setka so next launches / store API stop requiring the gate.
            await markLoginVerifiedWithAppliedRecoveryKey()
            publishFreshKeyAfterLogin = true
            return .proceedWithFreshKey
        }

        publishFreshKeyAfterLogin = false
        return .needsVerification
    }

    /// Creates a fresh recovery key and stores it on the Setka server.
    @discardableResult
    func publishFreshRecoveryKeyAfterLogin() async -> Result<Void, SetkaAPIError> {
        guard isSetkaSession else { return .success(()) }

        await awaitEncryptionReady()

        guard await isVerifiedOnServer() else {
            syncState = .loginNotVerified
            return .failure(.httpError(403, "Login is not verified on Setka server"))
        }

        syncState = .uploading
        switch await publishFreshRecoveryKey() {
        case .success:
            await markSyncedAfterUpload()
            return .success(())
        case .failure(let error):
            syncState = .error
            return .failure(error)
        }
    }

    func syncWhenReady() async {
        guard isSetkaSession else { return }
        await runExclusiveSync {
            await self.ensureSessionRecoveryReady(force: false)
        }
    }

    @discardableResult
    func refreshAndSync() async -> Result<Void, SetkaAPIError> {
        guard isSetkaSession else { return .success(()) }
        didAttemptFreshKeyPublishThisSession = false
        await runExclusiveSync {
            await self.ensureSessionRecoveryReady(force: true)
        }
        return syncState == .error ? .failure(.httpError(0, "Setka recovery sync failed")) : .success(())
    }

    /// Settings toggle — matches Android: publish without requiring prior login verification.
    @discardableResult
    func uploadKeysToServer() async -> Result<Void, SetkaAPIError> {
        guard isSetkaSession else { return .success(()) }

        await awaitEncryptionReady()
        syncState = .uploading
        switch await publishFreshRecoveryKey() {
        case .success:
            await markSyncedAfterUpload()
            return .success(())
        case .failure(let error):
            syncState = .error
            return .failure(error)
        }
    }

    func uploadRecoveryKeyIfVerified(_ recoveryKey: String) async {
        guard isSetkaSession else { return }
        let trimmed = recoveryKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if await isVerifiedOnServer() {
            _ = await storeOnServer(trimmed)
            await markSyncedAfterUpload()
        } else {
            pendingRecoveryKeyStore.set(trimmed)
        }
    }

    @discardableResult
    func disableServerBackup() async -> Result<Void, SetkaAPIError> {
        guard isSetkaSession else { return .success(()) }
        syncState = .checking
        switch await setkaAPIService.deleteRecoveryKey() {
        case .success:
            syncState = .serverBackupMissing
            return .success(())
        case .failure(let error):
            syncState = .error
            return .failure(error)
        }
    }

    func fetchRecoveryKeyForCopy() async -> String? {
        guard case .success(let backup) = await setkaAPIService.fetchRecoveryKey(),
              backup.available else { return nil }
        let key = backup.recoveryKey.trimmingCharacters(in: .whitespacesAndNewlines)
        return key.isEmpty ? nil : key
    }

    func completeFallbackAndSync(method: SetkaLoginVerificationFallbackMethod) async -> Result<Void, SetkaAPIError> {
        let pendingKey = pendingRecoveryKeyStore.consume()
        switch await setkaAPIService.completeLoginFallback(method: method, recoveryKey: pendingKey) {
        case .success:
            publishFreshKeyAfterLogin = true
            return .success(())
        case .failure(let error):
            if let pendingKey {
                pendingRecoveryKeyStore.set(pendingKey)
            }
            return .failure(error)
        }
    }

    // MARK: - Private

    /// After OAuth registration there is no other device or server S/Key — bootstrap silently.
    private func attemptFirstDeviceLoginBootstrap() async -> SetkaLoginRecoveryEvaluation? {
        guard bootstrapFirstDeviceLogin, !didAttemptFirstDeviceLoginBootstrap else { return nil }
        didAttemptFirstDeviceLoginBootstrap = true

        _ = await ensureKeyStorageEnabled()

        switch await secureBackupController.generateRecoveryKey() {
        case .success(let key):
            let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }

            await awaitRecoveryStateSettled()
            guard secureBackupController.recoveryState.value == .enabled else { return nil }

            pendingRecoveryKeyStore.set(trimmed)
            switch await setkaAPIService.completeLoginFallback(method: .recoveryKey, recoveryKey: trimmed) {
            case .success:
                bootstrapFirstDeviceLogin = false
                switch await storeOnServer(trimmed) {
                case .success:
                    syncState = .synced
                    publishFreshKeyAfterLogin = false
                    MXLog.info("Setka S/Key registration bootstrap succeeded")
                    return .proceedWithoutFreshKey
                case .failure(let error):
                    MXLog.error("Setka S/Key store after registration bootstrap failed: \(error)")
                    publishFreshKeyAfterLogin = true
                    return .proceedWithFreshKey
                }
            case .failure(let error):
                MXLog.error("Setka S/Key registration bootstrap complete_fallback failed: \(error)")
                pendingRecoveryKeyStore.set(trimmed)
                return nil
            }
        case .failure:
            return nil
        }
    }

    private func runExclusiveSync(_ work: @escaping @MainActor () async -> Void) async {
        syncTask?.cancel()
        let task = Task { @MainActor in
            await work()
        }
        syncTask = task
        await task.value
    }

    private func ensureSessionRecoveryReady(force: Bool) async {
        await awaitEncryptionReady()

        if !force, await isSessionRecoveryReady() {
            return
        }

        syncState = .checking

        if let pendingKey = pendingRecoveryKeyStore.consume() {
            guard await isVerifiedOnServer() else {
                pendingRecoveryKeyStore.set(pendingKey)
                syncState = .loginNotVerified
                return
            }
            _ = await storeOnServer(pendingKey)
            await markSyncedAfterUpload()
            return
        }

        await refreshSyncStateFromLocalAndServer(forceRestore: force)
    }

    private func refreshSyncStateFromLocalAndServer(forceRestore: Bool = false) async {
        guard let status = await fetchLoginStatusWithRetry(updateStateOnFailure: true) else {
            return
        }

        if status.required, !status.verified {
            if !status.recoveryBackupAvailable, await attemptFirstDeviceLoginBootstrap() != nil {
                return
            }
            // Try silent restore before giving up — same path as login gate.
            if status.recoveryBackupAvailable, await applyServerRecoveryKeyForLogin() {
                await markLoginVerifiedWithAppliedRecoveryKey()
                await markSyncedAfterUpload()
                return
            }
            syncState = .loginNotVerified
            return
        }

        let recoveryState = secureBackupController.recoveryState.value
        switch (recoveryState, status.recoveryBackupAvailable) {
        case (.enabled, true):
            syncState = .synced
        case (_, true) where forceRestore || recoveryState != .enabled:
            if await applyServerRecoveryKeyForLogin() {
                await markSyncedAfterUpload()
            } else {
                syncState = .serverBackupMissing
            }
        case (.enabled, false):
            syncState = .serverBackupMissing
        default:
            // Only mint a fresh key once per session unless the user explicitly refreshes.
            guard !didAttemptFreshKeyPublishThisSession else {
                syncState = .serverBackupMissing
                return
            }
            didAttemptFreshKeyPublishThisSession = true
            _ = await publishFreshRecoveryKey()
            await markSyncedAfterUpload()
        }
    }

    private func fetchLoginStatusWithRetry(updateStateOnFailure: Bool) async -> SetkaLoginVerificationStatus? {
        if updateStateOnFailure {
            syncState = .checking
        }

        for attempt in 0..<6 {
            if Task.isCancelled { return nil }
            switch await setkaAPIService.getLoginVerificationStatus() {
            case .success(let status):
                return status
            case .failure(let error):
                MXLog.error("Setka S/Key login status failed (attempt \(attempt + 1)): \(error.localizedDescription)")
                if attempt < 5 {
                    try? await Task.sleep(for: .milliseconds(400 * (attempt + 1)))
                }
            }
        }

        if updateStateOnFailure {
            syncState = .error
        }
        return nil
    }

    private func applyServerRecoveryKeyForLogin() async -> Bool {
        _ = await ensureKeyStorageEnabled()

        guard case .success(let backup) = await setkaAPIService.fetchRecoveryKey(),
              backup.available else { return false }

        let recoveryKey = backup.recoveryKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !recoveryKey.isEmpty else { return false }

        switch await secureBackupController.confirmRecoveryKey(recoveryKey) {
        case .success:
            await awaitRecoveryStateSettled()
            let success = secureBackupController.recoveryState.value == .enabled
            if success {
                lastAppliedServerRecoveryKey = recoveryKey
            }
            return success
        case .failure:
            return false
        }
    }

    /// After a silent S/Key restore, tell Setka this login is verified (parity gap vs Android, fixes repeat gates / 403).
    private func markLoginVerifiedWithAppliedRecoveryKey() async {
        guard let key = lastAppliedServerRecoveryKey ?? pendingRecoveryKeyStore.consume() else { return }
        pendingRecoveryKeyStore.set(key)
        switch await completeFallbackAndSync(method: .recoveryKey) {
        case .success:
            MXLog.info("Setka S/Key silent restore marked login verified via complete_fallback")
        case .failure(let error):
            MXLog.error("Setka S/Key complete_fallback after silent restore failed: \(error)")
        }
    }

    private func publishFreshRecoveryKey() async -> Result<String, SetkaAPIError> {
        _ = await ensureKeyStorageEnabled()

        switch await secureBackupController.generateRecoveryKey() {
        case .success(let key):
            let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                return .failure(.httpError(0, "Empty recovery key"))
            }
            switch await storeOnServer(trimmed) {
            case .success:
                return .success(trimmed)
            case .failure(let error):
                return .failure(error)
            }
        case .failure:
            return .failure(.httpError(0, "Failed generating recovery key"))
        }
    }

    private func isSessionRecoveryReady() async -> Bool {
        guard syncState == .synced,
              secureBackupController.recoveryState.value == .enabled,
              case .success(let status) = await setkaAPIService.getLoginVerificationStatus() else {
            return false
        }
        return status.recoveryBackupAvailable
    }

    private func markSyncedAfterUpload() async {
        await awaitRecoveryStateSettled()
        await updateStateFromServerStatus(allowOptimisticSyncedOnStatusFailure: true)
    }

    @discardableResult
    private func storeOnServer(_ recoveryKey: String) async -> Result<Void, SetkaAPIError> {
        switch await setkaAPIService.storeRecoveryKey(recoveryKey) {
        case .success:
            return .success(())
        case .failure(let error):
            syncState = .error
            return .failure(error)
        }
    }

    private func updateStateFromServerStatus(allowOptimisticSyncedOnStatusFailure: Bool = false) async {
        guard let status = await fetchLoginStatusWithRetry(updateStateOnFailure: false) else {
            // Don't demote a successful upload to "S/Key sync error" when only the status poll failed.
            if allowOptimisticSyncedOnStatusFailure,
               secureBackupController.recoveryState.value == .enabled {
                syncState = .synced
            } else if syncState != .synced {
                syncState = .error
            }
            return
        }

        let recoveryState = secureBackupController.recoveryState.value
        if status.required, !status.verified {
            syncState = .loginNotVerified
        } else if status.recoveryBackupAvailable, recoveryState == .enabled {
            syncState = .synced
        } else if recoveryState == .incomplete || (recoveryState == .enabled && !status.recoveryBackupAvailable) {
            syncState = .serverBackupMissing
        } else {
            syncState = .synced
        }
    }

    private func isVerifiedOnServer() async -> Bool {
        guard let status = await fetchLoginStatusWithRetry(updateStateOnFailure: false) else {
            return false
        }
        return !status.required || status.verified
    }

    private func ensureKeyStorageEnabled() async -> Bool {
        switch secureBackupController.keyBackupState.value {
        case .enabled, .enabling:
            return true
        case .unknown, .disabling:
            return await secureBackupController.enable().isSuccess
        }
    }

    /// Wait until Matrix crypto leaves the cold-start window (Android `awaitEncryptionReady`).
    ///
    /// iOS has no `WAITING_FOR_SYNC` — `.unknown` is also a valid steady backup state, so we only
    /// briefly wait for recovery to leave the initial unknown blip.
    private func awaitEncryptionReady() async {
        await waitForPublisher(secureBackupController.recoveryState, timeout: 12) {
            $0 != .unknown
        }
    }

    /// Wait until recovery settles after confirm/generate (Android `awaitRecoveryStateSettled`).
    private func awaitRecoveryStateSettled() async {
        await waitForPublisher(secureBackupController.recoveryState, timeout: 30) {
            $0 != .unknown && $0 != .settingUp
        }
    }

    private func waitForPublisher<T>(_ publisher: CurrentValuePublisher<T, Never>,
                                     timeout: TimeInterval,
                                     predicate: @escaping (T) -> Bool) async {
        if predicate(publisher.value) { return }

        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if Task.isCancelled { return }
            if predicate(publisher.value) { return }
            try? await Task.sleep(for: .milliseconds(120))
        }
    }
}

private extension Result {
    var isSuccess: Bool {
        if case .success = self { return true }
        return false
    }
}
