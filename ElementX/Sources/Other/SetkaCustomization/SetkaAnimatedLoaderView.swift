//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import AVFoundation
import SwiftUI
import UIKit

/// Branded loader. The clip is decoded once into a short frame strip, then every
/// visible spinner just swaps those images. A live `AVAssetReader` + `CIContext`
/// at 30 fps was enough to heat an iPhone 12 until the whole chat dropped frames.
/// The clip has no audio track and is never opened with AVPlayer.
struct SetkaAnimatedLoaderView: View {
    var size: CGFloat = 64

    var body: some View {
        SetkaLoaderFrameView()
            .frame(width: size, height: size)
            .accessibilityLabel(L10n.commonLoading)
    }
}

private struct SetkaLoaderFrameView: UIViewRepresentable {
    func makeUIView(context: Context) -> SetkaLoaderImageView {
        let view = SetkaLoaderImageView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.isOpaque = false
        view.contentMode = .scaleAspectFit
        view.layer.magnificationFilter = .trilinear
        view.layer.minificationFilter = .trilinear
        return view
    }

    func updateUIView(_ uiView: SetkaLoaderImageView, context: Context) { }
}

/// UIImageView so a new frame does not invalidate the SwiftUI bubble that hosts it.
private final class SetkaLoaderImageView: UIImageView {
    private var registered = false

    override func didMoveToWindow() {
        super.didMoveToWindow()
        let visible = window != nil
        guard visible != registered else { return }
        registered = visible
        MainActor.assumeIsolated {
            if visible {
                SetkaLoaderFrameSource.shared.add(self)
            } else {
                SetkaLoaderFrameSource.shared.remove(self)
            }
        }
    }
}

@MainActor
private final class SetkaLoaderFrameSource {
    static let shared = SetkaLoaderFrameSource()

    private let views = NSHashTable<SetkaLoaderImageView>.weakObjects()
    private let reel = SetkaLoaderReel()
    private var link: CADisplayLink?
    private var linkProxy: SetkaLoaderDisplayLinkProxy?
    private var scrollObserver: SetkaLoaderScrollObserver?
    private var decoder: Task<Void, Never>?
    private var frameIndex = 0
    private var lastAdvance = 0.0
    private var currentImage: UIImage?
    private var sceneObservers: [NSObjectProtocol] = []

    func add(_ view: SetkaLoaderImageView) {
        views.add(view)
        view.image = currentImage
        guard views.allObjects.count == 1 else { return }
        start()
    }

    func remove(_ view: SetkaLoaderImageView) {
        views.remove(view)
        guard views.allObjects.isEmpty else { return }
        stopLink()
    }

    private func start() {
        if link == nil {
            let proxy = SetkaLoaderDisplayLinkProxy { [weak self] in
                self?.tick()
            }
            let link = CADisplayLink(target: proxy, selector: #selector(SetkaLoaderDisplayLinkProxy.step))
            // Native cadence. A 30 fps cap on this link made the rest of the app feel like 30 Hz.
            link.add(to: .main, forMode: .common)
            link.isPaused = SetkaScrollMotion.isScrolling || !Self.isAppActive
            self.link = link
            linkProxy = proxy
        }
        if scrollObserver == nil {
            let observer = SetkaLoaderScrollObserver { [weak self] in
                self?.link?.isPaused = SetkaScrollMotion.isScrolling || !Self.isAppActive
            }
            NotificationCenter.default.addObserver(observer,
                                                   selector: #selector(SetkaLoaderScrollObserver.changed),
                                                   name: SetkaScrollMotion.didChange,
                                                   object: nil)
            scrollObserver = observer
        }
        if sceneObservers.isEmpty {
            let center = NotificationCenter.default
            sceneObservers = [
                center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.link?.isPaused = true }
                },
                center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.link?.isPaused = SetkaScrollMotion.isScrolling }
                }
            ]
        }
        guard reel.isEmpty, decoder == nil, let url = Self.videoURL else { return }
        let reel = reel
        decoder = Task.detached(priority: .utility) {
            await SetkaLoaderDecoder.decode(url: url, into: reel)
        }
    }

    private func stopLink() {
        link?.invalidate()
        link = nil
        linkProxy = nil
        if let scrollObserver {
            NotificationCenter.default.removeObserver(scrollObserver)
        }
        scrollObserver = nil
        for observer in sceneObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        sceneObservers = []
    }

    private static var isAppActive: Bool {
        UIApplication.shared.applicationState == .active
    }

    private func tick() {
        if SetkaScrollMotion.isScrolling || !Self.isAppActive {
            link?.isPaused = true
            return
        }
        let now = CACurrentMediaTime()
        guard now - lastAdvance >= 1.0 / 12.0 else { return }
        guard let frame = reel.frame(at: frameIndex) else { return }
        lastAdvance = now
        frameIndex += 1
        let image = UIImage(cgImage: frame)
        currentImage = image
        for view in views.allObjects {
            view.image = image
        }
    }

    private static var videoURL: URL? {
        Bundle.main.url(forResource: "setka_loader_glow", withExtension: "mp4", subdirectory: "Animations")
            ?? Bundle.main.url(forResource: "setka_loader_glow", withExtension: "mp4")
    }
}

private final class SetkaLoaderDisplayLinkProxy: NSObject {
    private let tick: @MainActor () -> Void

    init(tick: @escaping @MainActor () -> Void) {
        self.tick = tick
    }

    @objc func step() {
        MainActor.assumeIsolated {
            self.tick()
        }
    }
}

private final class SetkaLoaderScrollObserver: NSObject {
    private let onChange: @MainActor () -> Void

    init(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
    }

    @objc func changed() {
        MainActor.assumeIsolated {
            self.onChange()
        }
    }
}

/// Frames decoded once and kept for the rest of the process.
private final class SetkaLoaderReel: @unchecked Sendable {
    private let lock = NSLock()
    private var frames: [CGImage] = []

    var isEmpty: Bool {
        lock.lock()
        defer { lock.unlock() }
        return frames.isEmpty
    }

    func append(_ frame: CGImage) {
        lock.lock()
        frames.append(frame)
        lock.unlock()
    }

    func frame(at index: Int) -> CGImage? {
        lock.lock()
        defer { lock.unlock() }
        guard !frames.isEmpty else { return nil }
        return frames[index % frames.count]
    }
}

private enum SetkaLoaderDecoder {
    /// 128 px is enough for a 48 pt glow on a 3x phone. ~8 fps over the 13 s clip
    /// stays under 10 MB instead of decoding the file forever.
    private static let maxPixelSize = CGSize(width: 128, height: 128)
    private static let framesPerSecond = 8.0
    private static let maxFrames = 100

    static func decode(url: URL, into reel: SetkaLoaderReel) async {
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration) else { return }
        let seconds = duration.seconds
        guard seconds.isFinite, seconds > 0 else { return }

        let generator = AVAssetImageGenerator(asset: asset)
        generator.maximumSize = maxPixelSize
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.04, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.04, preferredTimescale: 600)

        let count = min(maxFrames, max(1, Int(seconds * framesPerSecond)))
        let step = seconds / Double(count)
        for index in 0..<count {
            if Task.isCancelled { return }
            let time = CMTime(seconds: Double(index) * step, preferredTimescale: 600)
            guard let (image, _) = try? await generator.image(at: time) else { continue }
            reel.append(Self.transparentBackdrop(image))
        }
    }

    /// The source clip is filmed on black. Near-black pixels become clear so the glow sits on the chat.
    private static func transparentBackdrop(_ image: CGImage) -> CGImage {
        let width = image.width
        let height = image.height
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let context = CGContext(data: nil,
                                      width: width,
                                      height: height,
                                      bitsPerComponent: 8,
                                      bytesPerRow: width * 4,
                                      space: colorSpace,
                                      bitmapInfo: bitmapInfo) else {
            return image
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return image }
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        for index in 0..<(width * height) {
            let offset = index * 4
            let red = Int(pixels[offset])
            let green = Int(pixels[offset + 1])
            let blue = Int(pixels[offset + 2])
            let brightest = max(red, green, blue)
            if brightest < 28 {
                pixels[offset] = 0
                pixels[offset + 1] = 0
                pixels[offset + 2] = 0
                pixels[offset + 3] = 0
            } else {
                pixels[offset + 3] = UInt8(min(255, brightest))
            }
        }
        return context.makeImage() ?? image
    }
}

struct SetkaAnimatedLoaderView_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        VStack(spacing: 24) {
            SetkaAnimatedLoaderView(size: 120)
            SetkaAnimatedLoaderView(size: 64)
            SetkaAnimatedLoaderView(size: 44)
        }
        .padding(32)
        .background(Color.black)
    }
}
