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

/// “Сетка” plus a looping transparent plus mark instead of the word “Плюс”.
struct SetkaPlusWordmark: View {
    enum Style {
        case navigation
        case promo
    }

    var style: Style = .navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .center, spacing: style == .promo ? 6 : 3) {
            Text("Сетка")
                .font(style == .promo ? .compound.headingMDBold : .compound.bodyLGSemibold)
                .foregroundStyle(Color.compound.textPrimary)
            SetkaPlusLoopMark(isPaused: reduceMotion)
                .frame(width: plusHeight, height: plusHeight)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Сетка Плюс")
    }

    private var plusHeight: CGFloat {
        style == .promo ? 36 : 26
    }
}

private struct SetkaPlusLoopMark: UIViewRepresentable {
    var isPaused: Bool

    func makeUIView(context: Context) -> SetkaPlusMarkPlayerView {
        let view = SetkaPlusMarkPlayerView()
        view.setContentHuggingPriority(.required, for: .horizontal)
        view.setContentHuggingPriority(.required, for: .vertical)
        view.setContentCompressionResistancePriority(.required, for: .horizontal)
        view.setContentCompressionResistancePriority(.required, for: .vertical)
        view.setPaused(isPaused)
        return view
    }

    func updateUIView(_ uiView: SetkaPlusMarkPlayerView, context: Context) {
        uiView.setPaused(isPaused)
    }

    static func dismantleUIView(_ uiView: SetkaPlusMarkPlayerView, coordinator: ()) {
        uiView.stop()
    }
}

final class SetkaPlusMarkPlayerView: UIView {
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var isPaused = false

    override class var layerClass: AnyClass {
        AVPlayerLayer.self
    }

    private var playerLayer: AVPlayerLayer {
        layer as? AVPlayerLayer ?? AVPlayerLayer()
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        playerLayer.videoGravity = .resizeAspect
        playerLayer.backgroundColor = UIColor.clear.cgColor
        playerLayer.isOpaque = false
        playerLayer.pixelBufferAttributes = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
        ]
        configurePlayerIfNeeded()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            player?.pause()
        } else if !isPaused {
            player?.play()
        }
    }

    func setPaused(_ paused: Bool) {
        isPaused = paused
        if paused {
            player?.pause()
            player?.seek(to: .zero)
        } else if window != nil {
            player?.play()
        }
    }

    func stop() {
        player?.pause()
        playerLayer.player = nil
        looper = nil
        player = nil
    }

    private func configurePlayerIfNeeded() {
        guard player == nil, let url = Self.markURL else { return }
        let queuePlayer = AVQueuePlayer()
        queuePlayer.isMuted = true
        queuePlayer.actionAtItemEnd = .none
        queuePlayer.automaticallyWaitsToMinimizeStalling = false
        queuePlayer.preventsDisplaySleepDuringVideoPlayback = false
        looper = AVPlayerLooper(player: queuePlayer, templateItem: AVPlayerItem(url: url))
        playerLayer.player = queuePlayer
        player = queuePlayer
        if window != nil, !isPaused {
            queuePlayer.play()
        }
    }

    private static var markURL: URL? {
        Bundle.main.url(forResource: "setka_plus_mark", withExtension: "mov", subdirectory: "Animations")
            ?? Bundle.main.url(forResource: "setka_plus_mark", withExtension: "mov")
    }
}
