//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct SetkaChannelDiscoveryScreen: View {
    @Bindable var context: SetkaChannelDiscoveryScreenViewModel.Context

    private var displayedChannels: [SetkaPublicChannel] {
        let query = context.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return context.viewState.channels }
        return context.viewState.channels.filter { channel in
            let name = channel.name ?? ""
            let alias = channel.canonicalAlias ?? ""
            let topic = SetkaChannelConfig.displayTopic(channel.topic) ?? ""
            return name.localizedCaseInsensitiveContains(query)
                || alias.localizedCaseInsensitiveContains(query)
                || topic.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        Form {
            if let error = context.viewState.errorMessage {
                Section {
                    ListRow(label: .plain(title: error), kind: .label)
                }
            }

            Section {
                if context.viewState.isLoading, displayedChannels.isEmpty {
                    ListRow(label: .plain(title: L10n.commonLoading), details: .isWaiting(true), kind: .label)
                } else if displayedChannels.isEmpty {
                    ListRow(label: .plain(title: UntranslatedL10n.screenHomePublicChannelsEmpty), kind: .label)
                } else {
                    ForEach(displayedChannels) { channel in
                        ListRow(label: .default(title: channel.name ?? channel.roomID,
                                                description: channelSubtitle(channel),
                                                icon: \.room),
                                kind: .button {
                                    context.send(viewAction: .select(channel))
                                })
                    }
                }
            }
        }
        .compoundList()
        .navigationTitle(UntranslatedL10n.screenHomeChannelsDiscover)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $context.searchQuery, prompt: UntranslatedL10n.screenHomeChannelsDiscoverHint)
        .refreshable {
            context.send(viewAction: .refresh)
        }
    }

    private func channelSubtitle(_ channel: SetkaPublicChannel) -> String? {
        var parts: [String] = []
        if let members = channel.numJoinedMembers {
            parts.append(UntranslatedL10n.screenHomePublicChannelsMembers(members))
        }
        if let topic = SetkaChannelConfig.displayTopic(channel.topic) {
            parts.append(topic)
        }
        return parts.isEmpty ? channel.canonicalAlias : parts.joined(separator: " · ")
    }
}
