//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct SetkaFeedLikeHeartButton: View {
    let isLiked: Bool
    let label: String
    let action: () -> Void
    var foregroundColor: Color = .compound.textSecondary
    var likedColor: Color = .red
    var iconSize: CGFloat = 18
    var font: Font = .compound.bodySMSemibold

    @State private var heartScale: CGFloat = 1
    @State private var isPulsing = false
    @State private var pulseTask: Task<Void, Never>?
    @State private var wasLiked = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: isLiked ? "heart.fill" : "heart")
                    .font(.system(size: iconSize, weight: .semibold))
                    .foregroundStyle(isLiked ? likedColor : foregroundColor)
                    .scaleEffect(heartScale)
                    .animation(isPulsing ? .easeInOut(duration: 0.42).repeatForever(autoreverses: true) : .none, value: isPulsing)
                Text(label)
                    .font(font)
                    .foregroundStyle(isLiked ? likedColor : foregroundColor)
            }
        }
        .buttonStyle(.plain)
        .onAppear {
            wasLiked = isLiked
        }
        .onChange(of: isLiked) { _, liked in
            if liked, !wasLiked {
                playLikeAnimation()
            } else if !liked {
                stopAnimations()
            }
            wasLiked = liked
        }
        .onDisappear {
            stopAnimations()
        }
    }

    private func playLikeAnimation() {
        pulseTask?.cancel()
        pulseTask = Task { @MainActor in
            isPulsing = false
            heartScale = 0.78
            withAnimation(.easeOut(duration: 0.18)) {
                heartScale = 1.38
            }
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            withAnimation(.timingCurve(0.1, 0.95, 0.2, 1, duration: 0.32)) {
                heartScale = 0.94
            }
            try? await Task.sleep(for: .milliseconds(320))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.28, dampingFraction: 0.74)) {
                heartScale = 1.0
            }
            isPulsing = true
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            stopAnimations()
        }
    }

    private func stopAnimations() {
        pulseTask?.cancel()
        pulseTask = nil
        isPulsing = false
        withAnimation(.easeOut(duration: 0.16)) {
            heartScale = 1
        }
    }
}
