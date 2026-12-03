//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

class SplashScreenCoordinator: CoordinatorProtocol {
    private let isFirstInstall: Bool
    private let userID: String?

    init(isFirstInstall: Bool = false, userID: String? = nil) {
        self.isFirstInstall = isFirstInstall
        self.userID = userID
    }

    func toPresentable() -> AnyView {
        AnyView(SetkaLaunchSplashView(isFirstInstall: isFirstInstall, userID: userID))
    }
}

struct SplashScreen_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        SetkaLaunchSplashView(isFirstInstall: false,
                              userID: "@alice:setka-matrix.ru",
                              now: Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 15, hour: 9)) ?? .now)
    }
}
