//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct HomeScreenSetkaLiteSuggestionBanner: View {
    let enableAction: () -> Void
    let dismissAction: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Text(UntranslatedL10n.screenHomeSetkaLiteSuggestion)
                .font(.compound.bodyMD)
                .foregroundColor(.compound.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 12) {
                Button(action: dismissAction) {
                    Text(UntranslatedL10n.screenHomeSetkaLiteSuggestionDismiss)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.compound(.secondary, size: .medium))

                Button(action: enableAction) {
                    Text(UntranslatedL10n.screenHomeSetkaLiteSuggestionEnable)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.compound(.primary, size: .medium))
            }
        }
        .padding(16)
        .background(Color.compound.bgSubtleSecondary)
        .cornerRadius(14)
        .padding(.horizontal, 16)
    }
}

struct HomeScreenSetkaLiteSuggestionBanner_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        HomeScreenSetkaLiteSuggestionBanner(enableAction: { }, dismissAction: { })
    }
}
