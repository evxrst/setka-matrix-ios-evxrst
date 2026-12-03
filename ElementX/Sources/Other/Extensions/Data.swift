//
// Copyright 2025 Element Creations Ltd.
// Copyright 2024-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

extension Data {
    /// GIF87a / GIF89a header — used when Matrix MIME is missing (common for Setka MXC URLs).
    var isGIF: Bool {
        starts(with: [0x47, 0x49, 0x46, 0x38, 0x39, 0x61]) // GIF89a
            || starts(with: [0x47, 0x49, 0x46, 0x38, 0x37, 0x61]) // GIF87a
    }

    /// Animated WebP (`RIFF....WEBP` plus an `ANIM` chunk).
    var isAnimatedWebP: Bool {
        guard count >= 12 else { return false }
        let header = [UInt8](prefix(12))
        guard header[0] == 0x52, header[1] == 0x49, header[2] == 0x46, header[3] == 0x46,
              header[8] == 0x57, header[9] == 0x45, header[10] == 0x42, header[11] == 0x50 else {
            return false
        }
        return range(of: Data("ANIM".utf8)) != nil
    }

    var isAnimatedImage: Bool {
        isGIF || isAnimatedWebP
    }
    
    init?(hexString: String) {
        self.init()
        
        var hex = hexString
        
        // If the hex string has an odd length, prepend a zero
        if hex.count % 2 != 0 {
            hex = "0" + hex
        }
        
        for i in stride(from: 0, to: hex.count, by: 2) {
            let startIndex = hex.index(hex.startIndex, offsetBy: i)
            let endIndex = hex.index(hex.startIndex, offsetBy: i + 2)
            let byteString = String(hex[startIndex..<endIndex])
            
            if let byte = UInt8(byteString, radix: 16) {
                append(byte)
            } else {
                return nil
            }
        }
    }
}
