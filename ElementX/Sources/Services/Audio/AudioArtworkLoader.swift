//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import AVFoundation
import UIKit

enum AudioArtworkLoader {
    /// Loads embedded album artwork from a local audio file (ID3 / MP4 / etc.).
    static func loadArtwork(from fileURL: URL) async -> UIImage? {
        let asset = AVURLAsset(url: fileURL)
        do {
            let metadata = try await asset.load(.commonMetadata)
            for item in metadata {
                guard item.commonKey == .commonKeyArtwork else { continue }
                if let data = try await item.load(.dataValue),
                   let image = UIImage(data: data) {
                    return image
                }
            }
            
            // Fallback: scan formats that put artwork under iTunes/ID3 keys.
            let allMetadata = try await asset.load(.metadata)
            for item in allMetadata {
                if let data = try? await item.load(.dataValue),
                   let image = UIImage(data: data) {
                    return image
                }
            }
        } catch {
            MXLog.verbose("No audio artwork for \(fileURL.lastPathComponent): \(error)")
        }
        return nil
    }
}
