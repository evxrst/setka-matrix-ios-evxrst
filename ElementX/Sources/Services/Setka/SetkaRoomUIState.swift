//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

struct SetkaStickerPreviewState: Equatable {
    let sticker: SetkaSticker
}

@MainActor
final class SetkaRoomUIState: ObservableObject {
    @Published var showVideoNoteComposer = false
    @Published var autoStartVideoNoteRecording = false
    @Published var showPackEditor = false
    @Published var stickerPreviewState: SetkaStickerPreviewState?
    @Published var isStickerPreviewGestureActive = false
    @Published var isInlinePickerVisible = false
    @Published var overlayCommandSuggestions: [SuggestionItem] = []
    var onSelectOverlayCommand: ((SuggestionItem) -> Void)?

    var shouldBlockInteractivePop: Bool {
        isStickerPreviewGestureActive
    }

    func updateStickerPreview(_ sticker: SetkaSticker?) {
        if let sticker {
            stickerPreviewState = SetkaStickerPreviewState(sticker: sticker)
            isStickerPreviewGestureActive = true
        } else {
            stickerPreviewState = nil
            isStickerPreviewGestureActive = false
        }
    }

    func setStickerPreviewGestureActive(_ isActive: Bool) {
        isStickerPreviewGestureActive = isActive
        if !isActive {
            stickerPreviewState = nil
        }
    }

    func updateOverlayCommandSuggestions(_ items: [SuggestionItem], onSelect: ((SuggestionItem) -> Void)?) {
        let commands = items.filter {
            if case .command = $0.suggestionType { return true }
            return false
        }
        if overlayCommandSuggestions != commands {
            overlayCommandSuggestions = commands
        }
        onSelectOverlayCommand = onSelect
    }

    func clearOverlayCommandSuggestions() {
        if !overlayCommandSuggestions.isEmpty {
            overlayCommandSuggestions = []
        }
        onSelectOverlayCommand = nil
    }
}
