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
    @State private var pulse = false
    @State private var expandedMounted = true
    @State private var backdropMounted = true
    @State private var pillMounted = false
    @State private var step: SetkaCallMorphStep = .full
    @State private var placement = SetkaCallPillPlacement()
    @State private var dragTranslation = CGSize.zero
    @State private var viewport = CGSize.zero
    @State private var safeInsets = EdgeInsets()
    @State private var avatarHome: CGRect = .zero
    /// Frozen at the start of a morph so a safe-area change cannot drag the circle up or down mid-flight.
    @State private var flightHome: CGRect = .zero
    @State private var flightPill: CGPoint = .zero
    @State private var morphTask: Task<Void, Never>?
    @State private var morphGeneration = 0
    /// 0 is the full call. 1 is the circle on the pill. Avatar, window and circle all read this same value.
    @State private var suck: CGFloat = 0

    private var layoutSize: CGSize {
        viewport == .zero ? CGSize(width: 390, height: 844) : viewport
    }

    var body: some View {
        // The root never takes touches. The full stage is removed once the pill
        // has finished opening, so a collapsed call does not keep video or the pulse alive.
        SetkaCallHitPassthrough()
            .ignoresSafeArea()
            .overlay {
                if expandedMounted {
                    morphLayer
                        .ignoresSafeArea()
                }
            }
            .overlay(alignment: .top) {
                if pillMounted {
                    SetkaCallHitPassthrough()
                        .frame(width: layoutSize.width, height: layoutSize.height)
                        .overlay {
                            callPill
                                .modifier(SetkaFixedCenterFrame(width: placement.size(in: layoutSize, safe: resolvedSafeInsets).width,
                                                                height: placement.size(in: layoutSize, safe: resolvedSafeInsets).height,
                                                                center: pillCenter))
                        }
                        .ignoresSafeArea()
                }
            }
            .background {
                GeometryReader { geo in
                    Color.clear
                        .onAppear { updateViewport(geo.size, insets: geo.safeAreaInsets) }
                        .onChange(of: geo.size) { _, newValue in updateViewport(newValue, insets: geo.safeAreaInsets) }
                        .onChange(of: geo.safeAreaInsets) { _, newValue in updateViewport(geo.size, insets: newValue) }
                }
                .ignoresSafeArea()
            }
            .onAppear {
                if session.isMinimized {
                    step = .chrome
                    suck = 1
                    expandedMounted = false
                    backdropMounted = false
                    pillMounted = true
                }
                updateProximity()
                session.start()
            }
            .onDisappear {
                morphTask?.cancel()
                UIDevice.current.isProximityMonitoringEnabled = false
            }
            .onChange(of: session.speakerOn) { _, _ in updateProximity() }
            .onChange(of: session.cameraOn) { _, _ in updateProximity() }
            .onChange(of: session.isMinimized) { _, minimized in
                updateProximity()
                if minimized {
                    beginMinimize()
                }
            }
            .onChange(of: session.status) { _, status in
                if status == .ended { onDismiss() }
            }
    }

    private func updateViewport(_ size: CGSize, insets: EdgeInsets) {
        if viewport != size { viewport = size }
        if safeInsets != insets { safeInsets = insets }
    }

    private var morphLayer: some View {
        ZStack(alignment: .topLeading) {
            pillShell
            if backdropMounted {
                collapsingBackdrop
            }
            flyingAvatar
            if step >= .wide {
                morphChrome
            }
            if backdropMounted {
                backButton
                    .padding(.top, callTopInset + 16)
                    .padding(.leading, safeInsets.leading + 12)
                    .opacity(step == .full ? 1 : 0)
                    .allowsHitTesting(step == .full)
            }
        }
        .frame(width: layoutSize.width, height: layoutSize.height, alignment: .topLeading)
        .coordinateSpace(name: "callMorphSpace")
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onPreferenceChange(SetkaCallAvatarHomeKey.self) { frame in
            guard step == .full, frame.width > 1, frame != avatarHome else { return }
            avatarHome = frame
        }
    }

    private var collapsingBackdrop: some View {
        let home = flightCenter
        let pill = flightTarget
        return expandedCall
            .frame(width: layoutSize.width, height: layoutSize.height, alignment: .topLeading)
            .modifier(SetkaSuckTransform(progress: flightProgress,
                                         home: home,
                                         pill: pill,
                                         endScale: flightEndScale))
            .mask {
                Circle()
                    .modifier(flightDisc)
            }
            .allowsHitTesting(step == .full)
    }

    private var pillShell: some View {
        Capsule(style: .continuous)
            .fill(Color.black)
            .overlay {
                Capsule(style: .continuous)
                    .fill(callAccent.opacity(holeTint))
            }
            .modifier(flightDisc)
            .opacity(step == .full && suck == 0 ? 0 : 1)
            .allowsHitTesting(false)
    }

    private var flyingAvatar: some View {
        let origin = activeFlightHome
        let parked = avatarParkedPoint
        return RoomAvatarImage(avatar: roomAvatar, avatarSize: .custom(128), mediaProvider: mediaProvider)
            .frame(width: 128, height: 128)
            .clipShape(Circle())
            .overlay {
                Circle().stroke(.white.opacity(0.28), lineWidth: 3)
            }
            .modifier(SetkaAvatarFlight(progress: flightProgress,
                                        home: flightCenter,
                                        homeSide: origin.width,
                                        pill: flightTarget,
                                        endSide: avatarEndSide,
                                        parkedX: parked.x,
                                        parkedY: parked.y,
                                        parkedSide: avatarParkedSide))
            .opacity(showsFlyingAvatar ? 1 : 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var morphChrome: some View {
        let vertical = placement.edge.isVertical
        let size = shellSize
        let center = flightTarget
        return Group {
            if vertical {
                VStack(spacing: 8) {
                    chromeDragArea
                    pillHangup
                }
                .padding(.vertical, 10)
                .padding(.horizontal, 8)
            } else {
                HStack(spacing: 10) {
                    chromeDragArea
                    pillHangup
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
        .offset(x: step == .chrome ? 0 : 18)
        .modifier(SetkaFixedCenterFrame(width: size.width, height: size.height, center: center))
        .opacity(step == .chrome ? 1 : 0)
        .allowsHitTesting(step == .chrome)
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
            .opacity(step > .full ? 0 : 1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var chromeDragArea: some View {
        Group {
            if placement.edge.isVertical {
                VStack(spacing: 6) {
                    Color.clear.frame(width: 36, height: 36)
                    pillStatus
                }
            } else {
                HStack(spacing: 10) {
                    Color.clear.frame(width: 36, height: 36)
                    pillStatus
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .contentShape(Rectangle())
        .gesture(pillDrag)
    }

    private var callPill: some View {
        let vertical = placement.edge.isVertical
        let pill = placement.size(in: layoutSize, safe: resolvedSafeInsets)
        return Group {
            if vertical {
                VStack(spacing: 8) {
                    pillDragSurface
                    pillHangup
                }
                .padding(.vertical, 10)
                .padding(.horizontal, 8)
            } else {
                HStack(spacing: 10) {
                    pillDragSurface
                    pillHangup
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
        .frame(width: pill.width, height: pill.height, alignment: vertical ? .top : .center)
        .background {
            ZStack {
                Capsule().fill(Color.black)
                Capsule().fill(callAccent.opacity(0.3))
            }
        }
        .foregroundStyle(.white)
    }

    private var pillDragSurface: some View {
        Group {
            if placement.edge.isVertical {
                VStack(spacing: 6) {
                    pillAvatar
                    pillStatus
                }
            } else {
                HStack(spacing: 10) {
                    pillAvatar
                    pillStatus
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .contentShape(Rectangle())
        .gesture(pillDrag)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(session.title)
        .accessibilityHint("Развернуть звонок")
    }

    private var pillAvatar: some View {
        RoomAvatarImage(avatar: roomAvatar, avatarSize: .custom(36), mediaProvider: mediaProvider)
    }

    private var pillStatus: some View {
        VStack(alignment: placement.edge.isVertical ? .center : .leading, spacing: 2) {
            Text(session.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(placement.edge.isVertical ? 2 : 1)
                .multilineTextAlignment(placement.edge.isVertical ? .center : .leading)
            statusLine
                .font(.caption2)
                .lineLimit(1)
        }
    }

    private var pillHangup: some View {
        Button {
            session.leave()
        } label: {
            Image(systemName: "phone.down.fill")
                .font(.footnote)
                .frame(width: 32, height: 32)
                .background(Color(red: 0.90, green: 0.28, blue: 0.30), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Завершить")
    }

    private var pillDrag: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                guard step == .chrome else { return }
                // A tap wobbles by a few points. Moving on that wobble is the pill sliding under the finger.
                let distance = hypot(value.translation.width, value.translation.height)
                guard distance >= 12 else { return }
                dragTranslation = value.translation
            }
            .onEnded { value in
                guard step == .chrome else { return }
                let distance = hypot(value.translation.width, value.translation.height)
                if distance < 12 {
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) { dragTranslation = .zero }
                    beginExpand()
                    return
                }
                let origin = restingPillCenter()
                let proposed = CGPoint(x: origin.x + value.translation.width, y: origin.y + value.translation.height)
                let snapped = SetkaCallPillPlacement.snapped(to: proposed, in: layoutSize, safe: resolvedSafeInsets)
                let snappedCenter = snapped.center(in: layoutSize, safe: resolvedSafeInsets)
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    placement = snapped
                    dragTranslation = CGSize(width: proposed.x - snappedCenter.x, height: proposed.y - snappedCenter.y)
                }
                Task { @MainActor in
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                        dragTranslation = .zero
                    }
                }
            }
    }

    /// One center for the circle, the open pill, the avatar and the suck mask. It does not depend on size, so widening cannot slide it.
    private var pillCenter: CGPoint {
        let base = placement.center(in: layoutSize, safe: resolvedSafeInsets)
        return CGPoint(x: base.x + dragTranslation.width, y: base.y + dragTranslation.height)
    }

    private func restingPillCenter() -> CGPoint {
        placement.center(in: layoutSize, safe: resolvedSafeInsets)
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
        ZStack {
            if let share = session.tiles.first(where: { $0.screenTrack != nil }) {
                videoStage(primary: share.screenTrack, fit: true, local: localVideo)
            } else if let remoteVideo = remoteTile?.videoTrack ?? localVideo {
                videoStage(primary: remoteVideo, fit: false, local: remoteTile?.videoTrack == nil ? nil : localVideo)
            } else {
                voiceStage
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var voiceStage: some View {
        VStack(spacing: 0) {
            Spacer()
            ZStack {
                if waitingForPeer, step == .full {
                    Circle()
                        .fill(.white.opacity(0.18))
                        .frame(width: 168, height: 168)
                        .scaleEffect(pulse ? 1.22 : 1)
                        .animation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true), value: pulse)
                        .onAppear { pulse = true }
                }
                ZStack {
                    if avatarHome.width <= 1 {
                        RoomAvatarImage(avatar: roomAvatar, avatarSize: .custom(128), mediaProvider: mediaProvider)
                            .overlay { Circle().stroke(.white.opacity(0.28), lineWidth: 3) }
                    }
                    Color.clear
                        .frame(width: 128, height: 128)
                        .background {
                            GeometryReader { geo in
                                Color.clear.preference(key: SetkaCallAvatarHomeKey.self,
                                                       value: geo.frame(in: .named("callMorphSpace")))
                            }
                        }
                }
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
                Color.clear.frame(width: 40, height: 40)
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
            .padding(.top, callTopInset + 16)
            .padding(.leading, safeInsets.leading + 8)
            .padding(.trailing, 12)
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
            beginMinimize()
        } label: {
            Image(systemName: "chevron.left")
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Color.white.opacity(0.14), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Назад")
    }

    private var callAccent: Color {
        setkaCustomization.accentColor ?? Color(red: 0.90, green: 0.22, blue: 0.21)
    }

    private var callBackground: some View {
        let accent = callAccent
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

    private var usesRoundAvatar: Bool {
        guard session.isDirect else { return false }
        if session.tiles.contains(where: { $0.screenTrack != nil }) { return false }
        return remoteTile?.videoTrack == nil && localVideo == nil
    }

    private var showsFlyingAvatar: Bool {
        if usesRoundAvatar {
            return activeFlightHome.width > 1
        }
        return !backdropMounted && step >= .circle
    }

    private var resolvedAvatarHome: CGRect {
        if avatarHome.width > 1 {
            return avatarHome
        }
        let side: CGFloat = 128
        return CGRect(x: (layoutSize.width - side) / 2, y: layoutSize.height * 0.34, width: side, height: side)
    }

    /// Where the circle starts: the on-screen avatar. Captured so it cannot move during the flight.
    private var activeFlightHome: CGRect {
        flightHome.width > 1 ? flightHome : resolvedAvatarHome
    }

    /// Where the circle ends: the pill center, captured with the home rect.
    private var flightTarget: CGPoint {
        flightHome.width > 1 ? flightPill : pillCenter
    }

    private var flightCenter: CGPoint {
        CGPoint(x: activeFlightHome.midX, y: activeFlightHome.midY)
    }

    private var flightProgress: CGFloat {
        min(max(suck, 0), 1)
    }

    /// Avatar-sized artwork shrinks until it fills the circle. The whole window uses this same scale.
    private var flightEndScale: CGFloat {
        let side = max(activeFlightHome.width, 1)
        return holeDiameter / side
    }

    private var flightStartDiameter: CGFloat {
        let center = flightCenter
        let dx = max(center.x, layoutSize.width - center.x)
        let dy = max(center.y, layoutSize.height - center.y)
        return hypot(dx, dy) * 2 + 4
    }

    private var flightDisc: SetkaFlightDisc {
        SetkaFlightDisc(progress: flightProgress,
                        home: flightCenter,
                        pill: flightTarget,
                        startDiameter: flightStartDiameter,
                        endDiameter: holeDiameter,
                        width: shellSize.width,
                        height: shellSize.height)
    }

    private var avatarEndSide: CGFloat {
        min(max(holeDiameter - 6, 32), 50)
    }

    /// Parked slot inside the pill. Y stays on the pill center while the pill only widens.
    private var avatarParkedPoint: CGPoint {
        let center = flightTarget
        guard step >= .wide else { return center }
        let side = avatarParkedSide
        let size = shellSize
        if placement.edge.isVertical {
            return CGPoint(x: center.x, y: center.y - size.height / 2 + 10 + side / 2)
        }
        return CGPoint(x: center.x - size.width / 2 + 12 + side / 2, y: center.y)
    }

    private var avatarParkedSide: CGFloat {
        step >= .wide ? 36 : avatarEndSide
    }

    /// Same cross-axis as the resting pill, so opening the pill does not shift the circle up or down.
    private var holeDiameter: CGFloat {
        let pill = placement.size(in: layoutSize, safe: resolvedSafeInsets)
        return placement.edge.isVertical ? pill.width : pill.height
    }

    /// Geometry on a full-bleed overlay often reports 0. The resting pill is then laid out in the safe area, and the morph — from the screen edge, so a tap jumps the pill up under the clock.
    private var resolvedSafeInsets: EdgeInsets {
        let window = Self.keyWindowInsets
        let top = max(safeInsets.top, window.top)
        let bottom = max(safeInsets.bottom, window.bottom)
        let portrait = layoutSize.height > layoutSize.width
        return EdgeInsets(top: top < 20 && portrait ? 47 : top,
                          leading: max(safeInsets.leading, window.left),
                          bottom: bottom < 20 && portrait ? max(bottom, 34) : bottom,
                          trailing: max(safeInsets.trailing, window.right))
    }

    private var callTopInset: CGFloat {
        resolvedSafeInsets.top
    }

    private static var keyWindowInsets: UIEdgeInsets {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.flatMap(\.windows).first
        return window?.safeAreaInsets ?? .zero
    }

    /// Strong while the circle holds the sucked-in backdrop, then a quiet tint across the open pill.
    private var holeTint: Double {
        switch step {
        case .full, .controlsAway:
            0
        case .circle, .avatarIn:
            0.72
        case .wide, .chrome:
            0.3
        }
    }

    private var shellSize: CGSize {
        if step < .wide {
            return CGSize(width: holeDiameter, height: holeDiameter)
        }
        return placement.size(in: layoutSize, safe: resolvedSafeInsets)
    }

    private func beginMinimize() {
        guard step == .full, morphTask == nil else { return }
        session.isMinimized = true
        var transaction = Transaction()
        transaction.disablesAnimations = true
        let home = resolvedAvatarHome
        let resting = SetkaCallPillPlacement()
        withTransaction(transaction) {
            placement = resting
            dragTranslation = .zero
            suck = 0
            flightHome = home
            flightPill = resting.center(in: layoutSize, safe: resolvedSafeInsets)
        }
        launchMorph { generation in
            await runMinimize(generation)
        }
    }

    private func beginExpand() {
        guard step == .chrome else { return }
        morphTask?.cancel()
        session.isMinimized = false
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            expandedMounted = true
            backdropMounted = false
            pillMounted = false
            dragTranslation = .zero
            suck = 1
            flightHome = resolvedAvatarHome
            flightPill = pillCenter
        }
        launchMorph { generation in
            await runExpand(generation)
        }
    }

    private func launchMorph(_ work: @escaping @MainActor (Int) async -> Void) {
        morphTask?.cancel()
        morphGeneration += 1
        let generation = morphGeneration
        morphTask = Task { @MainActor in
            await work(generation)
            guard generation == morphGeneration else { return }
            morphTask = nil
        }
    }

    private func morphContinues(_ generation: Int, milliseconds: Int) async -> Bool {
        try? await Task.sleep(for: .milliseconds(milliseconds))
        return generation == morphGeneration && !Task.isCancelled
    }

    private func runMinimize(_ generation: Int) async {
        withAnimation(.easeInOut(duration: 0.3)) { step = .controlsAway }
        guard await morphContinues(generation, milliseconds: 300) else { return }
        // Monotonic ease. A spring overshoots, and that bounce is the circle sliding up and down.
        withAnimation(.easeInOut(duration: 0.45)) {
            suck = 1
            step = .circle
        }
        guard await morphContinues(generation, milliseconds: 480) else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { backdropMounted = false }
        withAnimation(.spring(response: 0.44, dampingFraction: 0.9)) { step = .avatarIn }
        guard await morphContinues(generation, milliseconds: 460) else { return }
        withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) { step = .wide }
        guard await morphContinues(generation, milliseconds: 380) else { return }
        withAnimation(.easeOut(duration: 0.24)) { step = .chrome }
        guard await morphContinues(generation, milliseconds: 260) else { return }
        guard generation == morphGeneration else { return }
        var handoff = Transaction()
        handoff.disablesAnimations = true
        withTransaction(handoff) {
            pillMounted = true
            expandedMounted = false
            backdropMounted = false
        }
    }

    private func runExpand(_ generation: Int) async {
        guard await morphContinues(generation, milliseconds: 16) else { return }
        withAnimation(.easeIn(duration: 0.2)) { step = .wide }
        guard await morphContinues(generation, milliseconds: 200) else { return }
        withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) { step = .avatarIn }
        guard await morphContinues(generation, milliseconds: 380) else { return }
        withAnimation(.spring(response: 0.44, dampingFraction: 0.9)) { step = .circle }
        guard await morphContinues(generation, milliseconds: 620) else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { backdropMounted = true }
        guard await morphContinues(generation, milliseconds: 32) else { return }
        withAnimation(.easeInOut(duration: 0.45)) {
            suck = 0
            step = .controlsAway
        }
        guard await morphContinues(generation, milliseconds: 480) else { return }
        withAnimation(.easeOut(duration: 0.3)) { step = .full }
        guard await morphContinues(generation, milliseconds: 320) else { return }
        var done = Transaction()
        done.disablesAnimations = true
        withTransaction(done) {
            flightHome = .zero
            flightPill = .zero
        }
    }

    private func updateProximity() {
        let nearEar = !session.isMinimized && session.voiceOnly && !session.speakerOn && !session.cameraOn
        UIDevice.current.isProximityMonitoringEnabled = nearEar
    }
}

private enum SetkaCallPillEdge: Equatable {
    case top, bottom, leading, trailing

    var isVertical: Bool {
        self == .leading || self == .trailing
    }
}

private struct SetkaCallPillPlacement: Equatable {
    var edge: SetkaCallPillEdge = .top
    var along: CGFloat = 0.5

    func size(in size: CGSize, safe: EdgeInsets) -> CGSize {
        if edge.isVertical {
            return CGSize(width: 76, height: 168)
        }
        let width = min(max(size.width - safe.leading - safe.trailing - 16, 160), 340)
        return CGSize(width: width, height: 56)
    }

    func center(in size: CGSize, safe: EdgeInsets) -> CGPoint {
        let pill = self.size(in: size, safe: safe)
        let margin: CGFloat = 8
        let minX = safe.leading + pill.width / 2 + margin
        let maxX = max(minX, size.width - safe.trailing - pill.width / 2 - margin)
        let minY = safe.top + pill.height / 2 + margin
        let maxY = max(minY, size.height - safe.bottom - pill.height / 2 - margin)
        let fraction = min(max(along, 0), 1)
        switch edge {
        case .top:
            return CGPoint(x: minX + (maxX - minX) * fraction, y: minY)
        case .bottom:
            return CGPoint(x: minX + (maxX - minX) * fraction, y: maxY)
        case .leading:
            return CGPoint(x: minX, y: minY + (maxY - minY) * fraction)
        case .trailing:
            return CGPoint(x: maxX, y: minY + (maxY - minY) * fraction)
        }
    }

    static func snapped(to point: CGPoint, in size: CGSize, safe: EdgeInsets) -> SetkaCallPillPlacement {
        let distances: [(SetkaCallPillEdge, CGFloat)] = [
            (.top, point.y),
            (.bottom, size.height - point.y),
            (.leading, point.x),
            (.trailing, size.width - point.x)
        ]
        let edge = distances.min { $0.1 < $1.1 }?.0 ?? .top
        let probe = SetkaCallPillPlacement(edge: edge, along: 0)
        let span = probe.center(in: size, safe: safe)
        let end = SetkaCallPillPlacement(edge: edge, along: 1).center(in: size, safe: safe)
        let along: CGFloat
        if edge.isVertical {
            let length = max(end.y - span.y, 1)
            along = (point.y - span.y) / length
        } else {
            let length = max(end.x - span.x, 1)
            along = (point.x - span.x) / length
        }
        return SetkaCallPillPlacement(edge: edge, along: min(max(along, 0), 1))
    }
}

private enum SetkaCallMorphStep: Int, Comparable {
    case full = 0
    case controlsAway
    case circle
    case avatarIn
    case wide
    case chrome

    static func < (lhs: SetkaCallMorphStep, rhs: SetkaCallMorphStep) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

private struct SetkaCallAvatarHomeKey: PreferenceKey {
    static var defaultValue: CGRect = .zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next.width > 1 {
            value = next
        }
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

/// One progress value places the call artwork so the avatar's home point lands on the pill.
/// Scale and offset are recomputed from that value, so they cannot drift apart.
private struct SetkaSuckTransform: ViewModifier, Animatable {
    var progress: CGFloat
    var home: CGPoint
    var pill: CGPoint
    var endScale: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let t = min(max(progress, 0), 1)
        let scale = max(1 + (endScale - 1) * t, 0.02)
        let targetX = home.x + (pill.x - home.x) * t
        let targetY = home.y + (pill.y - home.y) * t
        content
            .scaleEffect(scale, anchor: .topLeading)
            .offset(x: targetX - home.x * scale, y: targetY - home.y * scale)
            .transaction { $0.animation = nil }
    }
}

/// Circle that shrinks from the avatar onto the pill, then widens in place. The center is not animatable.
private struct SetkaFlightDisc: ViewModifier, Animatable {
    var progress: CGFloat
    var home: CGPoint
    var pill: CGPoint
    var startDiameter: CGFloat
    var endDiameter: CGFloat
    var width: CGFloat
    var height: CGFloat

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(progress, AnimatablePair(width, height)) }
        set {
            progress = newValue.first
            width = newValue.second.first
            height = newValue.second.second
        }
    }

    func body(content: Content) -> some View {
        let t = min(max(progress, 0), 1)
        let center = CGPoint(x: home.x + (pill.x - home.x) * t,
                             y: home.y + (pill.y - home.y) * t)
        let diameter = startDiameter + (endDiameter - startDiameter) * t
        let widening = t >= 1 && (abs(width - endDiameter) > 0.5 || abs(height - endDiameter) > 0.5)
        let size = widening ? CGSize(width: max(width, 1), height: max(height, 1)) : CGSize(width: diameter, height: diameter)
        content
            .frame(width: size.width, height: size.height)
            .position(x: center.x, y: center.y)
            .transaction { $0.animation = nil }
    }
}

/// Avatar glued to the same center as the disc. Once the flight is over, only X and size can change.
private struct SetkaAvatarFlight: ViewModifier, Animatable {
    var progress: CGFloat
    var home: CGPoint
    var homeSide: CGFloat
    var pill: CGPoint
    var endSide: CGFloat
    var parkedX: CGFloat
    var parkedY: CGFloat
    var parkedSide: CGFloat

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(progress, AnimatablePair(parkedX, parkedSide)) }
        set {
            progress = newValue.first
            parkedX = newValue.second.first
            parkedSide = newValue.second.second
        }
    }

    func body(content: Content) -> some View {
        let t = min(max(progress, 0), 1)
        let centerX = home.x + (pill.x - home.x) * t
        let centerY = home.y + (pill.y - home.y) * t
        let flyingSide = homeSide + (endSide - homeSide) * t
        let x = t < 1 ? centerX : parkedX
        let y = t < 1 ? centerY : parkedY
        let side = max(t < 1 ? flyingSide : parkedSide, 1)
        content
            .scaleEffect(side / 128)
            .position(x: x, y: y)
            .transaction { $0.animation = nil }
    }
}

/// Animates width and height only. The center is not animatable, so the circle cannot slide up or down while the pill opens.
private struct SetkaFixedCenterFrame: ViewModifier, Animatable {
    var width: CGFloat
    var height: CGFloat
    var center: CGPoint

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(width, height) }
        set {
            width = newValue.first
            height = newValue.second
        }
    }

    func body(content: Content) -> some View {
        content
            .frame(width: max(width, 1), height: max(height, 1))
            .position(x: center.x, y: center.y)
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
