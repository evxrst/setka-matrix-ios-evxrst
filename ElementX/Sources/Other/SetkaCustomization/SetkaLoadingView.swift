//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

/// Branded Setka loading indicator used for full-screen, inline, and modal overlays.
struct SetkaLoadingView: View {
    enum Style {
        /// Fills the available space (screen / sheet body).
        case fullscreen
        /// Compact block for lists and picker panels.
        case compact
    }

    var message: String? = "Загрузка…"
    var style: Style = .fullscreen

    var body: some View {
        Group {
            switch style {
            case .fullscreen:
                VStack(spacing: 18) {
                    loaderBadge(size: 64)
                    if let message {
                        Text(message)
                            .font(.compound.bodyMDSemibold)
                            .foregroundStyle(.compound.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.compound.bgCanvasDefault.ignoresSafeArea())
            case .compact:
                VStack(spacing: 12) {
                    loaderBadge(size: 44)
                    if let message {
                        Text(message)
                            .font(.compound.bodySM)
                            .foregroundStyle(.compound.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(message ?? "Загрузка")
    }

    private func loaderBadge(size: CGFloat) -> some View {
        SetkaAnimatedLoaderView(size: size)
    }
}

struct SetkaLoadingOverlayModifier: ViewModifier {
    let isPresented: Bool
    var message: String?

    func body(content: Content) -> some View {
        content
            .overlay {
                if isPresented {
                    ZStack {
                        Color.black.opacity(0.2)
                            .ignoresSafeArea()

                        VStack(spacing: 14) {
                            SetkaAnimatedLoaderView(size: 52)

                            if let message, !message.isEmpty {
                                Text(message)
                                    .font(.compound.bodySMSemibold)
                                    .foregroundStyle(.compound.textPrimary)
                                    .multilineTextAlignment(.center)
                            }
                        }
                        .padding(.horizontal, 28)
                        .padding(.vertical, 22)
                        .background {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(Color.compound.bgCanvasDefault)
                                .shadow(color: .black.opacity(0.14), radius: 20, y: 8)
                        }
                    }
                    .transition(.opacity)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(message ?? "Загрузка")
                }
            }
            .animation(.easeOut(duration: 0.2), value: isPresented)
    }
}

extension View {
    /// Blocking branded overlay for create / save / upload operations.
    func setkaLoadingOverlay(_ isPresented: Bool, message: String? = "Загрузка…") -> some View {
        modifier(SetkaLoadingOverlayModifier(isPresented: isPresented, message: message))
    }
}

struct SetkaLoadingView_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        Group {
            SetkaLoadingView()
                .previewDisplayName("Fullscreen")

            SetkaLoadingView(message: "Сохранение…", style: .compact)
                .previewDisplayName("Compact")

            Color.compound.bgCanvasDefault
                .setkaLoadingOverlay(true, message: "Загрузка стикера…")
                .previewDisplayName("Overlay")
        }
    }
}
