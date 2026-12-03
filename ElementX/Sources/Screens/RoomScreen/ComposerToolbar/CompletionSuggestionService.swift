//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation

private enum SuggestionTriggerRegex {
    /// Matches any string of characters after an @ or # that is not a whitespace
    static let atOrHash = /[@#]\S*/
    
    static let at: Character = "@"
    static let hash: Character = "#"
}

final class CompletionSuggestionService: CompletionSuggestionServiceProtocol {
    private let roomProxy: JoinedRoomProxyProtocol
    private let botCommandService: SetkaBotCommandService?
    private var canMentionAllUsers = false
    
    private(set) var suggestionsPublisher: AnyPublisher<[SuggestionItem], Never> = Empty().eraseToAnyPublisher()
    
    private let suggestionTriggerSubject = CurrentValueSubject<SuggestionTrigger?, Never>(nil)
    
    private var cancellables = Set<AnyCancellable>()
    
    init(roomProxy: JoinedRoomProxyProtocol,
         roomListPublisher: AnyPublisher<[RoomSummary], Never>,
         botAPI: SetkaAPIServiceProtocol? = nil,
         botCommandsPublisher: AnyPublisher<[SetkaBotCommand], Never>? = nil) {
        self.roomProxy = roomProxy
        
        let commandsPublisher: AnyPublisher<[SetkaBotCommand], Never>
        if let botCommandsPublisher {
            botCommandService = nil
            commandsPublisher = botCommandsPublisher
        } else if let botAPI {
            let service = SetkaBotCommandService.shared(roomProxy: roomProxy, api: botAPI)
            botCommandService = service
            commandsPublisher = service.commandsPublisher
        } else {
            botCommandService = nil
            commandsPublisher = Just([]).eraseToAnyPublisher()
        }
        
        suggestionsPublisher = suggestionTriggerSubject
            .combineLatest(roomProxy.membersPublisher, roomListPublisher, commandsPublisher)
            .map { [weak self, ownUserID = roomProxy.ownUserID] suggestionTrigger, members, roomSummaries, botCommands -> [SuggestionItem] in
                guard let self,
                      let suggestionTrigger else {
                    return []
                }
                
                switch suggestionTrigger.type {
                case .user:
                    return membersSuggestions(suggestionTrigger: suggestionTrigger, members: members, ownUserID: ownUserID)
                case .room:
                    return roomSuggestions(suggestionTrigger: suggestionTrigger, roomSummaries: roomSummaries)
                case .command:
                    return commandSuggestions(suggestionTrigger: suggestionTrigger, commands: botCommands)
                }
            }
            .debounceAndRemoveDuplicates(on: DispatchQueue.main) { [weak self] _ in
                switch self?.suggestionTriggerSubject.value?.type {
                case .command, .none:
                    return .milliseconds(0)
                default:
                    return .milliseconds(500)
                }
            }
        
        roomProxy.infoPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] roomInfo in
                self?.updateRoomInfo(roomInfo)
            }
            .store(in: &cancellables)
        
        updateRoomInfo(roomProxy.infoPublisher.value)
    }
    
    func processTextMessage(_ textMessage: String, selectedRange: NSRange) {
        setSuggestionTrigger(detectTriggerInText(textMessage, selectedRange: selectedRange))
    }
    
    func setSuggestionTrigger(_ suggestionTrigger: SuggestionTrigger?) {
        suggestionTriggerSubject.value = suggestionTrigger
    }
    
    // MARK: - Private
    
    private func updateRoomInfo(_ roomInfo: RoomInfoProxyProtocol) {
        if let powerLevels = roomProxy.infoPublisher.value.powerLevels {
            canMentionAllUsers = powerLevels.canOwnUserTriggerRoomNotification()
        }
    }
    
    private func membersSuggestions(suggestionTrigger: SuggestionTrigger,
                                    members: [RoomMemberProxyProtocol],
                                    ownUserID: String) -> [SuggestionItem] {
        var membersSuggestion = members
            .compactMap { member -> SuggestionItem? in
                guard member.userID != ownUserID,
                      member.membership == .join,
                      Self.shouldIncludeMember(userID: member.userID, displayName: member.displayName, searchText: suggestionTrigger.text) else {
                    return nil
                }
                return .init(suggestionType: .user(.init(id: member.userID, displayName: member.displayName, avatarURL: member.avatarURL)), range: suggestionTrigger.range, rawSuggestionText: suggestionTrigger.text)
            }
        
        if canMentionAllUsers,
           !roomProxy.infoPublisher.value.isDM,
           Self.shouldIncludeMember(userID: PillUtilities.atRoom, displayName: PillUtilities.everyone, searchText: suggestionTrigger.text) {
            membersSuggestion
                .insert(SuggestionItem(suggestionType: .allUsers(roomProxy.details.avatar), range: suggestionTrigger.range, rawSuggestionText: suggestionTrigger.text), at: 0)
        }
        
        return membersSuggestion
    }
    
    private func roomSuggestions(suggestionTrigger: SuggestionTrigger,
                                 roomSummaries: [RoomSummary]) -> [SuggestionItem] {
        roomSummaries
            .compactMap { roomSummary -> SuggestionItem? in
                guard let canonicalAlias = roomSummary.canonicalAlias,
                      Self.shouldIncludeRoom(roomName: roomSummary.name, roomAlias: canonicalAlias, searchText: suggestionTrigger.text) else {
                    return nil
                }
                
                return .init(suggestionType: .room(.init(id: roomSummary.id,
                                                         canonicalAlias: canonicalAlias,
                                                         name: roomSummary.name,
                                                         avatar: roomSummary.avatar)),
                             range: suggestionTrigger.range, rawSuggestionText: suggestionTrigger.text)
            }
    }
    
    private func commandSuggestions(suggestionTrigger: SuggestionTrigger,
                                    commands: [SetkaBotCommand]) -> [SuggestionItem] {
        commands
            .filter { Self.shouldIncludeCommand($0, searchText: suggestionTrigger.text) }
            .sorted { $0.command.localizedStandardCompare($1.command) == .orderedAscending }
            .map { command in
                SuggestionItem(suggestionType: .command(command),
                               range: suggestionTrigger.range,
                               rawSuggestionText: suggestionTrigger.text)
            }
    }
    
    private func detectTriggerInText(_ text: String, selectedRange: NSRange) -> SuggestionTrigger? {
        if let slashTrigger = detectSlashCommand(in: text, selectedRange: selectedRange) {
            return slashTrigger
        }
        
        let matches = text.matches(of: SuggestionTriggerRegex.atOrHash)
        let match = matches.first { matchResult in
            let lowerBound = matchResult.range.lowerBound.utf16Offset(in: matchResult.base)
            let upperBound = matchResult.range.upperBound.utf16Offset(in: matchResult.base)
            return selectedRange.location >= lowerBound
                && selectedRange.location <= upperBound
                && selectedRange.length <= upperBound - lowerBound
        }
        
        guard let match else {
            return nil
        }
        
        var suggestionText = String(text[match.range])
        let firstChar = suggestionText.removeFirst()
        
        switch firstChar {
        case SuggestionTriggerRegex.at:
            return .init(type: .user, text: suggestionText, range: NSRange(match.range, in: text))
        case SuggestionTriggerRegex.hash:
            return .init(type: .room, text: suggestionText, range: NSRange(match.range, in: text))
        default:
            return nil
        }
    }
    
    private func detectSlashCommand(in text: String, selectedRange: NSRange) -> SuggestionTrigger? {
        let nsText = text as NSString
        let length = nsText.length
        guard length > 0 else { return nil }
        
        let cursor = min(max(selectedRange.location, 0), length)
        var lineStart = 0
        nsText.getLineStart(&lineStart, end: nil, contentsEnd: nil, for: NSRange(location: cursor, length: 0))
        
        var tokenStart = lineStart
        while tokenStart < length {
            let character = nsText.character(at: tokenStart)
            if let scalar = UnicodeScalar(character), CharacterSet.whitespaces.contains(scalar) {
                tokenStart += 1
            } else {
                break
            }
        }
        
        guard tokenStart < length, nsText.character(at: tokenStart) == 47 else { return nil }
        
        var tokenEnd = tokenStart + 1
        while tokenEnd < length {
            let character = nsText.character(at: tokenEnd)
            if let scalar = UnicodeScalar(character), CharacterSet.whitespacesAndNewlines.contains(scalar) {
                break
            }
            tokenEnd += 1
        }
        
        guard cursor >= tokenStart, cursor <= tokenEnd else { return nil }
        
        let range = NSRange(location: tokenStart, length: tokenEnd - tokenStart)
        let raw = nsText.substring(with: range)
        let commandText = raw.hasPrefix("/") ? String(raw.dropFirst()) : raw
        return SuggestionTrigger(type: .command, text: commandText, range: range)
    }
    
    private static func shouldIncludeCommand(_ command: SetkaBotCommand, searchText: String) -> Bool {
        guard !searchText.isEmpty else { return true }
        if command.command.localizedStandardContains(searchText) {
            return true
        }
        if let description = command.description, description.localizedStandardContains(searchText) {
            return true
        }
        return false
    }
    
    private static func shouldIncludeMember(userID: String, displayName: String?, searchText: String) -> Bool {
        // If the search text is empty give back all the results
        guard !searchText.isEmpty else {
            return true
        }
        let containedInUserID = userID.localizedStandardContains(searchText)
        
        let containedInDisplayName: Bool
        if let displayName {
            containedInDisplayName = displayName.localizedStandardContains(searchText)
        } else {
            containedInDisplayName = false
        }
        
        return containedInUserID || containedInDisplayName
    }
    
    private static func shouldIncludeRoom(roomName: String, roomAlias: String, searchText: String) -> Bool {
        // If the search text is empty give back all the results
        guard !searchText.isEmpty else {
            return true
        }
        return roomName.localizedStandardContains(searchText) || roomAlias.localizedStandardContains(searchText)
    }
}

extension PillUtilities {
    static var everyone: String {
        L10n.commonEveryone
    }
}
