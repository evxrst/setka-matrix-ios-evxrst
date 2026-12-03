//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import Synchronization

/// Owns the local HTTP CONNECT proxy and exposes its URL to Matrix SDK and URLSession clients.
enum SetkaTrafficProxyService {
    private struct State {
        var proxy: SetkaLocalHTTPProxy?
        var metrics = SetkaTrafficMetrics()
        var lastMetricsLog = ContinuousClock.now
        var proxyURLString: String?
    }

    private static let state = Mutex(State())
    private static let preferenceKey = "setkaMicroPacketModeEnabled"

    static var isActive: Bool {
        state.withLock { $0.proxy != nil }
    }

    static var proxyURLString: String? {
        state.withLock(\.proxyURLString)
    }

    static var connectionProxyDictionary: [String: Any]? {
        guard isActive,
              let proxyURLString,
              let url = URL(string: proxyURLString),
              let host = url.host,
              let port = url.port else {
            return nil
        }

        return [kCFNetworkProxiesHTTPEnable as String: 1,
                kCFNetworkProxiesHTTPProxy as String: host,
                kCFNetworkProxiesHTTPPort as String: port]
    }

    static func isEnabled(in store: UserDefaultsProtocol) -> Bool {
        store.object(forKey: preferenceKey) as? Bool ?? false
    }

    static func startIfEnabled(in store: UserDefaultsProtocol) {
        guard isEnabled(in: store) else { return }
        startSynchronously()
    }

    static func applyUserPreference(enabled: Bool) {
        if enabled {
            startSynchronously()
        } else {
            stop()
        }
    }

    static func start() async {
        let alreadyRunning = state.withLock { $0.proxy != nil }
        guard !alreadyRunning else { return }

        let shaper = SetkaTrafficShaper()
        let proxy = SetkaLocalHTTPProxy(shaper: shaper) { byteCount in
            recordBytesRelayed(byteCount)
        } connectHandler: {
            recordConnection()
        }

        do {
            try await proxy.start()
        } catch {
            MXLog.error("Setka traffic proxy failed to start: \(error)")
            return
        }

        state.withLock { lockedState in
            lockedState.proxy = proxy
            lockedState.proxyURLString = proxy.proxyURLString
        }

        MXLog.info("Setka traffic proxy listening")
    }

    /// Blocks the caller until the proxy is ready. Used during app/extension bootstrap.
    static func startSynchronously() {
        let alreadyRunning = state.withLock { $0.proxy != nil }
        guard !alreadyRunning else { return }

        let semaphore = DispatchSemaphore(value: 0)
        Task {
            await start()
            semaphore.signal()
        }
        semaphore.wait()
    }

    static func stop() {
        state.withLock { lockedState in
            lockedState.proxy?.stop()
            lockedState.proxy = nil
            lockedState.proxyURLString = nil
            logMetricsIfNeeded(force: true, metrics: &lockedState.metrics, lastMetricsLog: &lockedState.lastMetricsLog)
        }
    }

    private static func recordBytesRelayed(_ byteCount: Int) {
        state.withLock { lockedState in
            lockedState.metrics.bytesRelayed &+= UInt64(byteCount)
            logMetricsIfNeeded(force: false,
                               metrics: &lockedState.metrics,
                               lastMetricsLog: &lockedState.lastMetricsLog)
        }
    }

    private static func recordConnection() {
        state.withLock { lockedState in
            lockedState.metrics.connectCount &+= 1
        }
    }

    private static func logMetricsIfNeeded(force: Bool,
                                           metrics: inout SetkaTrafficMetrics,
                                           lastMetricsLog: inout ContinuousClock.Instant) {
        let now = ContinuousClock.now
        let elapsed = lastMetricsLog.duration(to: now)
        guard force || elapsed >= .seconds(60) else { return }

        lastMetricsLog = now
        MXLog.info("Setka traffic shaper relayed \(metrics.bytesRelayed) bytes across \(metrics.connectCount) connections")
    }
}
