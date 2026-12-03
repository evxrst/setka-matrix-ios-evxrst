//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

/// Reference gate so room cells read the *current* value when the Button fires
/// (capturing a Bool from `@Environment` would keep the value from the last body pass).
final class HomeScreenRoomSelectionGate: @unchecked Sendable {
    var isEnabled = true
}

private struct HomeScreenRoomSelectionGateKey: EnvironmentKey {
    static let defaultValue = HomeScreenRoomSelectionGate()
}

extension EnvironmentValues {
    var homeScreenRoomSelectionGate: HomeScreenRoomSelectionGate {
        get { self[HomeScreenRoomSelectionGateKey.self] }
        set { self[HomeScreenRoomSelectionGateKey.self] = newValue }
    }
}
