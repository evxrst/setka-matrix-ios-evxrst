//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import Foundation
import SwiftUI

extension Notification.Name {
    /// Posted from the Chats tab bar menu; the home screen owns the editor sheet.
    static let setkaShowChatFoldersEditor = Notification.Name("setkaShowChatFoldersEditor")
}

struct SetkaChatFolder: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    var title: String
    var includedRoomIDs: [String]
    var excludedRoomIDs: [String]
    var isDefaultAll: Bool

    init(id: UUID = UUID(),
         title: String,
         includedRoomIDs: [String] = [],
         excludedRoomIDs: [String] = [],
         isDefaultAll: Bool = false) {
        self.id = id
        self.title = title
        self.includedRoomIDs = includedRoomIDs
        self.excludedRoomIDs = excludedRoomIDs
        self.isDefaultAll = isDefaultAll
    }
}

@MainActor
final class SetkaChatFoldersStore: ObservableObject {
    static let shared = SetkaChatFoldersStore()

    @Published private(set) var folders: [SetkaChatFolder]
    @Published private(set) var selectedFolderID: UUID

    private let defaultsKey = "setka.chatFolders.v2"
    private let selectedFolderDefaultsKey = "setka.chatFolders.selected.v2"
    private let defaults = UserDefaults.standard

    private init() {
        var resolvedFolders = Self.loadFromDefaults(defaults: defaults, key: defaultsKey) ?? Self.defaultFolders
        if resolvedFolders.isEmpty {
            resolvedFolders = Self.defaultFolders
        }
        folders = resolvedFolders
        selectedFolderID = defaults.string(forKey: selectedFolderDefaultsKey)
            .flatMap(UUID.init(uuidString:))
            ?? resolvedFolders[0].id
        ensureSelectionIsValid()
    }

    var selectedFolder: SetkaChatFolder {
        folders.first(where: { $0.id == selectedFolderID }) ?? folders[0]
    }

    func select(folderID: UUID) {
        guard folders.contains(where: { $0.id == folderID }) else { return }
        selectedFolderID = folderID
        defaults.set(folderID.uuidString, forKey: selectedFolderDefaultsKey)
    }

    func move(from source: IndexSet, to destination: Int) {
        folders.move(fromOffsets: source, toOffset: destination)
        keepAllFolderFirst()
        save()
    }

    func rename(folderID: UUID, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = folders.firstIndex(where: { $0.id == folderID }) else { return }
        folders[index].title = trimmed
        save()
    }

    func remove(folderID: UUID) {
        guard folders.count > 1,
              let folder = folders.first(where: { $0.id == folderID }),
              !folder.isDefaultAll else { return }
        folders.removeAll { $0.id == folderID }
        ensureSelectionIsValid()
        save()
    }

    @discardableResult
    func addFolder(title: String) -> UUID? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let folder = SetkaChatFolder(title: trimmed)
        folders.append(folder)
        select(folderID: folder.id)
        save()
        return folder.id
    }

    func updateIncludedRoomIDs(folderID: UUID, roomIDs: [String]) {
        guard let index = folders.firstIndex(where: { $0.id == folderID }) else { return }
        folders[index].includedRoomIDs = roomIDs
        save()
    }

    func updateExcludedRoomIDs(folderID: UUID, roomIDs: [String]) {
        guard let index = folders.firstIndex(where: { $0.id == folderID }) else { return }
        folders[index].excludedRoomIDs = roomIDs
        save()
    }

    func resetDefaults() {
        folders = Self.defaultFolders
        selectedFolderID = folders[0].id
        save()
    }

    func rooms(in folder: SetkaChatFolder, from rooms: [HomeScreenRoom]) -> [HomeScreenRoom] {
        if folder.isDefaultAll {
            return rooms
        }

        let included = Set(folder.includedRoomIDs)
        let excluded = Set(folder.excludedRoomIDs)
        return rooms.filter { room in
            included.contains(room.id) && !excluded.contains(room.id)
        }
    }

    private func ensureSelectionIsValid() {
        if !folders.contains(where: { $0.id == selectedFolderID }) {
            selectedFolderID = folders[0].id
        }
        defaults.set(selectedFolderID.uuidString, forKey: selectedFolderDefaultsKey)
    }

    private func keepAllFolderFirst() {
        guard let allIndex = folders.firstIndex(where: \.isDefaultAll), allIndex != 0 else { return }
        let allFolder = folders.remove(at: allIndex)
        folders.insert(allFolder, at: 0)
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(folders) else { return }
        defaults.set(data, forKey: defaultsKey)
        defaults.set(selectedFolderID.uuidString, forKey: selectedFolderDefaultsKey)
    }

    private static func loadFromDefaults(defaults: UserDefaults, key: String) -> [SetkaChatFolder]? {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode([SetkaChatFolder].self, from: data),
              !decoded.isEmpty else {
            return nil
        }
        return decoded
    }

    private static var defaultFolders: [SetkaChatFolder] {
        [
            SetkaChatFolder(title: "Все", isDefaultAll: true)
        ]
    }
}

struct SetkaChatFoldersEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: SetkaChatFoldersStore
    let availableRooms: [HomeScreenRoom]
    var onSelectFolder: (SetkaChatFolder) -> Void
    @State private var pendingNewFolderName = ""

    var body: some View {
        ElementNavigationStack {
            List {
                Section("Папки") {
                    Button("Создать папку") {
                        let name = pendingNewFolderName.isEmpty ? "Новая папка" : pendingNewFolderName
                        _ = store.addFolder(title: name)
                        pendingNewFolderName = ""
                    }
                    ForEach(store.folders) { folder in
                        NavigationLink {
                            SetkaChatFolderDetailsView(store: store,
                                                       folderID: folder.id,
                                                       availableRooms: availableRooms) { selectedFolder in
                                onSelectFolder(selectedFolder)
                            }
                        } label: {
                            HStack(spacing: 10) {
                                Text(folder.title)
                                Spacer(minLength: 0)
                                if store.selectedFolderID == folder.id {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Color.compound.iconAccentPrimary)
                                }
                            }
                        }
                    }
                    .onMove(perform: store.move)
                    .onDelete { indexSet in
                        for index in indexSet where store.folders.indices.contains(index) {
                            store.remove(folderID: store.folders[index].id)
                        }
                    }
                }
            }
            .navigationTitle("Папки")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    EditButton()
                }
            }
        }
    }
}

private struct SetkaChatFolderDetailsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: SetkaChatFoldersStore
    let folderID: UUID
    let availableRooms: [HomeScreenRoom]
    var onSelectFolder: (SetkaChatFolder) -> Void

    @State private var showIncludeSelector = false
    @State private var showExcludeSelector = false
    @State private var draftName = ""

    private var folder: SetkaChatFolder? {
        store.folders.first(where: { $0.id == folderID })
    }

    private var roomIndex: [String: HomeScreenRoom] {
        Dictionary(uniqueKeysWithValues: availableRooms.map { ($0.id, $0) })
    }

    var body: some View {
        List {
            if let folder {
                Section("Название папки") {
                    TextField("Название", text: $draftName)
                        .onChange(of: draftName) { _, newValue in
                            if !folder.isDefaultAll {
                                store.rename(folderID: folder.id, title: newValue)
                            }
                        }
                        .disabled(folder.isDefaultAll)
                }

                Section("Включенные чаты") {
                    Button("Добавить чаты") {
                        showIncludeSelector = true
                    }
                    ForEach(folder.includedRoomIDs, id: \.self) { roomID in
                        Text(roomIndex[roomID]?.name ?? roomID)
                    }
                    if folder.includedRoomIDs.isEmpty {
                        Text("Чаты не выбраны")
                            .foregroundStyle(.compound.textSecondary)
                    }
                }

                Section("Исключенные чаты") {
                    Button("Добавить в исключения") {
                        showExcludeSelector = true
                    }
                    ForEach(folder.excludedRoomIDs, id: \.self) { roomID in
                        Text(roomIndex[roomID]?.name ?? roomID)
                    }
                    if folder.excludedRoomIDs.isEmpty {
                        Text("Исключений нет")
                            .foregroundStyle(.compound.textSecondary)
                    }
                }

                if !folder.isDefaultAll {
                    Section {
                        Button("Удалить папку", role: .destructive) {
                            store.remove(folderID: folder.id)
                            dismiss()
                        }
                    }
                }
            }
        }
        .navigationTitle("Изменить папку")
        .onAppear {
            draftName = folder?.title ?? ""
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if let folder {
                    Button {
                        store.select(folderID: folder.id)
                        onSelectFolder(folder)
                    } label: {
                        Image(systemName: "checkmark.circle.fill")
                    }
                }
            }
        }
        .sheet(isPresented: $showIncludeSelector) {
            if let folder {
                SetkaFolderChatSelectionView(title: "Включенные чаты",
                                             rooms: availableRooms,
                                             selectedRoomIDs: Set(folder.includedRoomIDs)) { selection in
                    store.updateIncludedRoomIDs(folderID: folder.id, roomIDs: Array(selection))
                }
            }
        }
        .sheet(isPresented: $showExcludeSelector) {
            if let folder {
                SetkaFolderChatSelectionView(title: "Исключенные чаты",
                                             rooms: availableRooms,
                                             selectedRoomIDs: Set(folder.excludedRoomIDs)) { selection in
                    store.updateExcludedRoomIDs(folderID: folder.id, roomIDs: Array(selection))
                }
            }
        }
    }
}

private struct SetkaFolderChatSelectionView: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let rooms: [HomeScreenRoom]
    let selectedRoomIDs: Set<String>
    let onSave: (Set<String>) -> Void

    @State private var draftSelection = Set<String>()

    private var selectableRooms: [HomeScreenRoom] {
        rooms.filter { room in
            switch room.type {
            case .room, .invite, .knock:
                return true
            case .placeholder:
                return false
            }
        }
    }

    var body: some View {
        ElementNavigationStack {
            List(selectableRooms) { room in
                Button {
                    if draftSelection.contains(room.id) {
                        draftSelection.remove(room.id)
                    } else {
                        draftSelection.insert(room.id)
                    }
                } label: {
                    HStack {
                        Text(room.name)
                            .foregroundStyle(.compound.textPrimary)
                        Spacer()
                        if draftSelection.contains(room.id) {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Color.compound.iconAccentPrimary)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Готово") {
                        onSave(draftSelection)
                        dismiss()
                    }
                }
            }
            .onAppear {
                draftSelection = selectedRoomIDs
            }
        }
    }
}
