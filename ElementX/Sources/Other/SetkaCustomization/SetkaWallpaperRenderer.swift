//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import CoreImage
import ImageIO
import UIKit

/// A wallpaper bitmap prepared once for display: downsampled, pre-blurred and measured.
struct SetkaRenderedWallpaper {
    let image: UIImage
    /// Average relative luminance (0 = black, 1 = white).
    let luminance: Double
}

/// Loads chat wallpapers off the main thread and caches the result.
///
/// A live SwiftUI `.blur` on a full-screen image is re-rendered every frame while the timeline
/// scrolls over it, which is a major source of GPU load and heat. Baking the blur in avoids that.
@MainActor
enum SetkaWallpaperRenderer {
    private static let cache: NSCache<NSString, Box> = {
        let cache = NSCache<NSString, Box>()
        cache.countLimit = 6
        return cache
    }()

    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    static func cached(url: URL, blurRadius: CGFloat) -> SetkaRenderedWallpaper? {
        cache.object(forKey: key(url: url, blurRadius: blurRadius))?.value
    }

    static func load(url: URL, blurRadius: CGFloat, mediaProvider: MediaProviderProtocol?) async -> SetkaRenderedWallpaper? {
        let cacheKey = key(url: url, blurRadius: blurRadius)
        if let cached = cache.object(forKey: cacheKey) {
            return cached.value
        }

        guard let data = await loadData(url: url, mediaProvider: mediaProvider) else { return nil }

        let screen = UIScreen.main
        let maxPixelSize = max(screen.bounds.width, screen.bounds.height) * screen.scale
        let pixelBlurRadius = blurRadius * screen.scale
        let context = ciContext
        let rendered = await Task.detached(priority: .utility) {
            render(data: data, maxPixelSize: maxPixelSize, blurRadius: pixelBlurRadius, context: context)
        }.value

        if let rendered {
            cache.setObject(Box(rendered), forKey: cacheKey)
        }
        return rendered
    }

    /// Relative luminance of a `#RRGGBB` / `#AARRGGBB` colour wallpaper.
    static func luminance(of color: UIColor) -> Double {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return Double(0.2126 * red + 0.7152 * green + 0.0722 * blue)
    }

    // MARK: - Private

    private final class Box {
        let value: SetkaRenderedWallpaper
        init(_ value: SetkaRenderedWallpaper) { self.value = value }
    }

    private static func key(url: URL, blurRadius: CGFloat) -> NSString {
        "\(url.absoluteString)|\(Int(blurRadius.rounded()))" as NSString
    }

    private static func loadData(url: URL, mediaProvider: MediaProviderProtocol?) async -> Data? {
        if url.scheme == "mxc" {
            guard let mediaProvider, let source = try? MediaSourceProxy(url: url, mimeType: nil) else { return nil }
            return try? await mediaProvider.loadImageDataFromSource(source).get()
        }

        var request = URLRequest(url: url)
        request.cachePolicy = .returnCacheDataElseLoad
        for attempt in 0..<2 {
            if let (data, response) = try? await URLSession.shared.data(for: request),
               (response as? HTTPURLResponse)?.statusCode ?? 200 < 400 {
                return data
            }
            if attempt == 0 { try? await Task.sleep(for: .seconds(1)) }
        }
        return nil
    }

    private nonisolated static func render(data: Data, maxPixelSize: CGFloat, blurRadius: CGFloat, context: CIContext) -> SetkaRenderedWallpaper? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard var cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }

        if blurRadius > 0 {
            let input = CIImage(cgImage: cgImage)
            let blurred = input.clampedToExtent()
                .applyingGaussianBlur(sigma: Double(blurRadius))
                .cropped(to: input.extent)
            if let output = context.createCGImage(blurred, from: input.extent) {
                cgImage = output
            }
        }

        return SetkaRenderedWallpaper(image: UIImage(cgImage: cgImage), luminance: averageLuminance(of: cgImage))
    }

    private nonisolated static func averageLuminance(of image: CGImage) -> Double {
        // Draw into a tiny bitmap; the GPU-free downscale averages the pixels for us.
        let side = 8
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress,
                                          width: side,
                                          height: side,
                                          bitsPerComponent: 8,
                                          bytesPerRow: side * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                return false
            }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return 0.5 }

        var total = 0.0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            total += 0.2126 * Double(pixels[index]) + 0.7152 * Double(pixels[index + 1]) + 0.0722 * Double(pixels[index + 2])
        }
        return total / Double(side * side) / 255
    }
}
