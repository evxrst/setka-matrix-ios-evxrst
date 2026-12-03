//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

private struct SetkaSharedPackImportHandlerKey: EnvironmentKey {
    static let defaultValue: ((String) -> Void)? = nil
}

private struct SetkaSharedPackPreviewHandlerKey: EnvironmentKey {
    static let defaultValue: ((String) -> Void)? = nil
}

extension EnvironmentValues {
    var setkaSharedPackImportHandler: ((String) -> Void)? {
        get { self[SetkaSharedPackImportHandlerKey.self] }
        set { self[SetkaSharedPackImportHandlerKey.self] = newValue }
    }
    
    var setkaSharedPackPreviewHandler: ((String) -> Void)? {
        get { self[SetkaSharedPackPreviewHandlerKey.self] }
        set { self[SetkaSharedPackPreviewHandlerKey.self] = newValue }
    }
}
