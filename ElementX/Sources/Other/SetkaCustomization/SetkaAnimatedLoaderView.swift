//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import AVFoundation
import SwiftUI

/// Branded loader. One shared video-track decoder feeds every visible spinner,
/// so downloading a file and opening a screen do not each start a player.
/// The clip has no audio track and is never opened with AVPlayer.
struct SetkaAnimatedLoaderView: View {
    var size: CGFloat = 64

    var body: some View {
        SetkaLoaderFrameView()
            .frame(width: size, height: size)
            .accessibilityLabel(L10n.commonLoading)
    }
}

private struct SetkaLoaderFrameView: View {
    @ObservedObject private var source = SetkaLoaderFrameSource.shared

    var body: some View {
        Group {
            if let image = source.image {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .blendMode(.plusLighter)
            } else {
                Color.clear
            }
        }
        .onAppear { source.retain() }
        .onDisappear { source.release() }
    }
}

@MainActor
private final class SetkaLoaderFrameSource: ObservableObject {
    static let shared = SetkaLoaderFrameSource()

    @Published private(set) var image: UIImage?

    private var consumers = 0
    private var link: CADisplayLink?
    private var linkProxy: SetkaLoaderDisplayLinkProxy?
    private var decoder: Task<Void, Never>?
    private let slot = SetkaLoaderFrameSlot()

    func retain() {
        consumers += 1
        guard consumers == 1 else { return }
        start()
    }

    func release() {
        consumers = max(0, consumers - 1)
        guard consumers == 0 else { return }
        stop()
    }

    private func start() {
        guard link == nil, let url = Self.videoURL else { return }
        let proxy = SetkaLoaderDisplayLinkProxy { [weak self] in
            self?.publishLatest()
        }
        let link = CADisplayLink(target: proxy, selector: #selector(SetkaLoaderDisplayLinkProxy.step))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 30, preferred: 30)
        link.add(to: .main, forMode: .common)
        self.link = link
        linkProxy = proxy
        let slot = slot
        decoder = Task.detached(priority: .utility) {
            await SetkaLoaderDecoder.run(url: url, slot: slot)
        }
    }

    private func stop() {
        link?.invalidate()
        link = nil
        linkProxy = nil
        decoder?.cancel()
        decoder = nil
    }

    private func publishLatest() {
        guard let frame = slot.takeIfNew() else { return }
        image = UIImage(cgImage: frame)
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

private final class SetkaLoaderFrameSlot: @unchecked Sendable {
    private let lock = NSLock()
    private var image: CGImage?
    private var generation = 0
    private var published = 0

    func push(_ image: CGImage) {
        lock.lock()
        self.image = image
        generation += 1
        lock.unlock()
    }

    func takeIfNew() -> CGImage? {
        lock.lock()
        defer { lock.unlock() }
        guard generation != published, let image else { return nil }
        published = generation
        return image
    }
}

private enum SetkaLoaderDecoder {
    static func run(url: URL, slot: SetkaLoaderFrameSlot) async {
        let context = CIContext(options: [.cacheIntermediates: false])
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first else { return }
        while !Task.isCancelled {
            guard let reader = try? AVAssetReader(asset: asset) else { return }
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ])
            output.alwaysCopiesSampleData = false
            reader.add(output)
            guard reader.startReading() else { return }
            while !Task.isCancelled, let sample = output.copyNextSampleBuffer() {
                if let buffer = CMSampleBufferGetImageBuffer(sample) {
                    let image = CIImage(cvPixelBuffer: buffer)
                    if let frame = context.createCGImage(image, from: image.extent) {
                        slot.push(frame)
                    }
                }
                try? await Task.sleep(for: .milliseconds(33))
            }
        }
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
