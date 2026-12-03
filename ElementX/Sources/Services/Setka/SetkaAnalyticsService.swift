//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum SetkaAnalyticsEvents {
    static let sessionActive = "session.active"
    static let loginSkeySilentSuccess = "login.skey.silent_success"
    static let loginSkeySilentFailed = "login.skey.silent_failed"
    static let skeyEnabled = "skey.enabled"
    static let skeyDisabled = "skey.disabled"
    static let plusCheckoutStarted = "plus.checkout_started"
    static let plusPaymentPaid = "plus.payment_paid"
    static let plusSubscriptionActivated = "plus.subscription_activated"
    static let channelPublished = "channel.published"
    static let channelDiscoveryViewed = "channel.discovery_viewed"
    static let screenViewed = "screen.viewed"
}

@MainActor
final class SetkaAnalyticsService {
    private struct PendingEvent {
        let eventName: String
        let properties: [String: String]
        let timestamp: Int64
    }

    private struct CaptureRequest: Encodable {
        let platform: String
        let appVersion: String
        let events: [CaptureEvent]

        enum CodingKeys: String, CodingKey {
            case platform
            case appVersion = "app_version"
            case events
        }
    }

    private struct CaptureEvent: Encodable {
        let eventName: String
        let properties: [String: String]
        let ts: Int64

        enum CodingKeys: String, CodingKey {
            case eventName = "event_name"
            case properties
            case ts
        }
    }

    private let clientProxy: ClientProxyProtocol
    private let isEnabled: Bool
    private var pendingEvents: [PendingEvent] = []
    private var flushTask: Task<Void, Never>?

    private static let flushDelayNanoseconds: UInt64 = 10_000_000_000
    private static let maxBatchSize = 25
    private static let platform = "ios"

    init(clientProxy: ClientProxyProtocol) {
        self.clientProxy = clientProxy
        isEnabled = SetkaServer.isSetkaHomeserver(clientProxy.userIDServerName)
    }

    func trackEvent(_ eventName: String, properties: [String: String] = [:]) {
        guard isEnabled else { return }
        pendingEvents.append(PendingEvent(eventName: eventName,
                                          properties: properties,
                                          timestamp: Int64(Date().timeIntervalSince1970 * 1000)))
        if pendingEvents.count >= Self.maxBatchSize {
            Task { await flush() }
        } else {
            scheduleFlush()
        }
    }

    func trackSession() {
        trackEvent(SetkaAnalyticsEvents.sessionActive)
        Task { await flush() }
    }

    func flush() async {
        flushTask?.cancel()
        flushTask = nil
        guard !pendingEvents.isEmpty else { return }

        let batch = Array(pendingEvents.prefix(Self.maxBatchSize))
        pendingEvents.removeFirst(min(batch.count, pendingEvents.count))

        let request = CaptureRequest(platform: Self.platform,
                                     appVersion: InfoPlistReader.main.bundleShortVersionString,
                                     events: batch.map { CaptureEvent(eventName: $0.eventName,
                                                                      properties: $0.properties,
                                                                      ts: $0.timestamp) })

        do {
            let body = try JSONEncoder().encode(request)
            switch await clientProxy.executeAuthenticatedRequest(method: "POST",
                                                                 path: "/_matrix/client/v3/setka/analytics/capture",
                                                                 body: body,
                                                                 contentType: "application/json") {
            case .success:
                break
            case .failure(let error):
                MXLog.error("Setka analytics server sync failed: \(error)")
                pendingEvents.insert(contentsOf: batch, at: 0)
            }
        } catch {
            MXLog.error("Setka analytics encode failed: \(error)")
            pendingEvents.insert(contentsOf: batch, at: 0)
        }
    }

    private func scheduleFlush() {
        guard flushTask == nil else { return }
        flushTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.flushDelayNanoseconds)
            await self?.flush()
        }
    }
}
