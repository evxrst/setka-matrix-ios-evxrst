//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

enum SetkaComposerRecordMode {
    case voice
    case video
}

struct SetkaVoiceMessageRecordingButton: View {
    @Environment(\.isEnabled) private var isEnabled

    let mode: VoiceMessageRecordingButtonMode
    let recordMode: SetkaComposerRecordMode
    let onToggleRecordMode: () -> Void
    let onStartVoiceRecording: () -> Void
    let onStopVoiceRecording: () -> Void
    let onStartVideoNote: () -> Void

    @State private var isPressing = false
    @State private var isLocked = false
    @State private var dragOffset: CGFloat = 0
    @State private var didStartFromPress = false
    @State private var holdTask: Task<Void, Never>?

    private let impactFeedbackGenerator = UIImpactFeedbackGenerator()
    private let lockThreshold: CGFloat = -56
    private let tapMovementThreshold: CGFloat = 12
    /// Short tap toggles mic ↔ video; hold past this starts recording.
    private let holdThreshold: TimeInterval = 0.2

    /// Keep the press gesture alive while the finger is down, even after recording mode activates.
    private var shouldShowStopButton: Bool {
        mode == .recording && (!isPressing || isLocked)
    }

    var body: some View {
        Group {
            if shouldShowStopButton {
                VoiceMessageRecordingButton(mode: .recording,
                                            startRecording: onStartVoiceRecording) {
                    isLocked = false
                    onStopVoiceRecording()
                }
            } else {
                idleButton
            }
        }
        .onChange(of: mode) { _, newMode in
            if newMode == .idle {
                resetPressState()
            }
        }
        .onDisappear {
            holdTask?.cancel()
            holdTask = nil
        }
    }

    private var idleButton: some View {
        ZStack {
            if isPressing, recordMode == .voice, didStartFromPress, !isLocked {
                lockHint
                    .offset(y: -54)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            Image(systemName: recordMode == .video ? "video.fill" : "mic.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(buttonForegroundColor)
                .scaledPadding(Compound.supportsGlass ? 10 : 6, relativeTo: .compound.headingLG)
                .scaleEffect(isPressing ? 1.12 : 1)
                .contentShape(Circle())
                .contentTransition(.symbolEffect(.replace))
                .gesture(pressDragGesture)
                .accessibilityLabel(recordMode == .video ? "Видеосообщение" : L10n.a11yVoiceMessageRecord)
                .accessibilityHint("Нажмите чтобы сменить режим. Удерживайте для записи.")
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.82), value: recordMode)
        .animation(.easeOut(duration: 0.15), value: isPressing)
    }

    private var buttonForegroundColor: Color {
        if !isEnabled {
            return .compound.iconDisabled
        }
        if isPressing, recordMode == .voice, didStartFromPress {
            return .compound.iconAccentTertiary
        }
        return .compound.iconSecondary
    }

    private var lockHint: some View {
        VStack(spacing: 4) {
            Image(systemName: "lock.fill")
                .font(.system(size: 14, weight: .semibold))
            Image(systemName: "chevron.up")
                .font(.system(size: 11, weight: .bold))
                .opacity(0.75)
        }
        .foregroundStyle(.compound.iconSecondary)
        .padding(8)
        .background(.compound.bgSubtleSecondary, in: Capsule())
        .opacity(dragOffset < lockThreshold / 2 ? 1 : 0.55)
        .scaleEffect(dragOffset < lockThreshold ? 1.08 : 1)
    }

    private var pressDragGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                guard isEnabled else { return }

                if !isPressing {
                    beginPress()
                }

                dragOffset = min(0, value.translation.height)

                if recordMode == .voice, didStartFromPress, !isLocked, dragOffset <= lockThreshold {
                    isLocked = true
                    impactFeedbackGenerator.impactOccurred(intensity: 0.9)
                }
            }
            .onEnded { value in
                let movement = hypot(value.translation.width, value.translation.height)
                let wasLocked = isLocked
                let startedRecording = didStartFromPress

                holdTask?.cancel()
                holdTask = nil
                isPressing = false
                dragOffset = 0
                didStartFromPress = false

                // Short tap → toggle voice ↔ video.
                if !startedRecording, movement < tapMovementThreshold {
                    impactFeedbackGenerator.impactOccurred()
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                        onToggleRecordMode()
                    }
                    return
                }

                if recordMode == .video {
                    // Hold already opened the composer, or a drag acts as start.
                    if !startedRecording, movement >= tapMovementThreshold {
                        impactFeedbackGenerator.impactOccurred()
                        onStartVideoNote()
                    }
                    return
                }

                // Voice mode
                if wasLocked {
                    // Hands-free locked recording; stop button stays visible.
                    return
                }

                if startedRecording {
                    onStopVoiceRecording()
                }
            }
    }

    private func beginPress() {
        isPressing = true
        isLocked = false
        didStartFromPress = false
        impactFeedbackGenerator.prepare()

        holdTask?.cancel()
        holdTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(holdThreshold))
            guard !Task.isCancelled, isPressing, !didStartFromPress else { return }

            didStartFromPress = true
            impactFeedbackGenerator.impactOccurred()

            switch recordMode {
            case .voice:
                onStartVoiceRecording()
            case .video:
                onStartVideoNote()
            }
        }
    }

    private func resetPressState() {
        holdTask?.cancel()
        holdTask = nil
        isLocked = false
        isPressing = false
        didStartFromPress = false
        dragOffset = 0
    }
}
