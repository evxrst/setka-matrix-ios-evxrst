//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import AVFoundation
import Compound
import SwiftUI

@MainActor
final class SetkaVideoNoteRecorder: NSObject, ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var isSessionReady = false
    @Published private(set) var recordedURL: URL?
    @Published private(set) var errorMessage: String?
    @Published private(set) var recordingProgress: Double = 0
    @Published private(set) var elapsedMillis = 0
    @Published private(set) var currentCameraPosition: AVCaptureDevice.Position = .front
    @Published private(set) var isProcessing = false
    @Published private(set) var isSwitchingCamera = false
    @Published var zoomFactor: CGFloat = 1

    let captureSession = AVCaptureSession()
    private var movieOutput: AVCaptureMovieFileOutput?
    private var videoDeviceInput: AVCaptureDeviceInput?
    private var audioDeviceInput: AVCaptureDeviceInput?
    /// Microphone locked at session start — keeps the same input when flipping cameras mid-record.
    private var lockedMicrophoneDevice: AVCaptureDevice?
    private var recordingTimerTask: Task<Void, Never>?
    private let maxDurationSeconds: Double = 60
    private var minZoomFactor: CGFloat = 1
    private var maxZoomFactor: CGFloat = 5

    /// Completed segments (camera flips mid-record produce multiple files).
    private var segments: [URL] = []
    /// Camera used for each completed segment (parallel to `segments`).
    private var segmentCameraPositions: [AVCaptureDevice.Position] = []
    /// Camera active when the current segment started.
    private var activeSegmentCameraPosition: AVCaptureDevice.Position = .front
    private var recordingStartedAt: Date?
    private var finishContinuation: CheckedContinuation<URL?, Never>?
    private var segmentStopContinuation: CheckedContinuation<URL?, Never>?
    private var pendingCameraPosition: AVCaptureDevice.Position?
    private var isTornDown = false
    private var audioInterruptionObserver: NSObjectProtocol?

    func prepare() async {
        isTornDown = false
        if isSessionReady {
            return
        }

        // Let AVCaptureSession own the shared audio session. Manual `.playAndRecord`
        // reconfiguration races FigAudioSession (err=-19224) and yields video-only files.
        captureSession.automaticallyConfiguresApplicationAudioSession = true
        captureSession.usesApplicationAudioSession = true

        if captureSession.inputs.isEmpty || audioDeviceInput == nil {
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                break
            case .notDetermined:
                guard await AVCaptureDevice.requestAccess(for: .video) else {
                    errorMessage = "Нет доступа к камере"
                    return
                }
            default:
                errorMessage = "Нет доступа к камере"
                return
            }

            switch AVCaptureDevice.authorizationStatus(for: .audio) {
            case .authorized:
                break
            case .notDetermined:
                guard await AVCaptureDevice.requestAccess(for: .audio) else {
                    errorMessage = "Нет доступа к микрофону"
                    return
                }
            default:
                errorMessage = "Нет доступа к микрофону"
                return
            }

            do {
                try configureSession(position: currentCameraPosition)
            } catch {
                errorMessage = error.localizedDescription
                return
            }
        }

        if !captureSession.isRunning {
            await withCheckedContinuation { continuation in
                Task.detached(priority: .userInitiated) { [captureSession] in
                    captureSession.startRunning()
                    continuation.resume()
                }
            }
        }

        // Do not call AVAudioSession.setPreferredInput here — it races FigAudioSession
        // while AVCaptureSession owns the shared session and yields silent MP4s.
        ensureAudioConnectionEnabled(reassertInput: audioDeviceInput == nil || movieOutput?.connection(with: .audio) == nil)

        // Audio route finishes configuring asynchronously after startRunning.
        // Prefer waiting until the connection is active (receiving samples), not only enabled.
        for attempt in 1...8 {
            if let audioConnection = movieOutput?.connection(with: .audio),
               audioConnection.isEnabled,
               audioConnection.isActive {
                MXLog.info("Video note audio ready attempt=\(attempt) active=true enabled=true")
                break
            }
            try? await Task.sleep(for: .milliseconds(150))
            ensureAudioConnectionEnabled(reassertInput: attempt == 4 || attempt == 8)
        }

        if audioDeviceInput == nil {
            errorMessage = "Микрофон недоступен"
            isSessionReady = false
            return
        }

        guard let audioConnection = movieOutput?.connection(with: .audio) else {
            MXLog.error("Video note recorder: movie output has no audio connection after prepare")
            errorMessage = "Не удалось подключить микрофон к записи. Закройте другие приложения со звуком и попробуйте снова."
            isSessionReady = false
            return
        }
        audioConnection.isEnabled = true
        MXLog.info("Video note audio connection active=\(audioConnection.isActive) enabled=\(audioConnection.isEnabled)")

        isSessionReady = captureSession.isRunning && movieOutput != nil
        if !isSessionReady {
            errorMessage = "Не удалось запустить камеру"
        }
        MXLog.info("Video note recorder prepared: running=\(captureSession.isRunning) hasAudioInput=\(audioDeviceInput != nil) audioActive=\(audioConnection.isActive) audioEnabled=\(audioConnection.isEnabled)")
    }

    func startRecording() {
        guard isSessionReady,
              let movieOutput,
              !movieOutput.isRecording,
              captureSession.isRunning else {
            errorMessage = "Камера ещё не готова"
            return
        }

        ensureAudioConnectionEnabled(reassertInput: movieOutput.connection(with: .audio) == nil)

        guard let audioConnection = movieOutput.connection(with: .audio) else {
            errorMessage = "Микрофон не подключён к записи. Закройте воспроизведение и попробуйте снова."
            return
        }
        audioConnection.isEnabled = true
        MXLog.info("Video note startRecording active=\(audioConnection.isActive) enabled=\(audioConnection.isEnabled)")

        segments.removeAll()
        segmentCameraPositions.removeAll()
        recordedURL = nil
        recordingProgress = 0
        elapsedMillis = 0
        errorMessage = nil
        recordingStartedAt = Date()
        installAudioInterruptionObserver()
        startNewSegment()
        isRecording = true
        startProgressTimer()
    }

    /// Stops recording, merges segments, crops to 1:1, returns final URL.
    func stopAndExportSquare() async -> URL? {
        isProcessing = true
        defer { isProcessing = false }

        if isRecording || movieOutput?.isRecording == true {
            let lastSegment = await withCheckedContinuation { (continuation: CheckedContinuation<URL?, Never>) in
                finishContinuation = continuation
                movieOutput?.stopRecording()
            }
            if let lastSegment {
                segments.append(lastSegment)
                segmentCameraPositions.append(activeSegmentCameraPosition)
            }
            isRecording = false
            recordingTimerTask?.cancel()
            recordingTimerTask = nil
        } else if let recordedURL, segments.isEmpty {
            segments = [recordedURL]
        } else if let recordedURL, segments.last != recordedURL {
            segments.append(recordedURL)
        }

        guard !segments.isEmpty else { return nil }

        let merged = await mergeSegments(segments) ?? segments.last
        guard let merged else { return nil }

        guard await Self.assetContainsAudioTrack(at: merged) else {
            MXLog.error("Video note segment has no audio track after recording (\(segments.count) segment(s)) — sending video-only fallback")
            recordedURL = merged
            if let exported = await exportSquareVideo(from: merged) {
                return exported
            }
            return merged
        }

        recordedURL = merged
        guard let exported = await exportSquareVideo(from: merged) else { return merged }
        if await Self.assetContainsAudioTrack(at: exported) {
            return exported
        }
        MXLog.warning("Square export dropped audio track — sending original recording")
        return merged
    }

    private func installAudioInterruptionObserver() {
        removeAudioInterruptionObserver()
        audioInterruptionObserver = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification,
                                                                           object: AVAudioSession.sharedInstance(),
                                                                           queue: .main) { [weak self] notification in
            Task { @MainActor in
                self?.handleAudioSessionInterruption(notification)
            }
        }
    }

    private func removeAudioInterruptionObserver() {
        if let audioInterruptionObserver {
            NotificationCenter.default.removeObserver(audioInterruptionObserver)
            self.audioInterruptionObserver = nil
        }
    }

    private func handleAudioSessionInterruption(_ notification: Notification) {
        guard let typeValue = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
            return
        }

        switch type {
        case .began:
            MXLog.warning("Audio session interrupted during video note capture")
        case .ended:
            guard isRecording || isSessionReady else { return }
            // Do not touch AVAudioSession preferred input — capture owns the session.
            movieOutput?.connection(with: .audio)?.isEnabled = true
        @unknown default:
            break
        }
    }

    func switchCamera() {
        guard !isProcessing else { return }

        if isRecording, !isSwitchingCamera {
            Task { await switchCameraDuringRecording() }
            return
        }

        guard !isRecording else { return }
        applyCameraSwitch(to: currentCameraPosition == .front ? AVCaptureDevice.Position.back : .front)
    }

    func setZoom(_ factor: CGFloat) {
        guard let device = videoDeviceInput?.device else { return }
        let clamped = min(max(factor, minZoomFactor), maxZoomFactor)
        do {
            try device.lockForConfiguration()
            device.videoZoomFactor = clamped
            device.unlockForConfiguration()
            zoomFactor = clamped
        } catch {
            // Ignore transient zoom failures.
        }
    }

    func stopRecording() {
        recordingTimerTask?.cancel()
        recordingTimerTask = nil
        movieOutput?.stopRecording()
    }

    func reportError(_ message: String) {
        errorMessage = message
    }

    /// Safe shutdown: wait for any in-flight file finalize, then stop the session before mutating inputs.
    func teardown() async {
        guard !isTornDown else { return }
        isTornDown = true

        recordingTimerTask?.cancel()
        recordingTimerTask = nil
        isRecording = false
        isProcessing = false
        isSwitchingCamera = false

        if movieOutput?.isRecording == true {
            if finishContinuation == nil, segmentStopContinuation == nil {
                _ = await withCheckedContinuation { (continuation: CheckedContinuation<URL?, Never>) in
                    finishContinuation = continuation
                    movieOutput?.stopRecording()
                }
            } else {
                // Another path is already stopping — wait for the file callback to finish.
                for _ in 0..<60 {
                    guard movieOutput?.isRecording == true else { break }
                    try? await Task.sleep(for: .milliseconds(50))
                }
            }
        }

        // Unblock any abandoned waiters before tearing down the session.
        if let finishContinuation {
            self.finishContinuation = nil
            finishContinuation.resume(returning: nil)
        }
        if let segmentStopContinuation {
            self.segmentStopContinuation = nil
            segmentStopContinuation.resume(returning: nil)
        }

        await stopCaptureSessionFully()
        removeAudioInterruptionObserver()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Legacy sync entry used by older call sites — prefer ``teardown()``.
    func stopSession() {
        Task { await teardown() }
    }

    private func stopCaptureSessionFully() async {
        let session = captureSession
        if session.isRunning {
            await withCheckedContinuation { continuation in
                Task.detached(priority: .userInitiated) {
                    session.stopRunning()
                    continuation.resume()
                }
            }
        }

        session.beginConfiguration()
        for input in session.inputs {
            session.removeInput(input)
        }
        for output in session.outputs {
            session.removeOutput(output)
        }
        session.commitConfiguration()

        movieOutput = nil
        videoDeviceInput = nil
        audioDeviceInput = nil
        lockedMicrophoneDevice = nil
        isSessionReady = false
    }

    private static func assetContainsAudioTrack(at url: URL) async -> Bool {
        // Longer takes can finish writing slightly after the stop callback — retry briefly.
        for attempt in 0..<5 {
            let asset = AVURLAsset(url: url)
            do {
                _ = try await asset.load(.duration)
                let tracks = try await asset.loadTracks(withMediaType: .audio)
                if let track = tracks.first {
                    let duration = try await track.load(.timeRange).duration.seconds
                    if duration > 0.05 {
                        return true
                    }
                    MXLog.warning("Video note audio track empty on attempt \(attempt + 1)")
                } else {
                    MXLog.warning("Video note missing audio track on attempt \(attempt + 1)")
                }
            } catch {
                MXLog.warning("Video note audio probe failed on attempt \(attempt + 1): \(error)")
            }
            try? await Task.sleep(for: .milliseconds(120))
        }
        return false
    }

    // MARK: - Camera switch

    private func switchCameraDuringRecording() async {
        guard isRecording, !isSwitchingCamera, movieOutput?.isRecording == true else { return }
        isSwitchingCamera = true
        let next: AVCaptureDevice.Position = currentCameraPosition == .front
            ? AVCaptureDevice.Position.back
            : AVCaptureDevice.Position.front
        pendingCameraPosition = next

        let segmentURL = await withCheckedContinuation { (continuation: CheckedContinuation<URL?, Never>) in
            segmentStopContinuation = continuation
            movieOutput?.stopRecording()
        }

        if let segmentURL {
            segments.append(segmentURL)
            segmentCameraPositions.append(activeSegmentCameraPosition)
        }

        lockCaptureAudioSession()
        applyCameraSwitch(to: next)
        // The audio connection can lag the video input. Wait for it instead of
        // tearing the microphone out and writing a silent segment.
        for _ in 0..<8 {
            if movieOutput?.connection(with: .audio) != nil {
                break
            }
            ensureAudioConnectionEnabled(reassertInput: audioDeviceInput == nil)
            try? await Task.sleep(for: .milliseconds(40))
        }
        movieOutput?.connection(with: .audio)?.isEnabled = true

        if isRecording {
            startNewSegment()
        }

        isSwitchingCamera = false
        pendingCameraPosition = nil
    }

    private func applyCameraSwitch(to position: AVCaptureDevice.Position) {
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position) else {
            errorMessage = "Камера недоступна"
            return
        }

        do {
            let newVideoInput = try AVCaptureDeviceInput(device: camera)
            captureSession.beginConfiguration()
            if let videoDeviceInput {
                captureSession.removeInput(videoDeviceInput)
            }
            guard captureSession.canAddInput(newVideoInput) else {
                captureSession.commitConfiguration()
                errorMessage = "Не удалось переключить камеру"
                return
            }
            captureSession.addInput(newVideoInput)
            videoDeviceInput = newVideoInput
            // Do not change activeFormat after the mic is attached — that drops the audio track.
            // Re-assert microphone input — switching video can drop the audio connection.
            reassertAudioInputLocked()
            captureSession.commitConfiguration()

            currentCameraPosition = position
            minZoomFactor = camera.minAvailableVideoZoomFactor
            maxZoomFactor = min(camera.maxAvailableVideoZoomFactor, 8)
            zoomFactor = minZoomFactor
            setZoom(minZoomFactor)
            movieOutput?.connection(with: .audio)?.isEnabled = true
            applyUnmirroredVideoConnection()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Must be called inside `beginConfiguration` / `commitConfiguration`.
    /// Leaves a live microphone attached. Removing and re-adding it on a camera flip
    /// is what produced silent video notes.
    private func reassertAudioInputLocked() {
        if let audioDeviceInput, captureSession.inputs.contains(where: { $0 === audioDeviceInput }) {
            return
        }
        guard let microphone = lockedMicrophoneDevice ?? preferredMicrophoneDevice() else { return }
        lockedMicrophoneDevice = microphone
        do {
            let audioInput = try AVCaptureDeviceInput(device: microphone)
            if captureSession.canAddInput(audioInput) {
                captureSession.addInput(audioInput)
                audioDeviceInput = audioInput
            }
        } catch {
            MXLog.error("Failed to attach audio input: \(error)")
        }
    }

    /// Pins the session to the built-in mic so a camera flip cannot swap the input route.
    private func lockCaptureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord,
                                    mode: .videoRecording,
                                    options: [.defaultToSpeaker, .allowBluetoothHFP])
            if let builtIn = session.availableInputs?.first(where: { $0.portType == .builtInMic }) {
                try session.setPreferredInput(builtIn)
            }
            try session.setActive(true)
        } catch {
            MXLog.error("Video note audio session lock failed: \(error)")
        }
    }

    private func ensureAudioConnectionEnabled(reassertInput: Bool = false) {
        guard let movieOutput else { return }
        if reassertInput {
            captureSession.beginConfiguration()
            reassertAudioInputLocked()
            captureSession.commitConfiguration()
        }

        if let audioConnection = movieOutput.connection(with: .audio) {
            audioConnection.isEnabled = true
        }
    }

    // MARK: - Session

    private func configureSession(position: AVCaptureDevice.Position) throws {
        lockCaptureAudioSession()
        // Keep our category. Letting the session reconfigure swaps the mic when the camera changes.
        captureSession.automaticallyConfiguresApplicationAudioSession = false
        captureSession.usesApplicationAudioSession = true
        captureSession.beginConfiguration()
        defer { captureSession.commitConfiguration() }

        // Prefer a stable 720p preset — `.inputPriority` + 60fps drops the mic on longer takes.
        if captureSession.canSetSessionPreset(.hd1280x720) {
            captureSession.sessionPreset = .hd1280x720
        } else {
            captureSession.sessionPreset = .vga640x480
        }

        for input in captureSession.inputs {
            captureSession.removeInput(input)
        }
        for output in captureSession.outputs {
            captureSession.removeOutput(output)
        }
        videoDeviceInput = nil
        audioDeviceInput = nil
        movieOutput = nil

        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position) else {
            throw NSError(domain: "SetkaVideoNote", code: 1, userInfo: [NSLocalizedDescriptionKey: "Камера недоступна"])
        }

        let videoInput = try AVCaptureDeviceInput(device: camera)
        guard captureSession.canAddInput(videoInput) else {
            throw NSError(domain: "SetkaVideoNote", code: 2, userInfo: [NSLocalizedDescriptionKey: "Не удалось подключить камеру"])
        }
        captureSession.addInput(videoInput)
        videoDeviceInput = videoInput

        // Do not call lockForConfiguration/activeFormat here — overriding the preset after
        // (or while) attaching audio produces silent MP4s (FigAudioSession -19224).

        if let microphone = lockedMicrophoneDevice ?? preferredMicrophoneDevice() {
            lockedMicrophoneDevice = microphone
            let audioInput = try AVCaptureDeviceInput(device: microphone)
            if captureSession.canAddInput(audioInput) {
                captureSession.addInput(audioInput)
                audioDeviceInput = audioInput
            } else if captureSession.canSetSessionPreset(.vga640x480) {
                captureSession.sessionPreset = .vga640x480
                if captureSession.canAddInput(audioInput) {
                    captureSession.addInput(audioInput)
                    audioDeviceInput = audioInput
                }
            }
        }

        if audioDeviceInput == nil {
            MXLog.error("Video note recorder: failed to attach microphone input")
        }

        let output = AVCaptureMovieFileOutput()
        // Fragmented files drop the audio track on long takes. One fragment keeps the mic stream.
        output.movieFragmentInterval = .invalid
        // Keep hardware max slightly above our UI timer so the clean stop wins.
        output.maxRecordedDuration = CMTime(seconds: maxDurationSeconds + 1.5, preferredTimescale: 600)
        guard captureSession.canAddOutput(output) else {
            throw NSError(domain: "SetkaVideoNote", code: 3, userInfo: [NSLocalizedDescriptionKey: "Не удалось настроить запись"])
        }
        captureSession.addOutput(output)
        movieOutput = output
        output.connection(with: .audio)?.isEnabled = true
    }

    /// Front camera frames are mirrored unless this is forced off. Preview uses the same setting.
    private func applyUnmirroredVideoConnection() {
        guard let connection = movieOutput?.connection(with: .video), connection.isVideoMirroringSupported else { return }
        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = false
    }

    /// Prefer the built-in bottom mic used with the front camera (stable across camera flips).
    private func preferredMicrophoneDevice() -> AVCaptureDevice? {
        if let builtInMic = AVCaptureDevice.default(.builtInMicrophone, for: .audio, position: .unspecified) {
            return builtInMic
        }
        return AVCaptureDevice.default(for: .audio)
    }

    private func startNewSegment() {
        guard let movieOutput, !movieOutput.isRecording else { return }

        guard audioDeviceInput != nil else {
            errorMessage = "Микрофон недоступен"
            return
        }

        activeSegmentCameraPosition = currentCameraPosition
        lockCaptureAudioSession()
        ensureAudioConnectionEnabled(reassertInput: audioDeviceInput == nil)
        movieOutput.connection(with: .audio)?.isEnabled = true

        let filename = "video-note-\(Int(Date().timeIntervalSince1970))-\(segments.count).mp4"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        try? FileManager.default.removeItem(at: url)

        if let connection = movieOutput.connection(with: .video), connection.isVideoOrientationSupported {
            connection.videoOrientation = .portrait
        }
        applyUnmirroredVideoConnection()
        movieOutput.connection(with: .audio)?.isEnabled = true

        movieOutput.startRecording(to: url, recordingDelegate: self)
    }

    private func startProgressTimer() {
        recordingTimerTask?.cancel()
        recordingTimerTask = Task { @MainActor in
            while !Task.isCancelled, isRecording {
                let startedAt = recordingStartedAt ?? Date()
                let elapsed = Date().timeIntervalSince(startedAt)
                elapsedMillis = Int(elapsed * 1000)
                recordingProgress = min(1, elapsed / maxDurationSeconds)
                if elapsed >= maxDurationSeconds {
                    stopRecording()
                    break
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    // MARK: - Export

    private func mergeSegments(_ urls: [URL]) async -> URL? {
        guard urls.count > 1 else { return urls.first }

        let composition = AVMutableComposition()
        guard let compositionVideoTrack = composition.addMutableTrack(withMediaType: .video,
                                                                      preferredTrackID: kCMPersistentTrackID_Invalid) else {
            return urls.last
        }
        let compositionAudioTrack = composition.addMutableTrack(withMediaType: .audio,
                                                                preferredTrackID: kCMPersistentTrackID_Invalid)

        var cursor: CMTime = .zero
        for url in urls {
            let asset = AVURLAsset(url: url)
            do {
                let duration = try await asset.load(.duration)
                if let videoTrack = try await asset.loadTracks(withMediaType: .video).first {
                    try compositionVideoTrack.insertTimeRange(CMTimeRange(start: .zero, duration: duration),
                                                              of: videoTrack,
                                                              at: cursor)
                    let transform = try await videoTrack.load(.preferredTransform)
                    compositionVideoTrack.preferredTransform = transform
                }
                if let audioTrack = try await asset.loadTracks(withMediaType: .audio).first,
                   let compositionAudioTrack {
                    try compositionAudioTrack.insertTimeRange(CMTimeRange(start: .zero, duration: duration),
                                                              of: audioTrack,
                                                              at: cursor)
                }
                cursor = CMTimeAdd(cursor, duration)
            } catch {
                MXLog.error("Failed to merge video note segment: \(error)")
            }
        }

        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("video-note-merged-\(Int(Date().timeIntervalSince1970)).mp4")
        try? FileManager.default.removeItem(at: outputURL)

        guard let exportSession = AVAssetExportSession(asset: composition,
                                                       presetName: AVAssetExportPresetHighestQuality) else {
            return urls.last
        }
        exportSession.outputURL = outputURL
        exportSession.outputFileType = .mp4
        await exportSession.export()
        return exportSession.status == .completed ? outputURL : urls.last
    }

    private func exportSquareVideo(from url: URL) async -> URL? {
        do {
            let asset = AVURLAsset(url: url)
            guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
                return url
            }

            let naturalSize = try await videoTrack.load(.naturalSize)
            let preferredTransform = try await videoTrack.load(.preferredTransform)
            let duration = try await asset.load(.duration)

            let transformedRect = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
            let width = abs(transformedRect.width)
            let height = abs(transformedRect.height)
            let side = min(width, height)
            guard side > 1 else { return url }

            let tx = -transformedRect.origin.x - (width - side) / 2
            let ty = -transformedRect.origin.y - (height - side) / 2
            let finalTransform = preferredTransform.concatenating(CGAffineTransform(translationX: tx, y: ty))

            let composition = AVMutableComposition()
            guard let compositionVideoTrack = composition.addMutableTrack(withMediaType: .video,
                                                                          preferredTrackID: kCMPersistentTrackID_Invalid) else {
                return url
            }
            try compositionVideoTrack.insertTimeRange(CMTimeRange(start: .zero, duration: duration),
                                                      of: videoTrack,
                                                      at: .zero)

            if let audioTrack = try await asset.loadTracks(withMediaType: .audio).first,
               let compositionAudioTrack = composition.addMutableTrack(withMediaType: .audio,
                                                                       preferredTrackID: kCMPersistentTrackID_Invalid) {
                do {
                    try compositionAudioTrack.insertTimeRange(CMTimeRange(start: .zero, duration: duration),
                                                              of: audioTrack,
                                                              at: .zero)
                } catch {
                    MXLog.error("Failed to copy audio into square export: \(error)")
                }
            }

            let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: compositionVideoTrack)
            layerInstruction.setTransform(finalTransform, at: .zero)

            let instruction = AVMutableVideoCompositionInstruction()
            instruction.timeRange = CMTimeRange(start: .zero, duration: duration)
            instruction.layerInstructions = [layerInstruction]

            let videoComposition = AVMutableVideoComposition()
            videoComposition.instructions = [instruction]
            videoComposition.renderSize = CGSize(width: side, height: side)
            videoComposition.frameDuration = CMTime(value: 1, timescale: 30)

            let outputURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("video-note-square-\(Int(Date().timeIntervalSince1970)).mp4")
            try? FileManager.default.removeItem(at: outputURL)

            guard let exportSession = AVAssetExportSession(asset: composition,
                                                           presetName: AVAssetExportPresetHighestQuality) else {
                return url
            }
            exportSession.outputURL = outputURL
            exportSession.outputFileType = .mp4
            exportSession.videoComposition = videoComposition
            exportSession.shouldOptimizeForNetworkUse = true
            await exportSession.export()

            if exportSession.status == .completed {
                return outputURL
            }
            MXLog.error("Square video export failed: \(String(describing: exportSession.error))")
            return url
        } catch {
            MXLog.error("Square video export failed: \(error)")
            return url
        }
    }
}

extension SetkaVideoNoteRecorder: AVCaptureFileOutputRecordingDelegate {
    nonisolated func fileOutput(_ output: AVCaptureFileOutput,
                                didFinishRecordingTo outputFileURL: URL,
                                from connections: [AVCaptureConnection],
                                error: Error?) {
        Task { @MainActor in
            if let error, !Self.isUsableRecording(fileURL: outputFileURL, error: error) {
                errorMessage = error.localizedDescription
                if let segmentStopContinuation {
                    self.segmentStopContinuation = nil
                    segmentStopContinuation.resume(returning: nil)
                }
                if let finishContinuation {
                    self.finishContinuation = nil
                    finishContinuation.resume(returning: nil)
                }
                return
            }

            if let error {
                MXLog.warning("Video note finished with recoverable error: \(error.localizedDescription)")
            }

            if let segmentStopContinuation {
                self.segmentStopContinuation = nil
                segmentStopContinuation.resume(returning: outputFileURL)
                return
            }

            if let finishContinuation {
                self.finishContinuation = nil
                finishContinuation.resume(returning: outputFileURL)
                return
            }

            // Max-duration stop without an awaiter — keep last file for auto-send.
            recordedURL = outputFileURL
            segments.append(outputFileURL)
            segmentCameraPositions.append(activeSegmentCameraPosition)
            isRecording = false
            recordingTimerTask?.cancel()
            recordingTimerTask = nil
            recordingProgress = 1
        }
    }

    /// AVFoundation often reports an error on long/max-duration stops even when the file is valid.
    private static func isUsableRecording(fileURL: URL, error: Error) -> Bool {
        let nsError = error as NSError
        if let finished = nsError.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool {
            return finished
        }
        if nsError.domain == AVFoundationErrorDomain,
           nsError.code == AVError.maximumDurationReached.rawValue {
            return FileManager.default.fileExists(atPath: fileURL.path)
        }
        return false
    }
}

struct SetkaCameraPreviewView: UIViewRepresentable {
    let session: AVCaptureSession
    var mirror = true

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {
        if let connection = uiView.previewLayer.connection,
           connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = mirror
        }
    }

    final class PreviewView: UIView {
        override static var layerClass: AnyClass {
            AVCaptureVideoPreviewLayer.self
        }

        var previewLayer: AVCaptureVideoPreviewLayer {
            // layerClass guarantees AVCaptureVideoPreviewLayer.
            layer as! AVCaptureVideoPreviewLayer // swiftlint:disable:this force_cast
        }
    }
}

struct SetkaVideoNoteComposerView: View {
    var autoStartRecording = true
    let onSend: (URL) -> Void
    let onCancel: () -> Void

    @StateObject private var recorder = SetkaVideoNoteRecorder()
    @State private var pinchStartZoom: CGFloat = 1
    @State private var isPinching = false
    @State private var didAutoStart = false
    @State private var isSending = false

    private let minimumCircleSize: CGFloat = 120
    private let maximumCircleSize: CGFloat = 300

    var body: some View {
        GeometryReader { geometry in
            let circleSize = resolvedCircleSize(in: geometry.size)

            ZStack {
                backgroundLayer(circleSize: circleSize)

                VStack(spacing: 0) {
                    Spacer(minLength: 24)

                    cameraCircle
                        .frame(width: circleSize, height: circleSize)

                    Spacer(minLength: 24)

                    footerControls
                        .padding(.horizontal, 16)
                        .padding(.bottom, 28)
                }

                if let error = recorder.errorMessage {
                    Text(error)
                        .font(.compound.bodySM)
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.black.opacity(0.55), in: Capsule())
                        .padding(.bottom, 120)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
        }
        .statusBarHidden(true)
        .presentationBackground {
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Color.black.opacity(0.38)
            }
            .ignoresSafeArea()
        }
        .task {
            await recorder.prepare()
            guard autoStartRecording, !didAutoStart else { return }
            guard recorder.isSessionReady else { return }
            didAutoStart = true
            try? await Task.sleep(for: .milliseconds(400))
            recorder.startRecording()
        }
        .onChange(of: recorder.isRecording) { wasRecording, isRecording in
            guard wasRecording, !isRecording, !isSending, !recorder.isSwitchingCamera else { return }
            guard recorder.recordingProgress >= 0.99 || recorder.recordedURL != nil else { return }
            // Max-duration stop: export 1:1 and send immediately.
            guard recorder.recordingProgress >= 0.99 else { return }
            Task { await sendVideoNote() }
        }
        .onDisappear {
            Task { await recorder.teardown() }
        }
    }

    private func resolvedCircleSize(in size: CGSize) -> CGFloat {
        guard size.width.isFinite, size.height.isFinite else {
            return minimumCircleSize
        }
        let shortestSide = max(0, min(size.width, size.height))
        return min(max(shortestSide - 72, minimumCircleSize), maximumCircleSize)
    }

    private func backgroundLayer(circleSize: CGFloat) -> some View {
        ZStack {
            Color.clear
                .ignoresSafeArea()

            RadialGradient(colors: [.clear, .black.opacity(0.5)],
                           center: .center,
                           startRadius: circleSize * 0.35,
                           endRadius: circleSize * 1.15)
                .ignoresSafeArea()
        }
    }

    private var cameraCircle: some View {
        ZStack {
            SetkaCameraPreviewView(session: recorder.captureSession,
                                   mirror: false)
                .overlay {
                    if !recorder.isSessionReady || isSending || recorder.isProcessing || recorder.isSwitchingCamera {
                        ProgressView()
                            .tint(.white)
                    }
                }

            Circle()
                .stroke(Color.white.opacity(0.28), lineWidth: 6)
                .padding(-10)

            if recorder.isRecording {
                Circle()
                    .trim(from: 0, to: recorder.recordingProgress)
                    .stroke(Color.compound.iconAccentPrimary,
                            style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(-10)
            }
        }
        .clipShape(Circle())
        .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
        .contentShape(Circle())
        .gesture(pinchZoomGesture)
        .onTapGesture(count: 2) {
            guard !isSending, !recorder.isProcessing else { return }
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                recorder.switchCamera()
            }
        }
    }

    private var pinchZoomGesture: some Gesture {
        MagnificationGesture()
            .onChanged { scale in
                guard !isSending else { return }
                if !isPinching {
                    isPinching = true
                    pinchStartZoom = recorder.zoomFactor
                }
                recorder.setZoom(pinchStartZoom * scale)
            }
            .onEnded { _ in
                isPinching = false
                pinchStartZoom = recorder.zoomFactor
            }
    }

    /// Android-like footer: flip + close | timer | send.
    private var footerControls: some View {
        HStack(alignment: .center, spacing: 0) {
            VStack(spacing: 6) {
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                        recorder.switchCamera()
                    }
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath.camera.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .frame(width: 44, height: 44)
                }
                .disabled(isSending || recorder.isProcessing || recorder.isSwitchingCamera)
                .opacity(recorder.isSwitchingCamera ? 0.45 : 1)

                Button {
                    Task {
                        await recorder.teardown()
                        onCancel()
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white.opacity(0.9))
                        .frame(width: 44, height: 44)
                }
                .disabled(isSending)
            }
            .frame(width: 56)

            Spacer(minLength: 8)

            Text(timerText)
                .font(.compound.bodyLG)
                .foregroundStyle(.white.opacity(0.85))
                .monospacedDigit()

            Spacer(minLength: 8)

            Button {
                Task { await sendVideoNote() }
            } label: {
                Image(systemName: "paperplane.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.compound.iconAccentPrimary)
                    .frame(width: 52, height: 52)
                    .background(.white.opacity(0.14), in: Circle())
            }
            .disabled(!recorder.isRecording || isSending || recorder.isSwitchingCamera)
            .opacity(recorder.isRecording && !isSending ? 1 : 0.45)
            .frame(width: 56)
            .accessibilityLabel("Отправить кружок")
        }
    }

    private var timerText: String {
        let totalSeconds = max(0, recorder.elapsedMillis / 1000)
        return String(format: "%02d:%02d", totalSeconds / 60, totalSeconds % 60)
    }

    private func sendVideoNote() async {
        guard !isSending else { return }
        isSending = true
        if let url = await recorder.stopAndExportSquare() {
            await recorder.teardown()
            onSend(url)
        } else {
            isSending = false
            if recorder.errorMessage == nil {
                recorder.reportError("Не удалось сохранить кружок")
            }
        }
    }
}
