//
// Copyright 2025 Element Creations Ltd.
// Copyright 2024-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct RoomListFiltersView: View {
    @ObservedObject var store: SetkaChatFoldersStore
    var embedded = false
    var selectionAnimation: Animation = .spring(response: 0.42, dampingFraction: 0.82)
    @Namespace private var filterSelectionNamespace
    
    var body: some View {
        let folders = store.folders
        let scrolls = folders.count >= 4
        ScrollViewReader { proxy in
            Group {
                if scrolls {
                    ScrollView(.horizontal, showsIndicators: false) {
                        chipRow(folders, equalWidth: false)
                    }
                } else {
                    chipRow(folders, equalWidth: true)
                }
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 3)
            .padding(.horizontal, embedded ? 4 : 8)
            .padding(.vertical, embedded ? 2 : 4)
            .onAppear {
                DispatchQueue.main.async {
                    scrollSelectedChip(using: proxy, animated: false)
                }
            }
            .onChange(of: store.selectedFolderID) { _, _ in
                scrollSelectedChip(using: proxy, animated: true)
            }
        }
    }

    private func chipRow(_ folders: [SetkaChatFolder], equalWidth: Bool) -> some View {
        HStack(spacing: equalWidth ? 4 : 6) {
            ForEach(folders) { folder in
                RoomListFilterView(title: folder.title,
                                   isActive: binding(for: folder),
                                   selectionNamespace: filterSelectionNamespace,
                                   selectionAnimation: selectionAnimation,
                                   compact: true,
                                   sharedBar: true,
                                   fillsSlot: equalWidth)
                    .frame(maxWidth: equalWidth ? .infinity : nil)
                    .id(folder.id)
            }
        }
        .animation(selectionAnimation, value: store.selectedFolderID)
    }
    
    private func scrollSelectedChip(using proxy: ScrollViewProxy, animated: Bool) {
        let action = {
            proxy.scrollTo(store.selectedFolderID, anchor: .center)
        }
        if animated {
            withAnimation(selectionAnimation, action)
        } else {
            action()
        }
    }
    
    private func binding(for folder: SetkaChatFolder) -> Binding<Bool> {
        Binding(get: { store.selectedFolderID == folder.id },
                set: { isEnabled in
                    guard isEnabled else { return }
                    withAnimation(selectionAnimation) {
                        store.select(folderID: folder.id)
                    }
                })
    }
}

// MARK: - Previews

struct RoomListFiltersView_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        RoomListFiltersView(store: .shared)
    }
}
