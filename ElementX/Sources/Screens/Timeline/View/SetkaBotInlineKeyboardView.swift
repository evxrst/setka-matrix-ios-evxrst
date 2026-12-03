//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct SetkaBotInlineKeyboardView: View {
    @EnvironmentObject private var context: TimelineViewModel.Context
    @Environment(\.openURL) private var openURL

    let keyboard: SetkaBotInlineKeyboard

    var body: some View {
        VStack(spacing: 6) {
            ForEach(Array(keyboard.rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 6) {
                    ForEach(row) { button in
                        keyboardButton(button)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        // Self-sizing timeline cells on iOS 18 under-measure wrapped button titles without this.
        .fixedSize(horizontal: false, vertical: true)
    }

    private func keyboardButton(_ button: SetkaBotInlineButton) -> some View {
        Button {
            handleTap(button)
        } label: {
            Text(button.text)
                .font(.compound.bodySMSemibold)
                .foregroundStyle(Color.compound.textPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(Color.compound.bgCanvasDefault.opacity(0.72), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!context.viewState.canCurrentUserSendMessage && button.url == nil)
    }

    private func handleTap(_ button: SetkaBotInlineButton) {
        if let url = button.url {
            openURL(url)
            return
        }
        guard let payload = button.payload, !payload.isEmpty else { return }
        context.send(viewAction: .sendBotCallback(text: payload))
    }
}
