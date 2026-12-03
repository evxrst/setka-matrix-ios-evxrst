//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct SetkaLoginVerificationScreen: View {
    @Bindable var context: SetkaLoginVerificationScreenViewModel.Context

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)

            CompoundIcon(\.lockSolid, size: .medium, relativeTo: .compound.headingLGBold)
                .foregroundStyle(.compound.iconPrimary)
                .padding(.bottom, 16)

            Text(UntranslatedL10n.screenSetkaLoginVerificationTitle)
                .font(.compound.headingMDBold)
                .foregroundStyle(.compound.textPrimary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            Text(UntranslatedL10n.screenSetkaLoginVerificationSubtitle)
                .font(.compound.bodyMD)
                .foregroundStyle(.compound.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.top, 8)
                .padding(.horizontal, 24)

            if !context.viewState.ip.isEmpty {
                Text(UntranslatedL10n.screenSetkaLoginVerificationIp(context.viewState.ip))
                    .font(.compound.bodyMD)
                    .foregroundStyle(.compound.textSecondary)
                    .padding(.top, 12)
            }

            if !context.viewState.region.isEmpty {
                Text(UntranslatedL10n.screenSetkaLoginVerificationRegion(context.viewState.region))
                    .font(.compound.bodyMD)
                    .foregroundStyle(.compound.textSecondary)
            }

            if context.viewState.statusLoadError {
                Text(UntranslatedL10n.screenSetkaLoginVerificationStatusError)
                    .font(.compound.bodySM)
                    .foregroundStyle(.compound.textCriticalPrimary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 12)
                    .padding(.horizontal, 24)
            }

            Spacer()

            if !context.viewState.isLoading {
                VStack(spacing: 12) {
                    if context.viewState.statusLoadError {
                        Button(UntranslatedL10n.screenSetkaLoginVerificationRetry) {
                            context.send(viewAction: .retry)
                        }
                        .buttonStyle(.compound(.primary))
                    }

                    Button(UntranslatedL10n.screenSetkaLoginVerificationFallbackEmoji) {
                        context.send(viewAction: .useEmojiVerification)
                    }
                    .buttonStyle(.compound(context.viewState.statusLoadError ? .secondary : .primary))

                    Button(UntranslatedL10n.screenSetkaLoginVerificationFallbackRecovery) {
                        context.send(viewAction: .useRecoveryKey)
                    }
                    .buttonStyle(.compound(.secondary))
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        }
        .overlay {
            if context.viewState.isLoading {
                VStack(spacing: 16) {
                    ProgressView()
                    Text(UntranslatedL10n.screenSetkaLoginVerificationLoading)
                        .font(.compound.bodyMD)
                        .foregroundStyle(.compound.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.compound.bgCanvasDefault.opacity(0.92))
            }
        }
        .background(Color.compound.bgCanvasDefault.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }
}
