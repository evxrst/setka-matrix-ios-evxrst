//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

/// Native audio-call background shown behind the Element Call web view.
struct SetkaCallBackgroundView: View {
    let roomID: String
    let customization: SetkaCustomization
    let wallpaperStyle: String?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            gradientBackground
            if customization.callAudioBackgroundStyle == SetkaCallAudioBackgroundStyles.wallpaper,
               let imageURL = SetkaCallWebCustomizer.resolvedWallpaperURL(style: wallpaperStyle,
                                                                          defaultStyle: customization.defaultRoomWallpaperStyle,
                                                                          colorScheme: colorScheme) {
                AsyncImage(url: imageURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Color.clear
                }
                .opacity(0.34)
            }
        }
        .ignoresSafeArea()
    }

    private var gradientBackground: some View {
        ZStack {
            Color.compound.bgCanvasDefault
            if let accent = customization.accentColor {
                LinearGradient(colors: [accent.opacity(0.45), Color.compound.bgCanvasDefault],
                               startPoint: .top,
                               endPoint: .bottom)
            }
        }
    }
}
