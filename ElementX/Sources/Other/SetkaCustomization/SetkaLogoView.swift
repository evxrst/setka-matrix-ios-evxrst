//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

struct SetkaLogoView: View {
    var size: CGFloat = 120

    var body: some View {
        Image("images/setka-mark")
            .resizable()
            .interpolation(.high)
            .scaledToFill()
            .frame(width: size, height: size)
            .clipShape(Circle())
            .accessibilityLabel("Сетка")
    }
}

struct SetkaLogoView_Previews: PreviewProvider {
    static var previews: some View {
        HStack(spacing: 20) {
            SetkaLogoView(size: 60)
            SetkaLogoView(size: 100)
            SetkaLogoView(size: 158)
        }
        .padding()
        .background(.black)
    }
}
