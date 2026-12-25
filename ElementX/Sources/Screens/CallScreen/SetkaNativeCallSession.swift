//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import AVFoundation
import Foundation
import LiveKit
import MatrixRustSDK
import UIKit

struct SetkaCallTile: Identifiable {
    let id: String
    var name: String
    var isLocal: Bool
    var micOn: Bool
    var isSpeaking: Bool
    var videoTrack: VideoTrack?
    var screenTrack: VideoTrack?
    var volume: Double
    var userID: String
    var avatarURL: URL?
}

/// Native Setka call. Same path as Android: OpenID token, LiveKit JWT service, MatrixRTC membership.
@MainActor
final class SetkaNativeCallSession: ObservableObject {
    enum Status: Equatable {
        case connecting
        case connected
        case failed(String)
        case ended
    }

    @Published private(set) var status: Status = .connecting
    @Published private(set) var tiles: [SetkaCallTile] = []
    @Published private(set) var micOn = true
    @Published private(set) var cameraOn: Bool
    @Published private(set) var speakerOn: Bool
    @Published private(set) var screenShareOn = false
    @Published private(set) var duration = 0
    @Published private(set) var reconnecting = false
    @Published private(set) var encrypted = false
    /// 0 lost, 1 poor, 2 good, 3 excellent.
    @Published private(set) var quality = 3
    @Published private(set) var title: String
    @Published var selectedTileID: String?
    /// Collapsed to the floating pill. The LiveKit session stays up.
    @Published var isMinimized = false {
        didSet {
            guard oldValue != isMinimized, !isMinimized else { return }
            refreshTiles()
        }
    }

    let isDirect: Bool
    let voiceOnly: Bool

    private let clientProxy: ClientProxyProtocol
    private let roomProxy: JoinedRoomProxyProtocol
    private let roomID: String
    private var liveKitRoom: LiveKit.Room?
    private var keyProvider: BaseKeyProvider?
    private var keyExchange: SetkaCallKeyExchange?
    private var timer: Task<Void, Never>?
    private var declineHandle: TaskHandle?
    private var names: [String: String] = [:]
    private var avatars: [String: URL] = [:]
    private var volumes: [String: Double] = [:]
    private var receivedKeys: [(identity: String, index: Int, bytes: Data)] = []
    private var memberStateKey: String?
    private var hadRemote = false
    private var remoteGoneAt: Date?
    private var aloneSeconds = 0
    private var left = false
    private var started = false
    private var cameraPosition: AVCaptureDevice.Position = .front

    init(clientProxy: ClientProxyProtocol, roomProxy: JoinedRoomProxyProtocol, voiceOnly: Bool) {
        self.clientProxy = clientProxy
        self.roomProxy = roomProxy
        roomID = roomProxy.id
        self.voiceOnly = voiceOnly
        cameraOn = !voiceOnly
        let info = roomProxy.infoPublisher.value
        isDirect = SetkaCallAudience.isDirectCall(isDM: info.isDM,
                                                  isDirect: info.isDirect,
                                                  isSpace: info.isSpace,
                                                  joinedMembers: info.joinedMembersCount)
        title = info.displayName ?? roomProxy.id
        speakerOn = !voiceOnly
    }

    func start() {
        guard !started else { return }
        started = true
        UIApplication.shared.isIdleTimerDisabled = true
        SetkaCallRuntime.setActive(true)
        Task { await connect() }
    }

    func toggleMic() {
        Task {
            guard let room = liveKitRoom else { return }
            micOn.toggle()
            try? await room.localParticipant.setMicrophone(enabled: micOn)
            refreshTiles()
        }
    }

    func toggleCamera() {
        Task {
            guard let room = liveKitRoom else { return }
            cameraOn.toggle()
            try? await room.localParticipant.setCamera(enabled: cameraOn, captureOptions: CameraCaptureOptions(position: cameraPosition))
            if cameraOn { setSpeaker(true) }
            refreshTiles()
        }
    }

    func flipCamera() {
        cameraPosition = cameraPosition == .front ? .back : .front
        let position = cameraPosition
        Task {
            guard cameraOn, let room = liveKitRoom else { return }
            let publication = publication(on: room.localParticipant, source: .camera)
            if let capturer = (publication?.track as? LocalVideoTrack)?.capturer as? CameraCapturer {
                _ = try? await capturer.set(cameraPosition: position)
                refreshTiles()
                return
            }
            try? await room.localParticipant.setCamera(enabled: false)
            try? await room.localParticipant.setCamera(enabled: true, captureOptions: CameraCaptureOptions(position: position))
            refreshTiles()
        }
    }

    func toggleScreenShare() {
        Task {
            guard let room = liveKitRoom else { return }
            screenShareOn.toggle()
            do {
                _ = try await room.localParticipant.setScreenShare(enabled: screenShareOn)
            } catch {
                screenShareOn = false
                MXLog.error("Setka call screen share failed: \(error)")
            }
            refreshTiles()
        }
    }

    func setSpeaker(_ on: Bool) {
        speakerOn = on
        AudioManager.shared.isSpeakerOutputPreferred = on
    }

    func setVolume(_ value: Double, for tileID: String) {
        volumes[tileID] = min(max(value, 0), 2)
        if let room = liveKitRoom {
            applyVolumes(in: room)
        }
        refreshTiles()
    }

    func leave() {
        guard !left else { return }
        left = true
        UIApplication.shared.isIdleTimerDisabled = false
        SetkaCallRuntime.setActive(false)
        timer?.cancel()
        declineHandle?.cancel()
        keyExchange?.stop()
        let room = liveKitRoom
        Task {
            _ = await publishMembership(join: false)
            await room?.disconnect()
            status = .ended
        }
    }

    private func connect() async {
        guard let deviceID = clientProxy.deviceID else {
            status = .failed("Нет идентификатора устройства")
            return
        }
        let roomEncrypted = roomProxy.infoPublisher.value.isEncrypted
        let ownIdentity = "\(clientProxy.userID):\(deviceID)"
        if roomEncrypted {
            let provider = BaseKeyProvider(options: KeyProviderOptions(sharedKey: false, keyDerivationAlgorithm: .hkdf))
            keyProvider = provider
            encrypted = true
            if let joined = roomProxy as? JoinedRoomProxy {
                let exchange = joined.makeSetkaCallKeyExchange(deviceID: deviceID,
                                                               ownIdentity: ownIdentity,
                                                               voiceOnly: voiceOnly,
                                                               fetchRoomState: { [clientProxy, roomID] in
                                                                   let path = "/_matrix/client/v3/rooms/\(SetkaCallMatrixPath.encode(roomID))/state"
                                                                   return try? await clientProxy.executeAuthenticatedRequest(method: "GET", path: path, body: nil, contentType: nil).get()
                                                               },
                                                               applyKey: { [weak self] identity, index, bytes in
                                                                   Task { @MainActor in
                                                                       self?.applyKey(identity: identity, index: index, bytes: bytes)
                                                                   }
                                                               })
                keyExchange = exchange
                exchange.applyInitialKey()
                await exchange.start()
            }
        }
        do {
            let (url, jwt) = try await fetchLiveKitCredentials(deviceID: deviceID)
            let room = LiveKit.Room()
            liveKitRoom = room
            let options = keyProvider.map { RoomOptions(e2eeOptions: E2EEOptions(keyProvider: $0)) }
            try await room.connect(url: url, token: jwt, roomOptions: options)
            if let identity = room.localParticipant.identity?.stringValue {
                keyExchange?.setOwnIdentity(identity)
            }
            try await room.localParticipant.setMicrophone(enabled: true)
            if cameraOn {
                try await room.localParticipant.setCamera(enabled: true, captureOptions: CameraCaptureOptions(position: cameraPosition))
            }
            setSpeaker(speakerOn)
            status = .connected
            refreshTiles()
            startTimer()
            _ = await publishMembership(join: true)
        } catch {
            MXLog.error("Setka call failed: \(error)")
            keyExchange?.stop()
            await liveKitRoom?.disconnect()
            status = .failed(error.localizedDescription)
        }
    }

    private func applyKey(identity: String, index: Int, bytes: Data) {
        receivedKeys.removeAll { $0.identity == identity && $0.index == index }
        receivedKeys.append((identity, index, bytes))
        installKey(identity: identity, index: index, bytes: bytes)
    }

    private func installKey(identity: String, index: Int, bytes: Data) {
        keyProvider?.setKey(keyData: bytes, participantId: identity, index: Int32(index))
        let own = liveKitRoom?.localParticipant.identity?.stringValue
            ?? clientProxy.deviceID.map { "\(clientProxy.userID):\($0)" }
        if identity == own {
            keyProvider?.setCurrentKeyIndex(Int32(index))
        }
        liveKitRoom?.remoteParticipants.values.forEach { participant in
            let remote = participant.identity?.stringValue ?? ""
            let device = identity.split(separator: ":").last.map(String.init) ?? ""
            if remote != identity, remote.hasSuffix(device) {
                keyProvider?.setKey(keyData: bytes, participantId: remote, index: Int32(index))
            }
        }
    }

    private func startTimer() {
        timer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !self.left else { return }
                self.duration += 1
                let reconnecting = self.liveKitRoom?.connectionState == .reconnecting
                if self.reconnecting != reconnecting {
                    self.reconnecting = reconnecting
                }
                let quality = Self.qualityBars(self.liveKitRoom?.localParticipant.connectionQuality ?? .unknown)
                if self.quality != quality {
                    self.quality = quality
                }
                self.refreshTiles()
                let remoteCount = self.liveKitRoom?.remoteParticipants.count ?? 0
                if remoteCount == 0 {
                    self.aloneSeconds += 1
                } else {
                    self.aloneSeconds = 0
                    self.hadRemote = true
                    self.remoteGoneAt = nil
                }
                if self.aloneSeconds >= 600 {
                    self.leave()
                    return
                }
                if self.hadRemote, self.isDirect, remoteCount == 0 {
                    let goneAt = self.remoteGoneAt ?? Date()
                    self.remoteGoneAt = goneAt
                    if Date().timeIntervalSince(goneAt) > 2.5 {
                        self.leave()
                        return
                    }
                }
                if self.duration.isMultiple(of: 1800) {
                    _ = await self.publishMembership(join: true, ring: false)
                }
            }
        }
    }

    private func refreshTiles() {
        guard !isMinimized else { return }
        guard let room = liveKitRoom else { return }
        for item in receivedKeys {
            installKey(identity: item.identity, index: item.index, bytes: item.bytes)
        }
        applyVolumes(in: room)
        var list: [SetkaCallTile] = []
        let localIdentity = room.localParticipant.identity?.stringValue ?? "local"
        list.append(tile(id: localIdentity,
                         userID: clientProxy.userID,
                         name: names[clientProxy.userID] ?? title,
                         participant: room.localParticipant,
                         isLocal: true))
        ensureName(clientProxy.userID)
        for participant in room.remoteParticipants.values {
            let identity = participant.identity?.stringValue ?? participant.sid?.stringValue ?? "remote"
            let userID = SetkaCallMatrixPath.userID(fromLiveKitIdentity: identity)
            ensureName(userID)
            list.append(tile(id: identity,
                             userID: userID,
                             name: names[userID] ?? userID.replacingOccurrences(of: "@", with: "").split(separator: ":").first.map(String.init) ?? userID,
                             participant: participant,
                             isLocal: false))
        }
        tiles = list
        micOn = room.localParticipant.isMicrophoneEnabled()
        cameraOn = room.localParticipant.isCameraEnabled()
        screenShareOn = room.localParticipant.isScreenShareEnabled()
    }

    private func tile(id: String, userID: String, name: String, participant: Participant, isLocal: Bool) -> SetkaCallTile {
        let camera = publication(on: participant, source: .camera)
        let screen = publication(on: participant, source: .screenShareVideo)
        let cameraTrack = camera.flatMap { publication -> VideoTrack? in
            guard !publication.isMuted, let track = publication.track as? VideoTrack else { return nil }
            if !isLocal, let remote = publication as? RemoteTrackPublication, !remote.isSubscribed { return nil }
            return track
        }
        let screenTrack = screen.flatMap { publication -> VideoTrack? in
            guard !publication.isMuted, let track = publication.track as? VideoTrack else { return nil }
            return track
        }
        return SetkaCallTile(id: id,
                             name: names[userID] ?? name,
                             isLocal: isLocal,
                             micOn: participant.isMicrophoneEnabled(),
                             isSpeaking: participant.isSpeaking,
                             videoTrack: cameraTrack,
                             screenTrack: screenTrack,
                             volume: volumes[id] ?? 1,
                             userID: userID,
                             avatarURL: avatars[userID])
    }

    private static func qualityBars(_ quality: ConnectionQuality) -> Int {
        switch quality {
        case .lost:
            0
        case .poor:
            1
        case .good:
            2
        case .excellent, .unknown:
            3
        @unknown default:
            3
        }
    }

    private func publication(on participant: Participant, source: Track.Source) -> TrackPublication? {
        participant.trackPublications.values.first { $0.source == source }
    }

    private func applyVolumes(in room: LiveKit.Room) {
        for participant in room.remoteParticipants.values {
            guard let identity = participant.identity?.stringValue, let volume = volumes[identity] else { continue }
            for source in [Track.Source.microphone, .screenShareAudio] {
                guard let track = publication(on: participant, source: source)?.track as? RemoteAudioTrack else { continue }
                track.volume = volume
            }
        }
    }

    private func ensureName(_ userID: String) {
        guard names[userID] == nil else { return }
        names[userID] = userID
        Task {
            guard case let .success(member) = await roomProxy.getMember(userID: userID) else { return }
            let display = member.displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let display, !display.isEmpty {
                names[userID] = display
            }
            if let avatarURL = member.avatarURL {
                avatars[userID] = avatarURL
            }
            refreshTiles()
        }
    }

    private func fetchLiveKitCredentials(deviceID: String) async throws -> (String, String) {
        let userPath = SetkaCallMatrixPath.encode(clientProxy.userID)
        let openIDResult = await clientProxy.executeAuthenticatedRequest(method: "POST",
                                                                         path: "/_matrix/client/v3/user/\(userPath)/openid/request_token",
                                                                         body: Data("{}".utf8),
                                                                         contentType: "application/json")
        let openIDData = try openIDResult.get()
        let openID = try JSONSerialization.jsonObject(with: openIDData)
        let body = try JSONSerialization.data(withJSONObject: [
            "room": roomID,
            "openid_token": openID,
            "device_id": deviceID
        ])
        var request = URLRequest(url: SetkaServer.liveKitJWTServiceURL.appendingPathComponent("sfu/get"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let url = json["url"] as? String,
              let jwt = json["jwt"] as? String else {
            let details = String(data: data, encoding: .utf8) ?? ""
            throw SetkaCallMatrixPath.failure("JWT \(code): \(details.prefix(180))")
        }
        return (url, jwt)
    }

    @discardableResult
    private func publishMembership(join: Bool, ring: Bool = true) async -> Bool {
        guard let deviceID = clientProxy.deviceID else { return false }
        let stateKey = memberStateKey ?? "_\(clientProxy.userID)_\(deviceID)_m.call"
        memberStateKey = stateKey
        let content: Any = join ? [
            "application": "m.call",
            "call_id": "",
            "scope": "m.room",
            "device_id": deviceID,
            "expires": 3_600_000,
            "focus_active": ["type": "livekit", "focus_selection": "oldest_membership"],
            "foci_preferred": [[
                "type": "livekit",
                "livekit_alias": roomID,
                "livekit_service_url": SetkaServer.liveKitJWTServiceURL.absoluteString
            ]],
            "m.call.intent": voiceOnly ? "audio" : "video"
        ] : [String: Any]()
        guard let body = try? JSONSerialization.data(withJSONObject: content) else { return false }
        let path = "/_matrix/client/v3/rooms/\(SetkaCallMatrixPath.encode(roomID))/state/\(SetkaCallMatrixPath.encode("org.matrix.msc3401.call.member"))/\(SetkaCallMatrixPath.encode(stateKey))"
        let result = await clientProxy.executeAuthenticatedRequest(method: "PUT", path: path, body: body, contentType: "application/json")
        guard case let .success(data) = result else {
            MXLog.error("Setka call membership failed")
            return false
        }
        if join, ring, liveKitRoom?.remoteParticipants.isEmpty != false,
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let eventID = json["event_id"] as? String {
            await sendCallAlert(memberEventID: eventID)
        }
        return true
    }

    private func sendCallAlert(memberEventID: String) async {
        // Only a 1:1 uses `ring`, which the notification extension hands to CallKit.
        // A group stays `notification`, so it remains a normal "video chat started" push.
        let content: [String: Any] = [
            "notification_type": isDirect ? "ring" : "notification",
            "sender_ts": Int(Date().timeIntervalSince1970 * 1000),
            "lifetime": 30000,
            "m.mentions": ["room": true, "user_ids": [String]()],
            "m.relates_to": ["rel_type": "m.reference", "event_id": memberEventID]
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: content) else { return }
        let path = "/_matrix/client/v3/rooms/\(SetkaCallMatrixPath.encode(roomID))/send/\(SetkaCallMatrixPath.encode("org.matrix.msc4075.rtc.notification"))/setka-\(Int(Date().timeIntervalSince1970 * 1000))"
        let result = await clientProxy.executeAuthenticatedRequest(method: "PUT", path: path, body: body, contentType: "application/json")
        guard case let .success(data) = result,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let eventID = json["event_id"] as? String else { return }
        let listener = SDKListener { [weak self] senderID in
            Task { @MainActor in
                guard let self, senderID != self.clientProxy.userID, self.liveKitRoom?.remoteParticipants.isEmpty != false else { return }
                self.leave()
            }
        }
        if case let .success(handle) = roomProxy.subscribeToCallDeclineEvents(rtcNotificationEventID: eventID, listener: listener) {
            declineHandle = handle
        }
    }
}

enum SetkaCallMatrixPath {
    static func encode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    static func userID(fromLiveKitIdentity identity: String) -> String {
        guard let index = identity.lastIndex(of: ":") else { return identity }
        return String(identity[..<index])
    }

    static func failure(_ message: String) -> NSError {
        NSError(domain: "SetkaCall", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
