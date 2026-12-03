//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct HomeScreenSetkaServerBackupBanner: View {
    let uploadAction: () -> Void
    let dismissAction: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center, spacing: 16) {
                    Text(UntranslatedL10n.bannerSetkaServerBackupTitle)
                        .font(.compound.bodyLGSemibold)
                        .foregroundColor(.compound.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Button(action: dismissAction) {
                        CompoundIcon(\.close, size: .medium, relativeTo: .compound.bodyLGSemibold)
                            .foregroundColor(.compound.iconSecondary)
                    }
                }

                Text(UntranslatedL10n.bannerSetkaServerBackupContent)
                    .font(.compound.bodyMD)
                    .foregroundColor(.compound.textSecondary)
            }

            Button(action: uploadAction) {
                Text(UntranslatedL10n.bannerSetkaServerBackupSubmit)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.compound(.primary, size: .medium))
        }
        .padding(16)
        .background(Color.compound.bgSubtleSecondary)
        .cornerRadius(14)
        .padding(.horizontal, 16)
    }
}

struct HomeScreenSetkaServerBackupBanner_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        HomeScreenSetkaServerBackupBanner(uploadAction: { }, dismissAction: { })
    }
}
