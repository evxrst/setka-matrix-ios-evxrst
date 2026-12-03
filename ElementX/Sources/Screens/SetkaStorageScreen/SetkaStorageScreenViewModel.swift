//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

@MainActor
final class SetkaStorageScreenViewModel: StateStoreViewModelV2<SetkaStorageScreenViewState, SetkaStorageScreenViewAction> {
    private let clientProxy: ClientProxyProtocol
    private let appSettings: AppSettings
    private let clearSDKCaches: () -> Void

    init(clientProxy: ClientProxyProtocol, appSettings: AppSettings, clearSDKCaches: @escaping () -> Void) {
        self.clientProxy = clientProxy
        self.appSettings = appSettings
        self.clearSDKCaches = clearSDKCaches
        super.init(initialViewState: .init(mediaRetentionDays: appSettings.setkaMediaRetentionDays,
                                           maxMediaCacheMegabytes: appSettings.setkaMaxMediaCacheMegabytes))
    }

    override func process(viewAction: SetkaStorageScreenViewAction) {
        switch viewAction {
        case .refresh:
            Task { await refresh() }
        case .toggleCategory(let category):
            guard category.isClearable else { return }
            // The SDK can only clear media and the event cache together, so they toggle as a pair.
            let linked: Set<SetkaStorageCategory> = category == .appFiles ? [.appFiles] : [.media, .messages]
            if state.bindings.selectedCategories.contains(category) {
                state.bindings.selectedCategories.subtract(linked)
            } else {
                state.bindings.selectedCategories.formUnion(linked)
            }
        case .clearSelected:
            Task { await clearSelected() }
        case .updateMediaRetentionDays(let days):
            state.mediaRetentionDays = days
            appSettings.setkaMediaRetentionDays = days
            Task { await clientProxy.applyMediaRetentionPolicy() }
        case .updateMaxMediaCacheMegabytes(let megabytes):
            state.maxMediaCacheMegabytes = megabytes
            appSettings.setkaMaxMediaCacheMegabytes = megabytes
            Task { await clientProxy.applyMediaRetentionPolicy() }
        }
    }

    // MARK: - Private

    private func refresh() async {
        state.isLoading = state.sizes.isEmpty
        async let appFilesSize = SetkaStorageFiles.appFilesSize()
        async let deviceCapacity = SetkaStorageFiles.deviceCapacity()

        var sizes: [SetkaStorageCategory: UInt64] = [:]
        if case .success(let storeSizes) = await clientProxy.storeSizes() {
            sizes[.media] = storeSizes.mediaStore ?? 0
            sizes[.messages] = storeSizes.eventCacheStore ?? 0
            sizes[.account] = (storeSizes.stateStore ?? 0) + (storeSizes.cryptoStore ?? 0)
        }
        sizes[.appFiles] = await appFilesSize

        let capacity = await deviceCapacity
        state.sizes = sizes
        state.deviceTotalBytes = capacity.total
        state.deviceAvailableBytes = capacity.available
        state.isLoading = false
    }

    private func clearSelected() async {
        let selected = state.bindings.selectedCategories
        if selected.contains(.appFiles) {
            state.isClearingAppFiles = true
            await SetkaStorageFiles.clearAppFiles()
            state.isClearingAppFiles = false
        }

        if selected.contains(.media) || selected.contains(.messages) {
            // The SDK clears its media and event caches together while the session restarts.
            clearSDKCaches()
        } else {
            await refresh()
        }
    }
}

/// File-system side of the storage screen: the app's own caches, outside the SDK stores.
enum SetkaStorageFiles {
    private static var appCacheDirectories: [URL] {
        [FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0],
         FileManager.default.temporaryDirectory]
    }

    static func appFilesSize() async -> UInt64 {
        await Task.detached(priority: .utility) {
            appCacheDirectories.reduce(0) { $0 + directorySize($1) }
        }.value
    }

    static func deviceCapacity() async -> (total: UInt64?, available: UInt64?) {
        await Task.detached(priority: .utility) {
            let values = try? URL.homeDirectory.resourceValues(forKeys: [.volumeTotalCapacityKey,
                                                                         .volumeAvailableCapacityForImportantUsageKey])
            return (values?.volumeTotalCapacity.map(UInt64.init),
                    values?.volumeAvailableCapacityForImportantUsage.map(UInt64.init))
        }.value
    }

    static func clearAppFiles() async {
        await Task.detached(priority: .userInitiated) {
            // Recent temporary files may belong to an upload or recording that is still in progress.
            let cutoff = Date.now.addingTimeInterval(-60 * 60)
            for directory in appCacheDirectories {
                let contents = (try? FileManager.default.contentsOfDirectory(at: directory,
                                                                             includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
                for url in contents {
                    let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                    if directory == FileManager.default.temporaryDirectory, let modified, modified > cutoff {
                        continue
                    }
                    try? FileManager.default.removeItem(at: url)
                }
            }
            URLCache.shared.removeAllCachedResponses()
        }.value
    }

    private static func directorySize(_ url: URL) -> UInt64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys)) else {
            return 0
        }
        var total: UInt64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            total += UInt64(values.totalFileAllocatedSize ?? 0)
        }
        return total
    }
}
