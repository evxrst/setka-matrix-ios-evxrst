//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

/// Title text with cycling trailing dots — Telegram-style "Connecting..." / "Updating...".
///
/// Avoids `TimelineView` — that name is taken by the chat timeline screen.
struct AnimatedEllipsisText: View {
    let text: String
    var font: Font = .headline
    var color: Color = .compound.textPrimary
    
    @State private var dotCount = 0
    
    var body: some View {
        Text(text + String(repeating: ".", count: dotCount))
            .font(font)
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .accessibilityLabel(text)
            .task(id: text) {
                dotCount = 0
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(450))
                    guard !Task.isCancelled else { return }
                    dotCount = (dotCount + 1) % 4
                }
            }
    }
}
