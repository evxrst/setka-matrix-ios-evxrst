//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum SetkaStorageCategory: CaseIterable, Identifiable, Hashable {
    case media
    case messages
    case appFiles
    case account

    var id: Self {
        self
    }

    var title: String {
        switch self {
        case .media: UntranslatedL10n.screenStorageCategoryMedia
        case .messages: UntranslatedL10n.screenStorageCategoryMessages
        case .appFiles: UntranslatedL10n.screenStorageCategoryAppFiles
        case .account: UntranslatedL10n.screenStorageCategoryAccount
        }
    }

    /// Account data holds encryption keys and room state; deleting it would sign the user out.
    var isClearable: Bool {
        self != .account
    }
}

struct SetkaStorageScreenViewState: BindableState {
    var isLoading = true
    var isClearingAppFiles = false
    var sizes: [SetkaStorageCategory: UInt64] = [:]
    var deviceTotalBytes: UInt64?
    var deviceAvailableBytes: UInt64?
    var mediaRetentionDays: Int
    var maxMediaCacheMegabytes: Int
    var bindings = SetkaStorageScreenViewStateBindings()

    var totalBytes: UInt64 {
        sizes.values.reduce(0, +)
    }

    var selectedClearableBytes: UInt64 {
        bindings.selectedCategories.reduce(0) { $0 + (sizes[$1] ?? 0) }
    }

    /// Share of the device's total storage used by the app, for the summary line.
    var deviceShare: Double? {
        guard let deviceTotalBytes, deviceTotalBytes > 0 else { return nil }
        return Double(totalBytes) / Double(deviceTotalBytes)
    }
}

struct SetkaStorageScreenViewStateBindings {
    var selectedCategories: Set<SetkaStorageCategory> = [.media, .messages, .appFiles]
    var isPresentingClearConfirmation = false
}

enum SetkaStorageScreenViewAction {
    case refresh
    case toggleCategory(SetkaStorageCategory)
    case clearSelected
    case updateMediaRetentionDays(Int)
    case updateMaxMediaCacheMegabytes(Int)
}
