//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation

/// App-layer Setka Lite coordinator (Android parity MVP without Rust event-import FFI).
@MainActor
final class SetkaLiteCoordinator: ObservableObject {
    @Published private(set) var isAvailable = false
    @Published private(set) var isEnabled = false
    @Published private(set) var showSuggestion = false
    @Published private(set) var syncPhase: SetkaLiteSyncPhase = .idle
    @Published private(set) var syncProgress: Double = 0
    @Published private(set) var lastProbe: SetkaLiteProbeResult?

    private let api: SetkaLiteAPIClient
    private let appSettings: AppSettings
    private let isSetkaSession: Bool
    private var syncTask: Task<Void, Never>?

    init(clientProxy: ClientProxyProtocol, appSettings: AppSettings) {
        api = SetkaLiteAPIClient(clientProxy: clientProxy)
        self.appSettings = appSettings
        isSetkaSession = SetkaServer.isSetkaHomeserver(clientProxy.userIDServerName)
        isEnabled = appSettings.setkaLiteEnabled

        if isSetkaSession {
            Task { await refreshAvailabilityAndProbe() }
        }
    }

    func setEnabled(_ enabled: Bool) {
        guard isSetkaSession else { return }
        appSettings.setkaLiteEnabled = enabled
        isEnabled = enabled
        if enabled {
            appSettings.setkaLiteSuggestionDismissed = true
            showSuggestion = false
            startSync()
        } else {
            syncTask?.cancel()
            syncPhase = .idle
            syncProgress = 0
        }
    }

    func dismissSuggestion() {
        appSettings.setkaLiteSuggestionDismissed = true
        showSuggestion = false
    }

    func startSync() {
        guard isSetkaSession, isEnabled else { return }
        syncTask?.cancel()
        syncTask = Task { await runSync() }
    }

    func refreshAvailabilityAndProbe() async {
        guard isSetkaSession else { return }
        syncPhase = .checking
        switch await api.fetchConfig() {
        case .success:
            isAvailable = true
        case .failure:
            isAvailable = false
            syncPhase = .idle
            return
        }

        if case .success(let probe) = await api.probe() {
            lastProbe = probe
            showSuggestion = isAvailable
                && !isEnabled
                && !appSettings.setkaLiteSuggestionDismissed
                && probe.suggestsLite
        }

        syncPhase = .idle
        if isEnabled {
            startSync()
        }
    }

    private func runSync() async {
        syncPhase = .rooms
        syncProgress = 0.05

        var rooms: [SetkaLiteRoomSummary] = []
        var since: String?
        var config = SetkaLiteConfig()
        if case .success(let remote) = await api.fetchConfig() {
            config = remote
        }

        repeat {
            guard !Task.isCancelled else { return }
            switch await api.fetchRooms(limit: config.maxRoomsPerPage, since: since) {
            case .success(let page):
                rooms.append(contentsOf: page.rooms)
                since = page.nextSince
                if !page.hasMore { break }
            case .failure(let error):
                syncPhase = .failed(error.localizedDescription)
                return
            }
            try? await Task.sleep(for: .milliseconds(config.pageDelayMs))
        } while since != nil

        syncPhase = .events
        let cacheDirectory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appending(path: "setka-lite/events", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: cacheDirectory ?? URL(fileURLWithPath: "/tmp"), withIntermediateDirectories: true)

        for (index, room) in rooms.enumerated() {
            guard !Task.isCancelled else { return }
            syncProgress = 0.1 + 0.8 * (Double(index) / Double(max(rooms.count, 1)))
            var before: String?
            for _ in 0..<config.maxEventPagesPerRoom {
                switch await api.fetchRoomEvents(roomID: room.roomID, limit: config.maxEventsPerPage, before: before) {
                case .success(let page):
                    if let cacheDirectory {
                        let file = cacheDirectory.appending(path: "\(room.roomID.stableHash).json")
                        if let data = try? JSONEncoder().encode(page.events) {
                            try? data.write(to: file, options: .atomic)
                        }
                    }
                    before = page.prevToken
                    if !page.hasMore { break }
                case .failure:
                    break
                }
                try? await Task.sleep(for: .milliseconds(config.pageDelayMs))
            }
        }

        syncPhase = .done
        syncProgress = 1
    }
}

private extension String {
    var stableHash: String {
        String(abs(hashValue))
    }
}
