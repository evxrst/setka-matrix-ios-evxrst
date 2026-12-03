//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

/// Discord-style profile wallpaper fade for a chat-list row:
/// artwork sits on the trailing edge and dissolves toward the middle.
struct SetkaRoomListRowWallpaper: View {
    @Environment(\.colorScheme) private var colorScheme

    let colorHex: String?
    let backgroundMxc: String?
    var mediaProvider: MediaProviderProtocol?

    var body: some View {
        Color.clear
            .overlay(alignment: .trailing) {
                wallpaperLayer
                    .containerRelativeFrame(.horizontal, alignment: .trailing) { length, _ in
                        length * 0.62
                    }
                    .clipped()
            }
            .overlay {
                // Theme-aware dim so text stays readable on the faded side.
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: dimColor.opacity(0.18), location: 0.45),
                    .init(color: dimColor.opacity(0.42), location: 1)
                ], startPoint: .leading, endPoint: .trailing)
            }
            .mask {
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .clear, location: 0.38),
                    .init(color: .white.opacity(0.35), location: 0.58),
                    .init(color: .white.opacity(0.92), location: 1)
                ], startPoint: .leading, endPoint: .trailing)
            }
            .allowsHitTesting(false)
    }

    private var wallpaperLayer: some View {
        ZStack {
            if let color = SetkaCustomization.parseColor(colorHex) {
                LinearGradient(colors: [color.opacity(0.95), color.opacity(0.55)],
                               startPoint: .topTrailing,
                               endPoint: .bottomLeading)
            } else {
                Color.compound.bgSubtleSecondary
            }

            if let url = mxcURL(backgroundMxc) {
                SetkaProfileRemoteBackgroundMedia(url: url, mediaProvider: mediaProvider) {
                    Color.clear
                }
                .scaledToFill()
            }
        }
    }

    private var dimColor: Color {
        colorScheme == .dark ? .black : .white
    }

    private func mxcURL(_ mxc: String?) -> URL? {
        guard let mxc, !mxc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return URL(string: mxc)
    }
}
