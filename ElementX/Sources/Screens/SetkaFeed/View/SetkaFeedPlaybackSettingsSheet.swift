//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

/// TikTok-style bottom sheet for feed playback / viewing options.
struct SetkaFeedPlaybackSettingsSheet: View {
    enum PostKind {
        case video
        case videoNote
        case photo
        case text
        case other

        var showsPlaybackControls: Bool {
            switch self {
            case .video, .videoNote: true
            case .photo, .text, .other: false
            }
        }
    }

    let kind: PostKind
    @ObservedObject var playbackController: SetkaFeedVideoPlaybackController
    @Binding var clearScreen: Bool
    @Environment(\.dismiss) private var dismiss

    private let speedOptions: [Float] = [0.5, 1.0, 1.5, 2.0]

    var body: some View {
        ElementNavigationStack {
            List {
                if kind.showsPlaybackControls {
                    playbackSection
                }
                viewingSection
            }
            .compoundList()
            .navigationTitle(UntranslatedL10n.screenHomeFeedPlaybackSettingsTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.actionDone) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var playbackSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                Label(UntranslatedL10n.screenHomeFeedPlaybackSpeed, systemImage: "gauge.with.dots.needle.33percent")
                    .font(.compound.bodyLGSemibold)
                    .foregroundStyle(Color.compound.textPrimary)

                HStack(spacing: 6) {
                    ForEach(speedOptions, id: \.self) { rate in
                        let selected = abs(playbackController.playbackRate - rate) < 0.01
                        Button {
                            playbackController.setPlaybackRate(rate)
                        } label: {
                            Text(speedLabel(rate))
                                .font(.compound.bodySMSemibold)
                                .foregroundStyle(selected ? Color.compound.textOnSolidPrimary : Color.compound.textPrimary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(selected ? Color.compound.bgActionPrimaryRest : Color.compound.bgSubtleSecondary,
                                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.vertical, 4)
            .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))

            ListRow(label: .default(title: UntranslatedL10n.screenHomeFeedPlaybackLoop,
                                    icon: \.playSolid),
                    kind: .toggle($playbackController.isLoopEnabled))
        }
    }

    private var viewingSection: some View {
        Section {
            ListRow(label: .default(title: UntranslatedL10n.screenHomeFeedClearScreen,
                                    icon: \.visibilityOff),
                    kind: .toggle($clearScreen))
        } footer: {
            Text(UntranslatedL10n.screenHomeFeedClearScreenDescription)
                .compoundListSectionFooter()
        }
    }

    private func speedLabel(_ rate: Float) -> String {
        if rate == 1.0 || rate == 2.0 {
            return String(format: "%.0f×", rate)
        }
        return String(format: "%.1f×", rate)
    }
}

extension SetkaFeedPost {
    var playbackSettingsKind: SetkaFeedPlaybackSettingsSheet.PostKind {
        if isVideoNote { return .videoNote }
        switch msgtype {
        case "m.video": return .video
        case "m.image": return .photo
        case "m.text", "m.notice", "m.emote": return .text
        default: return .other
        }
    }
}
