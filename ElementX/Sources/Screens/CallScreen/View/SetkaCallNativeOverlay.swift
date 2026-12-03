//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import AVKit
import SwiftUI

struct SetkaCallNativeOverlay: View {
    @ObservedObject var context: CallScreenViewModel.Context

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            HStack(spacing: 16) {
                Button {
                    context.send(viewAction: .navigateBack)
                } label: {
                    Label("Назад", systemImage: "chevron.backward")
                }
                .buttonStyle(.bordered)

                Spacer()

                AVRoutePickerViewRepresentable()
                    .frame(width: 44, height: 44)

                Button(role: .destructive) {
                    context.send(viewAction: .endCall)
                } label: {
                    Label("Завершить", systemImage: "phone.down.fill")
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .background(.ultraThinMaterial, in: Capsule())
            .padding(.bottom, 24)
        }
        .allowsHitTesting(true)
    }
}

private struct AVRoutePickerViewRepresentable: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = UIColor.label
        return view
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) { }
}
