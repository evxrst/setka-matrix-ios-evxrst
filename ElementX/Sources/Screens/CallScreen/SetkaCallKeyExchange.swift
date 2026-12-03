//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import MatrixRustSDK

/// MatrixRTC media keys, the same exchange Android's native call speaks.
/// Keys travel as encrypted to-device events; the Rust widget driver does the Olm wrapping.
@MainActor
final class SetkaCallKeyExchange: WidgetCapabilitiesProvider {
    /// Read from the widget driver's capability callback, which is not on the main actor.
    nonisolated(unsafe) private let room: RoomProtocol
    nonisolated(unsafe) private let deviceID: String
    private let roomID: String
    private let voiceOnly: Bool
    private let fetchRoomState: () async -> Data?
    private let applyKey: @Sendable (String, Int, Data) -> Void

    private var ownIdentity: String
    private var widgetID = ""
    private var driver: WidgetDriverAndHandle?
    private var readTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?

    private var keyIndex = 0
    private var key: Data = {
        var data = Data(count: 16)
        data.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        return data
    }()

    private var keyCreatedAt = Date()
    private var sharedWith = Set<String>()

    init(room: RoomProtocol,
         deviceID: String,
         roomID: String,
         ownIdentity: String,
         voiceOnly: Bool,
         fetchRoomState: @escaping () async -> Data?,
         applyKey: @escaping @Sendable (String, Int, Data) -> Void) {
        self.room = room
        self.deviceID = deviceID
        self.roomID = roomID
        self.ownIdentity = ownIdentity
        self.voiceOnly = voiceOnly
        self.fetchRoomState = fetchRoomState
        self.applyKey = applyKey
    }

    func setOwnIdentity(_ identity: String) {
        guard identity != ownIdentity else { return }
        ownIdentity = identity
        applyKey(identity, keyIndex, key)
    }

    func applyInitialKey() {
        applyKey(ownIdentity, keyIndex, key)
    }

    func start() async {
        guard let matrixRoom = room as? Room else {
            MXLog.error("Setka call keys: room handle is not a Matrix room")
            return
        }
        let createdWidgetID = UUID().uuidString
        do {
            let intent = try await matrixRoom.joinCallIntent(voiceOnly: voiceOnly)
            let settings = try await newVirtualElementCallWidget(props: .init(elementCallUrl: SetkaServer.liveKitJWTServiceURL.absoluteString,
                                                                              widgetId: createdWidgetID,
                                                                              parentUrl: nil,
                                                                              fontScale: nil,
                                                                              font: nil,
                                                                              encryption: .perParticipantKeys,
                                                                              posthogUserId: nil,
                                                                              posthogApiHost: nil,
                                                                              posthogApiKey: nil,
                                                                              rageshakeSubmitUrl: nil,
                                                                              sentryDsn: nil,
                                                                              sentryEnvironment: nil),
                                                                 config: .init(intent: intent))
            widgetID = createdWidgetID
            driver = try makeWidgetDriver(settings: settings)
        } catch {
            MXLog.error("Setka call keys: widget driver failed: \(error)")
            return
        }
        guard let driver else { return }
        let handle = driver.handle
        readTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let message = await handle.recv() else { return }
                await self?.handleIncoming(message)
            }
        }
        Task {
            await driver.driver.run(room: matrixRoom, capabilitiesProvider: self)
        }
        await send(request(api: "fromWidget", action: "supported_api_versions", data: [:]))
        await send(request(api: "fromWidget", action: "content_loaded", data: [:]))
        pollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                await self?.distribute()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    func stop() {
        pollTask?.cancel()
        readTask?.cancel()
        pollTask = nil
        readTask = nil
        driver = nil
    }

    nonisolated func acquireCapabilities(capabilities: WidgetCapabilities) -> WidgetCapabilities {
        getElementCallRequiredPermissions(ownUserId: room.ownUserId(), ownDeviceId: deviceID)
    }

    private func handleIncoming(_ message: String) async {
        guard let data = message.data(using: .utf8),
              var json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["api"] as? String == "toWidget" else { return }
        let action = json["action"] as? String ?? ""
        switch action {
        case "capabilities":
            json["response"] = ["capabilities": [
                "org.matrix.msc3819.send.to_device:io.element.call.encryption_keys",
                "org.matrix.msc3819.receive.to_device:io.element.call.encryption_keys"
            ]]
            await send(json)
        case "send_to_device":
            if let payload = json["data"] as? [String: Any] {
                onToDevice(payload)
            }
            json["response"] = [String: Any]()
            await send(json)
        case "notify_capabilities", "update_state", "send_event", "update_turn_servers":
            json["response"] = [String: Any]()
            await send(json)
        default:
            break
        }
    }

    private func onToDevice(_ data: [String: Any]) {
        guard data["type"] as? String == "io.element.call.encryption_keys",
              let sender = data["sender"] as? String, !sender.isEmpty,
              let content = data["content"] as? [String: Any],
              content["room_id"] as? String == roomID,
              let keys = content["keys"] as? [String: Any],
              let index = keys["index"] as? Int, index >= 0,
              let base64 = keys["key"] as? String,
              let member = content["member"] as? [String: Any],
              let device = member["claimed_device_id"] as? String, !device.isEmpty,
              let bytes = Data(base64Encoded: base64) else { return }
        applyKey("\(sender):\(device)", index, bytes)
    }

    private func distribute() async {
        let members = await fetchMembers()
        let left = sharedWith.contains { !members.contains($0) }
        let joined = members.subtracting(sharedWith)
        if left {
            sharedWith.formIntersection(members)
            await rotateAndSend(members)
        } else if !joined.isEmpty {
            if sharedWith.isEmpty || Date().timeIntervalSince(keyCreatedAt) < 10 {
                await sendKey(to: joined, index: keyIndex, bytes: key)
                sharedWith.formUnion(joined)
            } else {
                await rotateAndSend(members)
            }
        }
    }

    private func rotateAndSend(_ targets: Set<String>) async {
        let newIndex = (keyIndex + 1) % 256
        var newKey = Data(count: 16)
        _ = newKey.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        await sendKey(to: targets, index: newIndex, bytes: newKey)
        sharedWith = targets
        try? await Task.sleep(for: .seconds(1))
        keyIndex = newIndex
        key = newKey
        keyCreatedAt = Date()
        applyKey(ownIdentity, keyIndex, key)
    }

    private func sendKey(to targets: Set<String>, index: Int, bytes: Data) async {
        guard !targets.isEmpty else { return }
        let userID = room.ownUserId()
        let content: [String: Any] = [
            "keys": ["index": index, "key": bytes.base64EncodedString()],
            "room_id": roomID,
            "member": ["claimed_device_id": deviceID, "id": "\(userID):\(deviceID)"],
            "session": ["call_id": "", "application": "m.call", "scope": "m.room"],
            "sent_ts": Int(Date().timeIntervalSince1970 * 1000)
        ]
        var messages: [String: Any] = [:]
        for target in targets {
            let parts = target.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            var perDevice = messages[parts[0]] as? [String: Any] ?? [:]
            perDevice[parts[1]] = content
            messages[parts[0]] = perDevice
        }
        let data: [String: Any] = ["type": "io.element.call.encryption_keys", "encrypted": true, "messages": messages]
        await send(request(api: "fromWidget", action: "send_to_device", data: data))
    }

    private func fetchMembers() async -> Set<String> {
        guard let data = await fetchRoomState(),
              let events = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return sharedWith }
        var result = Set<String>()
        for event in events {
            guard event["type"] as? String == "org.matrix.msc3401.call.member",
                  let content = event["content"] as? [String: Any], !content.isEmpty,
                  let sender = event["sender"] as? String, !sender.isEmpty else { continue }
            var device = content["device_id"] as? String ?? ""
            if device.isEmpty, let stateKey = event["state_key"] as? String {
                let trimmed = stateKey.drop(while: { $0 == "_" }).replacingOccurrences(of: "_m.call", with: "")
                device = trimmed.split(separator: "_").last.map(String.init) ?? ""
            }
            guard !device.isEmpty, ownIdentity != "\(sender):\(device)" else { continue }
            result.insert("\(sender)|\(device)")
        }
        return result
    }

    private func request(api: String, action: String, data: [String: Any]) -> [String: Any] {
        ["api": api, "widgetId": widgetID, "requestId": UUID().uuidString, "action": action, "data": data]
    }

    private func send(_ json: [String: Any]) async {
        guard let driver, let data = try? JSONSerialization.data(withJSONObject: json),
              let text = String(data: data, encoding: .utf8) else { return }
        _ = await driver.handle.send(msg: text)
    }
}
