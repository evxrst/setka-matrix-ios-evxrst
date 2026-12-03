//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import LiveKit
import SwiftUI

struct SetkaNativeCallView: View {
    @ObservedObject var session: SetkaNativeCallSession
    let roomAvatar: RoomAvatar
    let mediaProvider: MediaProviderProtocol?
    let onDismiss: () -> Void

    @Environment(\.setkaCustomization) private var setkaCustomization
    @State private var minimized = false
    @State private var pulse = false

    var body: some View {
        Group {
            if minimized {
                minimizedCall
            } else {
                expandedCall
            }
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            updateProximity()
            SetkaCallRuntime.setActive(true)
            session.start()
            withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            UIDevice.current.isProximityMonitoringEnabled = false
            SetkaCallRuntime.setActive(false)
            if session.status != .ended {
                session.leave()
            }
        }
        .onChange(of: session.speakerOn) { _, _ in updateProximity() }
        .onChange(of: session.cameraOn) { _, _ in updateProximity() }
        .onChange(of: minimized) { _, _ in updateProximity() }
        .onChange(of: session.status) { _, status in
            if status == .ended { onDismiss() }
        }
    }

    private var expandedCall: some View {
        ZStack {
            callBackground.ignoresSafeArea()
            VStack(spacing: 0) {
                stage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if let volumeTile = session.tiles.first(where: { $0.screenTrack != nil && !$0.isLocal })
                    ?? session.tiles.first(where: { $0.id == session.selectedTileID && !$0.isLocal }) {
                    volume(for: volumeTile)
                        .padding(.horizontal, 28)
                        .padding(.bottom, 8)
                }
                controls
                Text(session.speakerOn ? "Громкая связь" : "Разговорный динамик")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.top, 8)
                    .padding(.bottom, 10)
            }
        }
    }

    private var minimizedCall: some View {
        SetkaCallHitPassthrough()
            .ignoresSafeArea()
            .overlay(alignment: .top) {
                HStack(spacing: 10) {
                    RoomAvatarImage(avatar: roomAvatar, avatarSize: .custom(36), mediaProvider: mediaProvider)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        statusLine
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { minimized = false }
                    Button {
                        session.leave()
                    } label: {
                        Image(systemName: "phone.down.fill")
                            .font(.footnote)
                            .frame(width: 32, height: 32)
                            .background(Color(red: 0.90, green: 0.28, blue: 0.30), in: Circle())
                    }
                    .accessibilityLabel("Завершить")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 18))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }
    }

    @ViewBuilder
    private var stage: some View {
        if case .failed = session.status {
            failedStage
        } else if session.isDirect {
            directStage
        } else {
            groupStage
        }
    }

    private var failedStage: some View {
        VStack(spacing: 16) {
            Text(statusText)
                .foregroundStyle(Color(red: 1, green: 0.54, blue: 0.54))
                .multilineTextAlignment(.center)
            Button("Закрыть") { session.leave() }
                .buttonStyle(.borderedProminent)
        }
        .padding(24)
    }

    private var directStage: some View {
        ZStack(alignment: .topLeading) {
            if let share = session.tiles.first(where: { $0.screenTrack != nil }) {
                videoStage(primary: share.screenTrack, fit: true, local: localVideo)
            } else if let remoteVideo = remoteTile?.videoTrack ?? localVideo {
                videoStage(primary: remoteVideo, fit: false, local: remoteTile?.videoTrack == nil ? nil : localVideo)
            } else {
                voiceStage
            }
            backButton
                .padding(12)
        }
    }

    private var voiceStage: some View {
        VStack(spacing: 0) {
            Spacer()
            ZStack {
                if waitingForPeer {
                    Circle()
                        .fill(.white.opacity(0.18))
                        .frame(width: 168, height: 168)
                        .scaleEffect(pulse ? 1.22 : 1)
                }
                RoomAvatarImage(avatar: roomAvatar, avatarSize: .custom(128), mediaProvider: mediaProvider)
                    .overlay { Circle().stroke(.white.opacity(0.28), lineWidth: 3) }
            }
            Text(session.title)
                .font(.title.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.top, 24)
            if session.status == .connected {
                SetkaCallSignalBars(quality: session.quality, reconnecting: session.reconnecting)
                    .padding(.top, 8)
            }
            statusLine
                .padding(.top, 6)
            Spacer()
        }
        .padding(.horizontal, 24)
    }

    private func videoStage(primary: VideoTrack?, fit: Bool, local: VideoTrack?) -> some View {
        ZStack(alignment: .topTrailing) {
            if let primary {
                SetkaLiveKitVideoView(track: primary, fit: fit)
                    .ignoresSafeArea()
            }
            if let local {
                SetkaLiveKitVideoView(track: local, fit: false)
                    .frame(width: 104, height: 148)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .padding(.top, 64)
                    .padding(.trailing, 16)
            }
            VStack(spacing: 4) {
                Spacer()
                Text(session.title)
                    .font(.title3.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
                if session.status == .connected {
                    SetkaCallSignalBars(quality: session.quality, reconnecting: session.reconnecting)
                }
                statusLine
            }
            .foregroundStyle(.white)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity)
        }
    }

    private var groupStage: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                backButton
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.title.isEmpty ? "Звонок" : session.title)
                        .font(.headline)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        if session.status == .connected {
                            SetkaCallSignalBars(quality: session.quality, reconnecting: session.reconnecting)
                        }
                        statusLine
                    }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.top, 8)
            groupTiles
        }
    }

    private var groupTiles: some View {
        let share = session.tiles.first { $0.screenTrack != nil }
        return Group {
            if let share {
                tileView(share, large: true)
                    .padding(.horizontal, 12)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(session.tiles) { tile in
                            tileView(tile, large: false)
                                .frame(height: 180)
                        }
                    }
                    .padding(.horizontal, 12)
                }
            }
        }
    }

    private func tileView(_ tile: SetkaCallTile, large: Bool) -> some View {
        ZStack {
            if let track = tile.screenTrack ?? tile.videoTrack {
                SetkaLiveKitVideoView(track: track, fit: tile.screenTrack != nil)
            } else {
                LoadableAvatarImage(url: tile.avatarURL,
                                    name: tile.name,
                                    contentID: tile.userID,
                                    avatarSize: .custom(large ? 96 : 72),
                                    mediaProvider: mediaProvider)
            }
            VStack(spacing: 0) {
                Spacer()
                HStack(spacing: 8) {
                    Text(tile.isLocal ? "Вы" : tile.name)
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: tile.micOn ? "mic.fill" : "mic.slash.fill")
                        .foregroundStyle(tile.micOn ? .white : Color(red: 1, green: 0.35, blue: 0.35))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.black.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
                .padding(8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: large ? .infinity : nil)
        .background(Color.white.opacity(tile.isSpeaking ? 0.2 : 0.1), in: RoundedRectangle(cornerRadius: 20))
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .stroke(tile.isSpeaking ? Color(red: 0.2, green: 0.78, blue: 0.35) : Color.clear, lineWidth: 2)
        }
        .onTapGesture {
            guard !tile.isLocal else { return }
            session.selectedTileID = session.selectedTileID == tile.id ? nil : tile.id
        }
    }

    private var controls: some View {
        HStack(spacing: 16) {
            roundButton(session.micOn ? "mic.fill" : "mic.slash.fill", active: session.micOn) { session.toggleMic() }
            roundButton(session.cameraOn ? "video.fill" : "video.slash.fill", active: session.cameraOn) { session.toggleCamera() }
            if session.cameraOn {
                roundButton("arrow.triangle.2.circlepath.camera", active: true) { session.flipCamera() }
            }
            roundButton("speaker.wave.2.fill", active: session.speakerOn) { session.setSpeaker(!session.speakerOn) }
            Button { session.leave() } label: {
                Image(systemName: "phone.down.fill")
                    .font(.title3)
                    .frame(width: 56, height: 56)
                    .background(Color(red: 0.90, green: 0.28, blue: 0.30), in: Circle())
                    .foregroundStyle(.white)
            }
            .accessibilityLabel("Завершить")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Color.white.opacity(0.12), in: Capsule())
    }

    private func roundButton(_ symbol: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 56, height: 56)
                .background(Color.white.opacity(active ? 0.22 : 0.08), in: Circle())
                .foregroundStyle(.white)
        }
    }

    private func volume(for tile: SetkaCallTile) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "speaker.wave.1.fill")
            Slider(value: Binding(get: { tile.volume },
                                  set: { session.setVolume($0, for: tile.id) }),
                   in: 0...2)
            Image(systemName: "speaker.wave.3.fill")
        }
        .foregroundStyle(.white)
    }

    private var backButton: some View {
        Button {
            minimized = true
        } label: {
            Image(systemName: "chevron.left")
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Color.white.opacity(0.14), in: Circle())
        }
        .accessibilityLabel("Назад")
    }

    private var callBackground: some View {
        let accent = setkaCustomization.accentColor ?? Color(red: 0.90, green: 0.22, blue: 0.21)
        return LinearGradient(colors: [accent.opacity(0.55),
                                       Color(red: 0.08, green: 0.06, blue: 0.10),
                                       Color(red: 0.04, green: 0.04, blue: 0.07)],
                              startPoint: .top,
                              endPoint: .bottom)
    }

    private var remoteTile: SetkaCallTile? {
        session.tiles.first { !$0.isLocal }
    }

    private var localVideo: VideoTrack? {
        session.tiles.first { $0.isLocal }?.videoTrack
    }

    private var waitingForPeer: Bool {
        guard session.isDirect else { return false }
        if case .failed = session.status { return false }
        if session.status == .ended { return false }
        return remoteTile == nil
    }

    @ViewBuilder
    private var statusLine: some View {
        switch session.status {
        case .connecting:
            Text("Установка соединения…")
                .foregroundStyle(.white.opacity(0.7))
        case .connected where session.reconnecting:
            Text("Переподключение…")
                .foregroundStyle(.white.opacity(0.7))
        case .connected where waitingForPeer:
            Text("Вызов…")
                .foregroundStyle(.white.opacity(0.7))
        case .connected:
            HStack(spacing: 6) {
                if session.encrypted {
                    Image(systemName: "lock.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color(red: 0.96, green: 0.75, blue: 0.28))
                        .accessibilityLabel("Звонок зашифрован")
                }
                Text(clock)
                if !session.isDirect {
                    Text("· \(participantsLabel(session.tiles.count))")
                }
            }
            .foregroundStyle(.white)
        case .failed(let message):
            Text(message)
                .foregroundStyle(Color(red: 1, green: 0.54, blue: 0.54))
        case .ended:
            Text("Звонок завершён")
                .foregroundStyle(.white.opacity(0.7))
        }
    }

    private var statusText: String {
        if case .failed(let message) = session.status {
            return message
        }
        return "Не удалось подключиться"
    }

    private var clock: String {
        let hours = session.duration / 3600
        let minutes = (session.duration % 3600) / 60
        let seconds = session.duration % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }

    private func participantsLabel(_ count: Int) -> String {
        let mod10 = count % 10
        let mod100 = count % 100
        if mod10 == 1, mod100 != 11 {
            return "\(count) участник"
        }
        if (2...4).contains(mod10), !(12...14).contains(mod100) {
            return "\(count) участника"
        }
        return "\(count) участников"
    }

    private func updateProximity() {
        let nearEar = !minimized && session.voiceOnly && !session.speakerOn && !session.cameraOn
        UIDevice.current.isProximityMonitoringEnabled = nearEar
    }
}

private struct SetkaCallSignalBars: View {
    let quality: Int
    let reconnecting: Bool

    var body: some View {
        let bars = reconnecting ? 0 : min(max(quality, 0), 3)
        let tint = if bars <= 0 {
            Color(red: 1, green: 0.35, blue: 0.35)
        } else if bars == 1 {
            Color(red: 1, green: 0.72, blue: 0.30)
        } else {
            Color(red: 0.40, green: 0.82, blue: 0.48)
        }
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(1...3, id: \.self) { index in
                RoundedRectangle(cornerRadius: 1)
                    .fill(index <= bars ? tint : Color.white.opacity(0.25))
                    .frame(width: 4, height: CGFloat(4 + index * 3))
            }
        }
        .accessibilityLabel("Качество связи")
    }
}

private struct SetkaLiveKitVideoView: UIViewRepresentable {
    let track: VideoTrack
    let fit: Bool

    func makeUIView(context: Context) -> VideoView {
        let view = VideoView()
        view.layoutMode = fit ? .fit : .fill
        view.track = track
        return view
    }

    func updateUIView(_ view: VideoView, context: Context) {
        view.layoutMode = fit ? .fit : .fill
        if view.track !== track {
            view.track = track
        }
    }
}

/// Full-screen layer that does not take touches, so a collapsed call leaves the chat list usable.
private struct SetkaCallHitPassthrough: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        PassthroughView()
    }

    func updateUIView(_ uiView: UIView, context: Context) { }

    final class PassthroughView: UIView {
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            nil
        }
    }
}
