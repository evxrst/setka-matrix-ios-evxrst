//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

private struct CompactMediaPlayerEnvironmentKey: EnvironmentKey {
    static let defaultValue: CompactMediaPlayerModel? = nil
}

extension EnvironmentValues {
    var compactMediaPlayer: CompactMediaPlayerModel? {
        get { self[CompactMediaPlayerEnvironmentKey.self] }
        set { self[CompactMediaPlayerEnvironmentKey.self] = newValue }
    }
}
