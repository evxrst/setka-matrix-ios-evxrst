//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation
import MatrixRustSDK

final class SetkaBotCommandService {
    private static let lock = NSLock()
    private static var instances: [String: SetkaBotCommandService] = [:]

    static func shared(roomProxy: JoinedRoomProxyProtocol, api: SetkaAPIServiceProtocol) -> SetkaBotCommandService {
        lock.lock()
        defer { lock.unlock() }
        if let existing = instances[roomProxy.id] {
            return existing
        }
        let created = SetkaBotCommandService(roomProxy: roomProxy, api: api)
        instances[roomProxy.id] = created
        return created
    }

    static func commands(forRoomID roomID: String) -> [SetkaBotCommand] {
        lock.lock()
        defer { lock.unlock() }
        return instances[roomID]?.commandsSubject.value ?? []
    }

    static func commandsPublisher(forRoomID roomID: String) -> AnyPublisher<[SetkaBotCommand], Never> {
        lock.lock()
        let instance = instances[roomID]
        lock.unlock()
        guard let instance else {
            return Just([]).eraseToAnyPublisher()
        }
        return instance.commandsPublisher
    }

    private let roomProxy: JoinedRoomProxyProtocol
    private let api: SetkaAPIServiceProtocol
    private let commandsSubject = CurrentValueSubject<[SetkaBotCommand], Never>([])
    private var fetchTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    private var fetchGeneration = 0
    private var apiCommands: [SetkaBotCommand] = []
    private var ingestedCommands: [SetkaBotCommand] = []

    var commandsPublisher: AnyPublisher<[SetkaBotCommand], Never> {
        commandsSubject.eraseToAnyPublisher()
    }

    private init(roomProxy: JoinedRoomProxyProtocol, api: SetkaAPIServiceProtocol) {
        self.roomProxy = roomProxy
        self.api = api

        roomProxy.membersPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] members in
                self?.refresh(members: members)
            }
            .store(in: &cancellables)

        Task { await roomProxy.updateMembers() }
        refresh(members: roomProxy.membersPublisher.value)
    }

    func ingestCommands(from text: String, senderID: String, senderName: String?) {
        let tokens = SetkaBotCommandLink.slashTokens(in: text)
        let senderIsBot = SetkaBotIdentity.isBotUserID(senderID) || SetkaBotIdentity.isServiceNotifications(senderID)
        guard !tokens.isEmpty, senderIsBot || tokens.count >= 3 else { return }

        let avatarURL = roomProxy.membersPublisher.value.first { $0.userID == senderID }?.avatarURL
        let discovered = tokens.map {
            SetkaBotCommand(botUserID: senderID,
                            botDisplayName: senderName,
                            command: $0,
                            description: nil,
                            botAvatarURL: avatarURL)
        }
        mergeIngested(discovered)
    }

    private func mergeIngested(_ discovered: [SetkaBotCommand]) {
        var seen = Set(ingestedCommands.map(\.id))
        var changed = false
        for command in discovered where seen.insert(command.id).inserted {
            ingestedCommands.append(command)
            changed = true
        }
        if changed {
            publish()
        }
    }

    private func refresh(members: [RoomMemberProxyProtocol]) {
        fetchTask?.cancel()
        fetchGeneration += 1
        let generation = fetchGeneration

        let bots = candidateBots(from: members)
        guard !bots.isEmpty else {
            apiCommands = []
            publish()
            return
        }

        if ProcessInfo.isRunningTests || ProcessInfo.isXcodePreview {
            publish()
            return
        }

        fetchTask = Task { [weak self] in
            guard let self else { return }
            var collected: [SetkaBotCommand] = []
            collected.reserveCapacity(bots.count * 8)

            for bot in bots {
                if Task.isCancelled { return }
                switch await api.getBotCommands(botUserID: bot.userID) {
                case .success(let commands):
                    collected.append(contentsOf: commands.map {
                        SetkaBotCommand(botUserID: bot.userID,
                                        botDisplayName: bot.displayName,
                                        command: $0.command,
                                        description: $0.description,
                                        botAvatarURL: bot.avatarURL)
                    })
                case .failure(let error):
                    MXLog.error("Failed loading bot commands for \(bot.userID): \(error)")
                }
            }

            guard generation == fetchGeneration, !Task.isCancelled else { return }
            let snapshot = collected
            await MainActor.run {
                guard generation == self.fetchGeneration else { return }
                self.apiCommands = snapshot
                self.publish()
            }
        }
    }

    private func candidateBots(from members: [RoomMemberProxyProtocol]) -> [(userID: String, displayName: String?, avatarURL: URL?)] {
        let joined = members.filter { $0.membership == .join && $0.userID != roomProxy.ownUserID }
        let identityBots = joined.filter {
            !SetkaBotIdentity.isServiceNotifications($0.userID) && SetkaBotIdentity.isBot($0)
        }

        if !identityBots.isEmpty {
            return identityBots.prefix(8).map { (userID: $0.userID, displayName: $0.displayName, avatarURL: $0.avatarURL) }
        }

        // Avoid probing every member of a large room; 1:1 chats only need the other user.
        guard joined.count <= 2 else { return [] }

        var candidates: [(userID: String, displayName: String?, avatarURL: URL?)] = joined
            .filter { !SetkaBotIdentity.isServiceNotifications($0.userID) }
            .prefix(2)
            .map { (userID: $0.userID, displayName: $0.displayName, avatarURL: $0.avatarURL) }

        if candidates.isEmpty {
            candidates = roomProxy.infoPublisher.value.heroes
                .map { (userID: $0.userId, displayName: $0.displayName, avatarURL: $0.avatarUrl.flatMap(URL.init(string:))) }
                .filter { $0.userID != roomProxy.ownUserID && !SetkaBotIdentity.isServiceNotifications($0.userID) }
        }

        return candidates
    }

    private func publish() {
        var merged: [SetkaBotCommand] = []
        var seen = Set<String>()
        for command in apiCommands + ingestedCommands where seen.insert(command.id).inserted {
            merged.append(command)
        }
        commandsSubject.send(merged.sorted {
            $0.command.localizedStandardCompare($1.command) == .orderedAscending
        })
    }
}

private extension SetkaBotCommand {
    var id: String {
        "\(botUserID.lowercased())/\(command.lowercased())"
    }
}
