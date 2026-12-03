//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

struct SetkaSharedPackCardView: View {
    let link: SetkaSharedPackLinkParser.Link
    var mediaProvider: MediaProviderProtocol?
    let onAdd: () -> Void
    let onView: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                packIcon
                VStack(alignment: .leading, spacing: 4) {
                    Text(link.name ?? "Пак стикеров Сетки")
                        .font(.compound.bodyMDSemibold)
                        .foregroundColor(.compound.textPrimary)
                    Text(kindLabel)
                        .font(.compound.bodySM)
                        .foregroundColor(.compound.textSecondary)
                    if let creatorUserID = link.creatorUserID {
                        Text("Создал(а): \(creatorUserID)")
                            .font(.compound.bodyXS)
                            .foregroundColor(.compound.textSecondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
            }

            HStack(spacing: 8) {
                Button(action: onView) {
                    Text("Посмотреть")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.compound(.secondary))
                
                Button(action: onAdd) {
                    Text("Добавить")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.compound(.primary))
            }
        }
        .padding(16)
        .background(Color.compound.bgSubtleSecondary, in: RoundedRectangle(cornerRadius: 20))
    }

    @ViewBuilder
    private var packIcon: some View {
        Group {
            if let mxc = link.iconMxcUrl, let url = URL(string: mxc) {
                LoadableImage(url: url, mediaProvider: mediaProvider) {
                    placeholderIcon
                }
            } else {
                placeholderIcon
            }
        }
        .frame(width: 54, height: 54)
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private var placeholderIcon: some View {
        RoundedRectangle(cornerRadius: 18)
            .fill(Color.compound.bgCanvasDefault)
            .overlay {
                Text("S")
                    .font(.compound.headingMDBold)
                    .foregroundColor(.compound.textSecondary)
            }
    }

    private var kindLabel: String {
        link.kind?.lowercased() == "emoji" ? "Эмодзи" : "Стикеры"
    }
}
