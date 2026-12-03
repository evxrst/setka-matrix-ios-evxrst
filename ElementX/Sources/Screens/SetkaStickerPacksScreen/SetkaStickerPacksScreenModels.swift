//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import ImageIO

enum SetkaStickerPacksScreenViewModelAction {
    case dismiss
    case stickerSent
}

struct SetkaPackSharePayload: Hashable, Identifiable {
    let id = UUID()
    let title: String
    let url: String
}

enum SetkaStickerPacksScreenViewAction {
    case refresh
    case createPack(name: String, kind: SetkaPackKind)
    case deletePack(SetkaStickerPack)
    case sharePack(SetkaStickerPack)
    case importPack(token: String)
    case sendSticker(SetkaSticker, roomID: String)
    case openEditor(SetkaStickerPack)
    case renamePack(packID: String, name: String)
    case addSticker(packID: String, data: Data, mimeType: String)
    case setPackCover(packID: String, data: Data, mimeType: String)
    case deleteSticker(packID: String, stickerID: String)
    case dismiss
}

struct SetkaStickerPacksScreenViewState: BindableState {
    var isLoading = true
    var packs: [SetkaStickerPack] = []
    var editorPack: SetkaStickerPack?
    var error: String?
    var isCreating = false
    var isUploading = false
    /// Non-nil while a blocking pack operation is in progress (share / delete / rename / …).
    var processingMessage: String?
    var sentStickerSuccessfully = false

    var bindings: SetkaStickerPacksScreenViewStateBindings

    var loadingOverlayMessage: String? {
        if let processingMessage {
            return processingMessage
        }
        if isCreating {
            return "Создание пака…"
        }
        if isUploading {
            return "Загрузка медиа…"
        }
        return nil
    }

    var showsLoadingOverlay: Bool {
        loadingOverlayMessage != nil
    }
}

struct SetkaStickerPacksScreenViewStateBindings {
    var alertInfo: AlertInfo<SetkaStickerPacksScreenAlertType>?
    var showCreateSheet = false
    var newPackName = ""
    var newPackKind: SetkaPackKind = .sticker
    var showImportSheet = false
    var importToken = ""
    var showEditorSheet = false
    var showImagePicker = false
    var sharePayload: SetkaPackSharePayload?
}

enum SetkaStickerPacksScreenAlertType: Hashable {
    case error
    case deleteConfirm(SetkaStickerPack)
}

enum SetkaPackMediaValidationError: LocalizedError {
    case invalidMediaType

    var errorDescription: String? {
        switch self {
        case .invalidMediaType:
            return "Можно загрузить только изображение (PNG/JPG/WEBP/GIF/HEIC)."
        }
    }
}

enum SetkaPackMediaRequirements {
    static let emojiPixelSize = 50
    static let allowedMimePrefix = "image/"
    static let uploadHint = "Требования: только изображения (PNG/JPG/WEBP/GIF/HEIC). Для эмодзи размер в чате фиксируется как 50x50."

    static func makeSticker(data: Data,
                            mimeType: String,
                            kind: SetkaPackKind,
                            baseName: String) -> Result<SetkaSticker, SetkaPackMediaValidationError> {
        let normalizedMimeType = mimeType.lowercased()
        guard normalizedMimeType.hasPrefix(allowedMimePrefix) else {
            return .failure(.invalidMediaType)
        }

        let uniqueName = uniqueStickerName(baseName: baseName)
        let name = kind == .emoji ? ":\(uniqueName):" : uniqueName
        let (width, height) = imageDimensions(from: data)
        let stickerWidth: Int?
        let stickerHeight: Int?

        switch kind {
        case .emoji:
            stickerWidth = emojiPixelSize
            stickerHeight = emojiPixelSize
        case .sticker:
            stickerWidth = width
            stickerHeight = height
        }

        return .success(SetkaSticker(id: UUID().uuidString,
                                     name: name,
                                     mxcUrl: "",
                                     mimeType: normalizedMimeType,
                                     width: stickerWidth,
                                     height: stickerHeight,
                                     size: Int64(data.count),
                                     emoji: kind == .emoji ? name : nil))
    }

    static func uploadFilename(from stickerName: String, mimeType: String) -> String {
        let ext = mimeType.components(separatedBy: "/").last?.lowercased() ?? "png"
        let sanitizedName = stickerName
            .replacingOccurrences(of: " ", with: "_")
            .lowercased()
        return "\(sanitizedName).\(ext)"
    }

    private static func uniqueStickerName(baseName: String) -> String {
        let normalized = baseName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"\.[A-Za-z0-9]+$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: "_", options: .regularExpression)
            .replacingOccurrences(of: #"[^A-Za-z0-9_]+"#, with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
            .lowercased()
        let fallback = normalized.isEmpty ? "sticker" : normalized
        return "\(fallback)_\(String(UUID().uuidString.prefix(6)).lowercased())"
    }

    private static func imageDimensions(from data: Data) -> (Int?, Int?) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return (nil, nil)
        }

        let width = properties[kCGImagePropertyPixelWidth] as? Int
        let height = properties[kCGImagePropertyPixelHeight] as? Int
        return (width, height)
    }
}
