//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import AVFoundation
import Compound
import SwiftUI
import UIKit

/// Branded splash shown while the app coordinator restores the session (replaces grey blank screen).
struct SetkaLaunchSplashView: View {
    let isFirstInstall: Bool
    var userID: String?
    var now: Date = .now

    @ObservedObject private var intro = SetkaIntroState.shared
    @State private var messageIndex = 0
    @State private var messageOpacity = 0.0

    private var messages: [String] {
        if isFirstInstall {
            return [
                UntranslatedL10n.screenSetkaLaunchWelcome,
                UntranslatedL10n.screenSetkaLaunchPreparingEncryption,
                UntranslatedL10n.screenSetkaLaunchLoadingChats,
                UntranslatedL10n.screenSetkaLaunchConnecting
            ]
        }
        return [
            SetkaLaunchGreeting.message(userID: userID, now: now),
            UntranslatedL10n.screenSetkaLaunchGladToSeeYou,
            UntranslatedL10n.screenSetkaLaunchSyncMessages,
            UntranslatedL10n.screenSetkaLaunchUpdatingFeed,
            UntranslatedL10n.screenSetkaLaunchCheckingConnection,
            UntranslatedL10n.screenSetkaLaunchConnecting
        ]
    }

    var body: some View {
        ZStack {
            // The cold-start intro plays in `SetkaIntroOverlay` above; this keeps its final frame.
            SetkaIntroBackdrop(showsFinalFrameOnly: true)

            VStack(spacing: 0) {
                Spacer()
                Text(currentMessage)
                    .font(.compound.bodyMDSemibold)
                    .foregroundStyle(Color.white.opacity(0.72))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                    .padding(.bottom, 72)
                    .opacity(messageOpacity)
                    .accessibilityLabel(currentMessage)
            }
        }
        .ignoresSafeArea()
        .task(id: intro.isPlaying) {
            guard !intro.isPlaying else { return }
            await rotateMessages()
        }
    }

    private var currentMessage: String {
        guard !messages.isEmpty else { return UntranslatedL10n.screenSetkaLaunchGladToSeeYou }
        return messages[messageIndex % messages.count]
    }

    @MainActor
    private func rotateMessages() async {
        withAnimation(.easeIn(duration: 0.35)) {
            messageOpacity = 1
        }

        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(isFirstInstall ? 1.0 : 1.4))
            guard !Task.isCancelled else { return }

            withAnimation(.easeOut(duration: 0.35)) {
                messageOpacity = 0
            }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }

            messageIndex = (messageIndex + 1) % messages.count
            withAnimation(.easeIn(duration: 0.35)) {
                messageOpacity = 1
            }
        }
    }
}

/// Whether the cold-start intro video is still on screen.
@MainActor
final class SetkaIntroState: ObservableObject {
    static let shared = SetkaIntroState()

    @Published private(set) var isPlaying = !ProcessInfo.isRunningTests && !UIAccessibility.isReduceMotionEnabled
    /// About 30% of cold starts play the intro as ASCII instead of the video.
    let useASCII: Bool

    private init() {
        let canPlay = !ProcessInfo.isRunningTests && !UIAccessibility.isReduceMotionEnabled
        isPlaying = canPlay
        useASCII = canPlay && Int.random(in: 0..<100) < 30
    }

    func finish() {
        guard isPlaying else { return }
        withAnimation(.easeOut(duration: 0.35)) {
            isPlaying = false
        }
    }
}

/// Full-screen intro shown once per cold start above the whole app, so it always reaches the
/// final logo even when the session restores faster than the video. Tap to skip.
struct SetkaIntroOverlay: View {
    @ObservedObject private var intro = SetkaIntroState.shared

    var body: some View {
        if intro.isPlaying {
            SetkaIntroBackdrop(showsFinalFrameOnly: false) {
                intro.finish()
            }
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture { intro.finish() }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(UntranslatedL10n.screenSetkaLaunchSkipHint)
            .transition(.opacity)
            .zIndex(1)
            .task {
                // Never let a stalled video block the app. The intro itself is 4.2s.
                try? await Task.sleep(for: .seconds(8))
                intro.finish()
            }
        }
    }
}

/// The intro video on its matching background, with edges faded so no seam shows.
private struct SetkaIntroBackdrop: View {
    /// Matches the intro video's side edges so the letterbox edges are invisible.
    static let backgroundColor = Color(red: 18 / 255, green: 18 / 255, blue: 24 / 255)

    let showsFinalFrameOnly: Bool
    var onFinish: (() -> Void)?

    var body: some View {
        ZStack {
            Self.backgroundColor
                .ignoresSafeArea()

            if !showsFinalFrameOnly, SetkaIntroState.shared.useASCII {
                SetkaAsciiIntroView(onFinish: onFinish)
                    .accessibilityLabel("Сетка Matrix")
            } else {
                SetkaIntroVideoView(showsFinalFrameOnly: showsFinalFrameOnly, onFinish: onFinish)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .mask {
                        // The video has a soft centre glow; fade it into the flat background short of the logo (21–79% of the height).
                        LinearGradient(stops: [.init(color: .clear, location: 0),
                                               .init(color: .black, location: 0.18),
                                               .init(color: .black, location: 0.82),
                                               .init(color: .clear, location: 1)],
                                       startPoint: .top,
                                       endPoint: .bottom)
                    }
                    .mask {
                        // The video spans the full portrait width, so soften its sides too; the logo starts at 11%.
                        LinearGradient(stops: [.init(color: .clear, location: 0),
                                               .init(color: .black, location: 0.08),
                                               .init(color: .black, location: 0.92),
                                               .init(color: .clear, location: 1)],
                                       startPoint: .leading,
                                       endPoint: .trailing)
                    }
                    .accessibilityLabel("Сетка Matrix")
            }
        }
    }
}

/// Plays the bundled Setka intro once (muted) and holds on the final logo frame.
private struct SetkaIntroVideoView: UIViewRepresentable {
    var showsFinalFrameOnly: Bool
    var onFinish: (() -> Void)?

    func makeUIView(context: Context) -> SetkaIntroPlayerView {
        SetkaIntroPlayerView(showsFinalFrameOnly: showsFinalFrameOnly, onFinish: onFinish)
    }

    func updateUIView(_ uiView: SetkaIntroPlayerView, context: Context) { }

    static func dismantleUIView(_ uiView: SetkaIntroPlayerView, coordinator: ()) {
        uiView.stop()
    }
}

private final class SetkaIntroPlayerView: UIView {
    private var player: AVPlayer?
    private let showsFinalFrameOnly: Bool
    private let onFinish: (() -> Void)?
    private var endObserver: NSObjectProtocol?

    override static var layerClass: AnyClass {
        AVPlayerLayer.self
    }

    private var playerLayer: AVPlayerLayer? {
        layer as? AVPlayerLayer
    }

    init(showsFinalFrameOnly: Bool, onFinish: (() -> Void)?) {
        self.showsFinalFrameOnly = showsFinalFrameOnly
        self.onFinish = onFinish
        super.init(frame: .zero)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        playerLayer?.videoGravity = .resizeAspect

        guard let url = Self.videoURL else {
            MXLog.error("Setka intro video is missing from the bundle")
            DispatchQueue.main.async { onFinish?() }
            return
        }

        // No audio renderer at all. A muted AVPlayer(url:) still opens the shared
        // audio session and pauses Spotify.
        let player = AVPlayer()
        player.isMuted = true
        player.volume = 0
        player.actionAtItemEnd = .pause
        player.preventsDisplaySleepDuringVideoPlayback = false
        playerLayer?.player = player
        self.player = player

        Task { [weak self] in
            guard let item = await Self.makeVideoOnlyItem(url: url) else {
                await MainActor.run { self?.onFinish?() }
                return
            }
            await MainActor.run {
                guard let self else { return }
                Self.keepOtherAppsAudioPlaying()
                self.player?.replaceCurrentItem(with: item)
                self.observeEnd(of: item)
                if self.showsFinalFrameOnly {
                    self.seekToLastFrame(of: item)
                } else if self.window != nil {
                    self.player?.play()
                }
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil, !showsFinalFrameOnly {
            player?.play()
        }
    }

    func stop() {
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        playerLayer?.player = nil
        player = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
    }

    private func observeEnd(of item: AVPlayerItem) {
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification,
                                                             object: item,
                                                             queue: .main) { [weak self] _ in
            self?.onFinish?()
        }
    }

    private func seekToLastFrame(of item: AVPlayerItem) {
        Task { [weak player] in
            guard let duration = try? await item.asset.load(.duration) else { return }
            let lastFrame = CMTimeSubtract(duration, CMTime(value: 1, timescale: 30))
            await player?.seek(to: lastFrame, toleranceBefore: .zero, toleranceAfter: .zero)
        }
    }

    /// Video track only, so AVPlayer never creates an audio playback component.
    private static func makeVideoOnlyItem(url: URL) async -> AVPlayerItem? {
        let asset = AVURLAsset(url: url)
        guard let videoTrack = try? await asset.loadTracks(withMediaType: .video).first,
              let duration = try? await asset.load(.duration),
              duration.isValid, duration.seconds > 0 else {
            return nil
        }
        let composition = AVMutableComposition()
        guard let compositionTrack = composition.addMutableTrack(withMediaType: .video,
                                                                 preferredTrackID: kCMPersistentTrackID_Invalid) else {
            return nil
        }
        do {
            try compositionTrack.insertTimeRange(CMTimeRange(start: .zero, duration: duration),
                                                 of: videoTrack,
                                                 at: .zero)
            compositionTrack.preferredTransform = try await videoTrack.load(.preferredTransform)
        } catch {
            MXLog.error("Setka intro failed to drop the audio track: \(error)")
            return nil
        }
        return AVPlayerItem(asset: composition)
    }

    /// Ambient + mix, and never activate the session. Playback category is what pauses Spotify.
    private static func keepOtherAppsAudioPlaying() {
        let session = AVAudioSession.sharedInstance()
        guard session.category != .playAndRecord else { return }
        try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
    }

    private static var videoURL: URL? {
        Bundle.main.url(forResource: "cetka_matrix_intro", withExtension: "mp4", subdirectory: "Animations")
            ?? Bundle.main.url(forResource: "cetka_matrix_intro", withExtension: "mp4")
    }
}

/// Plays the bundled intro by reading its frames and drawing each one as coloured ASCII.
private struct SetkaAsciiIntroView: UIViewRepresentable {
    var onFinish: (() -> Void)?

    func makeUIView(context: Context) -> SetkaAsciiIntroPlayerView {
        let view = SetkaAsciiIntroPlayerView()
        view.onFinish = onFinish
        return view
    }

    func updateUIView(_ uiView: SetkaAsciiIntroPlayerView, context: Context) {
        uiView.onFinish = onFinish
    }

    static func dismantleUIView(_ uiView: SetkaAsciiIntroPlayerView, coordinator: ()) {
        uiView.stop()
    }
}

/// Decodes `cetka_matrix_intro.mp4` in order and shows every frame as ASCII at its own timestamp.
private final class SetkaAsciiIntroPlayerView: UIView {
    var onFinish: (() -> Void)?

    private let imageView = UIImageView()
    private let queue = DispatchQueue(label: "setka.ascii.intro", qos: .userInitiated)
    private var didStart = false
    private var didFinish = false
    private var cancelled = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isUserInteractionEnabled = false
        imageView.contentMode = .scaleAspectFit
        imageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: trailingAnchor),
            imageView.topAnchor.constraint(equalTo: topAnchor),
            imageView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        startIfNeeded()
    }

    func stop() {
        cancelled = true
        onFinish = nil
    }

    private func startIfNeeded() {
        guard !didStart, bounds.width > 1, bounds.height > 1 else { return }
        didStart = true
        let canvas = bounds.size
        guard let url = Bundle.main.url(forResource: "cetka_matrix_intro", withExtension: "mp4", subdirectory: "Animations")
            ?? Bundle.main.url(forResource: "cetka_matrix_intro", withExtension: "mp4") else {
            finish()
            return
        }
        queue.async { [weak self] in
            self?.playVideo(at: url, canvas: canvas)
        }
    }

    private func playVideo(at url: URL, canvas: CGSize) {
        guard let session = Self.makeReader(for: url) else {
            finish()
            return
        }
        let output = session.output

        let font = UIFont.monospacedSystemFont(ofSize: 6, weight: .semibold)
        let cell = ("M" as NSString).size(withAttributes: [.font: font])
        let columns = min(96, max(48, Int(canvas.width / max(cell.width, 1))))
        let rows = max(18, Int((CGFloat(columns) * cell.width * 9 / 16) / max(cell.height, 1)))
        let clock = CACurrentMediaTime()
        var lastShown = -1.0

        while !cancelled, session.reader.status == .reading {
            guard let sample = output.copyNextSampleBuffer(),
                  let buffer = CMSampleBufferGetImageBuffer(sample) else {
                break
            }
            let timestamp = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            // Stay on the video clock: drop a frame rather than drift into a different animation.
            if timestamp.isFinite, clock + timestamp < CACurrentMediaTime() - 0.05 {
                continue
            }
            if timestamp.isFinite, timestamp - lastShown < 1.0 / 20.0 {
                continue
            }
            guard let image = SetkaAsciiFrameRenderer.image(from: buffer,
                                                            columns: columns,
                                                            rows: rows,
                                                            font: font,
                                                            cell: cell) else {
                continue
            }
            lastShown = timestamp
            let delay = clock + timestamp - CACurrentMediaTime()
            if delay > 0, !cancelled {
                Thread.sleep(forTimeInterval: delay)
            }
            guard !cancelled else { break }
            DispatchQueue.main.async { [weak self] in
                self?.imageView.image = image
            }
        }
        finish()
    }

    private static func makeReader(for url: URL) -> (reader: AVAssetReader, output: AVAssetReaderTrackOutput)? {
        let asset = AVURLAsset(url: url)
        guard let track = asset.tracks(withMediaType: .video).first,
              let reader = try? AVAssetReader(asset: asset) else {
            return nil
        }
        let settings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return nil }
        reader.add(output)
        guard reader.startReading() else { return nil }
        return (reader, output)
    }

    private func finish() {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.didFinish else { return }
            self.didFinish = true
            self.onFinish?()
        }
    }
}

private enum SetkaAsciiFrameRenderer {
    private static let ramp = Array(" .:-=+*#%@")

    static func image(from buffer: CVPixelBuffer, columns: Int, rows: Int, font: UIFont, cell: CGSize) -> UIImage? {
        guard CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }

        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let pixels = base.assumingMemoryBound(to: UInt8.self)
        let canvas = CGSize(width: cell.width * CGFloat(columns), height: cell.height * CGFloat(rows))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: canvas, format: format)

        return renderer.image { context in
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: canvas))
            drawCells(pixels: pixels,
                      width: width,
                      height: height,
                      bytesPerRow: bytesPerRow,
                      columns: columns,
                      rows: rows,
                      font: font,
                      cell: cell)
        }
    }

    private static func drawCells(pixels: UnsafePointer<UInt8>,
                                  width: Int,
                                  height: Int,
                                  bytesPerRow: Int,
                                  columns: Int,
                                  rows: Int,
                                  font: UIFont,
                                  cell: CGSize) {
        let lastIndex = ramp.count - 1
        for row in 0..<rows {
            let sampleY = min(height - 1, (row * height + height / 2) / rows)
            for column in 0..<columns {
                let sampleX = min(width - 1, (column * width + width / 2) / columns)
                let offset = sampleY * bytesPerRow + sampleX * 4
                let blue = Int(pixels[offset])
                let green = Int(pixels[offset + 1])
                let red = Int(pixels[offset + 2])
                let luminance = (54 * red + 183 * green + 18 * blue) / 255
                let index = min(lastIndex, luminance * lastIndex / 255)
                guard index > 0 else { continue }
                let character = String(ramp[index]) as NSString
                let origin = CGPoint(x: cell.width * CGFloat(column), y: cell.height * CGFloat(row))
                character.draw(at: origin, withAttributes: [
                    .font: font,
                    .foregroundColor: UIColor(red: CGFloat(red) / 255,
                                              green: CGFloat(green) / 255,
                                              blue: CGFloat(blue) / 255,
                                              alpha: 1)
                ])
            }
        }
    }
}

struct SetkaLaunchSplashView_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        Group {
            SetkaLaunchSplashView(isFirstInstall: true)
                .previewDisplayName("First install")
            SetkaLaunchSplashView(isFirstInstall: false,
                                  userID: "@alice:setka-matrix.ru",
                                  now: previewDate(hour: 9))
                .previewDisplayName("Returning")
        }
    }

    static func previewDate(hour: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 15, hour: hour)) ?? .now
    }
}
