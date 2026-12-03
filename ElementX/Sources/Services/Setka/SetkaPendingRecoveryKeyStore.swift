//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

/// Holds a recovery key created before login is verified on the Setka server.
@MainActor
final class SetkaPendingRecoveryKeyStore {
    static let shared = SetkaPendingRecoveryKeyStore()

    private var recoveryKey: String?

    private init() { }

    func set(_ recoveryKey: String) {
        self.recoveryKey = recoveryKey.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    }

    func consume() -> String? {
        let key = recoveryKey
        recoveryKey = nil
        return key
    }

    func clear() {
        recoveryKey = nil
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
