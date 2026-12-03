//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import PhotosUI
import SwiftUI

struct SetkaStickerPacksScreenView: View {
    @ObservedObject var context: SetkaStickerPacksScreenViewModel.Context
    let roomID: String?
    var mediaProvider: MediaProviderProtocol?

    @State private var pickerItem: PhotosPickerItem?
    @State private var coverPickerItem: PhotosPickerItem?
    @State private var showUploadSuccess = false
    @State private var showCoverImagePicker = false
    @State private var showRenameAlert = false
    @State private var renameDraft = ""

    var body: some View {
        Group {
            if let roomID {
                SetkaStickerPickerView(context: context, roomID: roomID, mediaProvider: mediaProvider)
            } else if context.viewState.isLoading {
                SetkaLoadingView(message: "Загрузка паков…")
            } else {
                content
            }
        }
        .setkaLoadingOverlay(context.viewState.showsLoadingOverlay,
                             message: context.viewState.loadingOverlayMessage)
        .navigationTitle(roomID == nil ? "Стикеры и эмодзи" : "Стикеры")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if roomID == nil {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                    Button("Новый пак стикеров") {
                        context.newPackKind = .sticker
                        context.showCreateSheet = true
                    }
                    Button("Новый пак эмодзи") {
                        context.newPackKind = .emoji
                        context.showCreateSheet = true
                    }
                    Divider()
                    Button("Импортировать пак") {
                        context.showImportSheet = true
                    }
                } label: {
                    Image(systemName: "plus")
                }
                }
            }
        }
        .sheet(isPresented: $context.showCreateSheet) {
            ElementNavigationStack {
                Form {
                    TextField("Название пака", text: $context.newPackName)
                }
                .navigationTitle(context.viewState.bindings.newPackKind == .emoji ? "Новый пак эмодзи" : "Новый пак стикеров")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Отмена") {
                            context.showCreateSheet = false
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        if context.viewState.isCreating {
                            ProgressView()
                                .tint(.compound.iconAccentPrimary)
                        } else {
                            Button("Создать") {
                                context.send(viewAction: .createPack(name: context.viewState.bindings.newPackName,
                                                                     kind: context.viewState.bindings.newPackKind))
                            }
                            .disabled(context.viewState.bindings.newPackName.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                }
            }
            .setkaLoadingOverlay(context.viewState.isCreating, message: "Создание пака…")
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $context.showImportSheet) {
            ElementNavigationStack {
                Form {
                    TextField("Токен пака", text: $context.importToken)
                }
                .navigationTitle("Импорт пака")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Отмена") {
                            context.showImportSheet = false
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Импортировать") {
                            context.send(viewAction: .importPack(token: context.viewState.bindings.importToken))
                        }
                        .disabled(context.viewState.bindings.importToken.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .setkaLoadingOverlay(context.viewState.processingMessage != nil,
                                 message: context.viewState.processingMessage)
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $context.showEditorSheet) {
            editorSheet
        }
        .alert("Название пака", isPresented: $showRenameAlert) {
            TextField("Название", text: $renameDraft)
            Button("Сохранить") {
                if let pack = context.viewState.editorPack {
                    context.send(viewAction: .renamePack(packID: pack.id, name: renameDraft))
                }
            }
            .disabled(renameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Отмена", role: .cancel) { }
        } message: {
            Text("Введите новое название для пака")
        }
        .sheet(item: $context.sharePayload) { payload in
            AppActivityView(activityItems: [payload.url])
        }
        .alert(item: $context.alertInfo) { alert in
            switch alert.id {
            case .deleteConfirm(let pack):
                Alert(title: Text("Удалить пак?"),
                      message: Text("Вы уверены, что хотите удалить «\(pack.name)»?"),
                      primaryButton: .destructive(Text("Удалить")) {
                          context.send(viewAction: .deletePack(pack))
                      },
                      secondaryButton: .cancel())
            default:
                Alert(title: Text("Ошибка"), dismissButton: .default(Text("OK")))
            }
        }
        .onChange(of: context.viewState.isUploading) { wasUploading, isUploading in
            guard wasUploading, !isUploading, context.viewState.error == nil else { return }
            withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
                showUploadSuccess = true
            }
            Task {
                try? await Task.sleep(for: .seconds(1.1))
                await MainActor.run {
                    withAnimation(.easeOut(duration: 0.2)) {
                        showUploadSuccess = false
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        ScrollView {
            VStack(spacing: 20) {
                requirementsCard
                    .padding(.horizontal, 16)

                let stickerPacks = context.viewState.packs.filter { $0.kind == .sticker }
                let emojiPacks = context.viewState.packs.filter { $0.kind == .emoji }

                if !stickerPacks.isEmpty {
                    packsSection(title: "Стикеры", packs: stickerPacks)
                }

                if !emojiPacks.isEmpty {
                    packsSection(title: "Эмодзи", packs: emojiPacks)
                }

                if context.viewState.packs.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "face.smiling")
                            .font(.system(size: 40, weight: .medium))
                            .foregroundStyle(.compound.iconSecondary)
                        Text("Нет паков")
                            .font(.compound.headingSMSemibold)
                        Text("Создайте свой пак стикеров или эмодзи")
                            .font(.compound.bodyMD)
                            .foregroundStyle(.compound.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                    .padding(.horizontal, 24)
                }

                if let error = context.viewState.error {
                    Text(error)
                        .font(.compound.bodyMD)
                        .foregroundColor(.compound.textCriticalPrimary)
                        .padding(.horizontal, 16)
                }
            }
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .background(Color.compound.bgCanvasDefault.ignoresSafeArea())
        .refreshable {
            context.send(viewAction: .refresh)
        }
    }

    private func packsSection(title: String, packs: [SetkaStickerPack]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.compound.bodySMSemibold)
                .foregroundStyle(.compound.textSecondary)
                .padding(.horizontal, 20)

            VStack(spacing: 12) {
                ForEach(packs) { pack in
                    packCard(pack)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func packCard(_ pack: SetkaStickerPack) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 14) {
                packPreviewImage(pack: pack, size: 72)

                VStack(alignment: .leading, spacing: 6) {
                    Text(pack.name)
                        .font(.compound.bodyLGSemibold)
                        .foregroundStyle(.compound.textPrimary)
                        .lineLimit(2)

                    HStack(spacing: 8) {
                        packKindBadge(pack.kind)
                        Text("\(pack.stickers.count) шт.")
                            .font(.compound.bodySM)
                            .foregroundStyle(.compound.textSecondary)
                    }
                }

                Spacer(minLength: 0)
            }

            if !pack.stickers.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(pack.stickers.prefix(12)) { sticker in
                            stickerThumb(sticker, size: 52)
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                Button {
                    guard isPackEditable(pack) else { return }
                    context.send(viewAction: .openEditor(pack))
                } label: {
                    Label("Изменить", systemImage: "slider.horizontal.3")
                        .font(.compound.bodySMSemibold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                }
                .buttonStyle(.plain)
                .background(Color.compound.bgSubtleSecondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .disabled(!isPackEditable(pack))

                Button {
                    context.send(viewAction: .sharePack(pack))
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 44, height: 40)
                }
                .buttonStyle(.plain)
                .background(Color.compound.bgSubtleSecondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityLabel("Поделиться")

                Button {
                    guard isPackEditable(pack) else { return }
                    context.alertInfo = .init(id: .deleteConfirm(pack))
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.compound.textCriticalPrimary)
                        .frame(width: 44, height: 40)
                }
                .buttonStyle(.plain)
                .background(Color.compound.bgCriticalSubtle, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityLabel("Удалить")
                .disabled(!isPackEditable(pack))
            }

            if !isPackEditable(pack) {
                Text("Чужой стикерпак доступен только для просмотра")
                    .font(.compound.bodyXS)
                    .foregroundStyle(.compound.textSecondary)
            }
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.compound.bgSubtleSecondary.opacity(0.55))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.compound.borderInteractiveSecondary.opacity(0.3), lineWidth: 1)
        }
    }

    @ViewBuilder
    private var editorSheet: some View {
        ElementNavigationStack {
            Group {
                if let pack = context.viewState.editorPack {
                    ScrollView {
                        VStack(spacing: 20) {
                            editorHeroCard(pack)
                            requirementsCard

                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Text(pack.kind == .emoji ? "Эмодзи" : "Стикеры")
                                        .font(.compound.bodyLGSemibold)
                                    Spacer()
                                    Text("\(pack.stickers.count)")
                                        .font(.compound.bodySMSemibold)
                                        .foregroundStyle(.compound.textSecondary)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Capsule().fill(Color.compound.bgSubtleSecondary))
                                }

                                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                                    Button {
                                        guard isPackEditable(pack) else { return }
                                        guard !context.showImagePicker else { return }
                                        context.showImagePicker = true
                                    } label: {
                                        uploadTile(kind: pack.kind,
                                                   isUploading: context.viewState.isUploading,
                                                   showSuccess: showUploadSuccess)
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(context.viewState.isUploading || !isPackEditable(pack))

                                    ForEach(pack.stickers) { sticker in
                                        stickerThumb(sticker, size: 72)
                                            .overlay(alignment: .topTrailing) {
                                                Button {
                                                    guard isPackEditable(pack) else { return }
                                                    context.send(viewAction: .deleteSticker(packID: pack.id, stickerID: sticker.id))
                                                } label: {
                                                    Image(systemName: "xmark.circle.fill")
                                                        .font(.system(size: 18))
                                                        .foregroundColor(.compound.iconCriticalPrimary)
                                                        .background(Circle().fill(Color.compound.bgCanvasDefault))
                                                }
                                                .offset(x: 4, y: -4)
                                                .disabled(!isPackEditable(pack))
                                            }
                                    }
                                }
                                .padding(16)
                                .background {
                                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                                        .fill(Color.compound.bgSubtleSecondary.opacity(0.55))
                                }

                                if pack.stickers.isEmpty {
                                    Text(pack.kind == .emoji ? "В паке пока нет эмодзи" : "В паке пока нет стикеров")
                                        .font(.compound.bodyMD)
                                        .foregroundColor(.compound.textSecondary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.top, 4)
                                }

                                if !isPackEditable(pack) {
                                    Text("Этот пак импортирован от другого пользователя и не редактируется")
                                        .font(.compound.bodyXS)
                                        .foregroundStyle(.compound.textSecondary)
                                }
                            }

                            if let error = context.viewState.error {
                                Text(error)
                                    .font(.compound.bodySM)
                                    .foregroundColor(.compound.textCriticalPrimary)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                        .padding(.bottom, 28)
                    }
                    .background(Color.compound.bgCanvasDefault.ignoresSafeArea())
                }
            }
            .navigationTitle(context.viewState.editorPack?.name ?? "Пак")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.actionDone) {
                        context.showEditorSheet = false
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    if context.viewState.isUploading {
                        ProgressView()
                            .tint(.compound.iconAccentPrimary)
                    } else {
                        Button {
                            guard context.viewState.editorPack.map(isPackEditable) ?? false else { return }
                            guard !context.showImagePicker else { return }
                            context.showImagePicker = true
                        } label: {
                            Image(systemName: "plus")
                        }
                        .disabled(!(context.viewState.editorPack.map(isPackEditable) ?? false))
                        .accessibilityLabel(context.viewState.editorPack?.kind == .emoji ? "Добавить эмодзи" : "Добавить стикер")
                    }
                }
            }
            .onChange(of: pickerItem) { _, newItem in
                guard let newItem else { return }
                Task { await loadPickedSticker(newItem) }
            }
            .onChange(of: coverPickerItem) { _, newItem in
                guard let newItem else { return }
                Task { await loadPickedPackCover(newItem) }
            }
            .photosPicker(isPresented: $context.showImagePicker, selection: $pickerItem, matching: .images)
            .photosPicker(isPresented: $showCoverImagePicker, selection: $coverPickerItem, matching: .images)
            .setkaLoadingOverlay(context.viewState.showsLoadingOverlay,
                                 message: context.viewState.loadingOverlayMessage)
        }
    }

    private func editorHeroCard(_ pack: SetkaStickerPack) -> some View {
        VStack(spacing: 16) {
            HStack(alignment: .center, spacing: 16) {
                Button {
                    guard isPackEditable(pack) else { return }
                    guard !showCoverImagePicker else { return }
                    showCoverImagePicker = true
                } label: {
                    ZStack(alignment: .bottomTrailing) {
                        packPreviewImage(pack: pack, size: 108)
                        Image(systemName: "camera.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(7)
                            .background(Circle().fill(Color.compound.bgActionPrimaryRest))
                            .offset(x: 4, y: 4)
                    }
                }
                .buttonStyle(.plain)
                .disabled(context.viewState.isUploading || !isPackEditable(pack))
                .accessibilityLabel("Загрузить фотокарточку")

                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        guard isPackEditable(pack) else { return }
                        renameDraft = pack.name
                        showRenameAlert = true
                    } label: {
                        HStack(spacing: 6) {
                            Text(pack.name)
                                .font(.compound.headingMDBold)
                                .foregroundStyle(.compound.textPrimary)
                                .multilineTextAlignment(.leading)
                            Image(systemName: "pencil")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.compound.iconSecondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(context.viewState.isUploading || !isPackEditable(pack))
                    .accessibilityLabel("Изменить название пака")

                    Text("\(pack.stickers.count) шт. · \(pack.kind == .emoji ? "Эмодзи" : "Стикеры")")
                        .font(.compound.bodySM)
                        .foregroundStyle(.compound.textSecondary)

                    if let first = pack.stickers.first {
                        mediaMetaBadge(first)
                    }
                }

                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                editorActionChip(title: "Поделиться", systemImage: "square.and.arrow.up") {
                    context.send(viewAction: .sharePack(pack))
                }
                editorActionChip(title: "Обложка", systemImage: "photo") {
                    guard isPackEditable(pack) else { return }
                    guard !showCoverImagePicker else { return }
                    showCoverImagePicker = true
                }
                editorActionChip(title: "Удалить", systemImage: "trash", destructive: true) {
                    guard isPackEditable(pack) else { return }
                    context.alertInfo = .init(id: .deleteConfirm(pack))
                }
            }
            .opacity(isPackEditable(pack) ? 1 : 0.75)
        }
        .padding(18)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.compound.bgSubtleSecondary.opacity(0.7))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Color.compound.borderInteractiveSecondary.opacity(0.35), lineWidth: 1)
        }
    }

    private func editorActionChip(title: String,
                                  systemImage: String,
                                  destructive: Bool = false,
                                  action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 16, weight: .semibold))
                Text(title)
                    .font(.compound.bodyXS)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .foregroundStyle(destructive ? Color.compound.textCriticalPrimary : Color.compound.textPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .padding(.horizontal, 6)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(destructive ? Color.compound.bgCriticalSubtle : Color.compound.bgCanvasDefault.opacity(0.55))
            }
        }
        .buttonStyle(.plain)
        .disabled(context.viewState.isUploading)
        .accessibilityLabel(title)
    }

    private func loadPickedSticker(_ item: PhotosPickerItem) async {
        guard context.viewState.editorPack != nil else { return }
        guard let data = try? await item.loadTransferable(type: Data.self) else {
            await MainActor.run {
                context.alertInfo = .init(id: .error, title: "Не удалось прочитать выбранное изображение")
                pickerItem = nil
            }
            return
        }
        guard let pack = context.viewState.editorPack, isPackEditable(pack) else { return }
        let mimeType = item.supportedContentTypes.first?.preferredMIMEType?.lowercased() ?? "image/png"
        let stickerResult = SetkaPackMediaRequirements.makeSticker(data: data,
                                                                   mimeType: mimeType,
                                                                   kind: pack.kind,
                                                                   baseName: pack.kind == .emoji ? "emoji" : "sticker")
        await MainActor.run {
            switch stickerResult {
            case .success:
                context.send(viewAction: .addSticker(packID: pack.id, data: data, mimeType: mimeType))
            case .failure(let validationError):
                context.alertInfo = .init(id: .error, title: validationError.localizedDescription)
            }
            pickerItem = nil
        }
    }
    
    private func loadPickedPackCover(_ item: PhotosPickerItem) async {
        guard let pack = context.viewState.editorPack, isPackEditable(pack) else { return }
        guard let data = try? await item.loadTransferable(type: Data.self) else {
            await MainActor.run {
                context.alertInfo = .init(id: .error, title: "Не удалось прочитать выбранное изображение")
                coverPickerItem = nil
            }
            return
        }
        
        let mimeType = item.supportedContentTypes.first?.preferredMIMEType?.lowercased() ?? "image/png"
        await MainActor.run {
            context.send(viewAction: .setPackCover(packID: pack.id, data: data, mimeType: mimeType))
            coverPickerItem = nil
        }
    }

    private var requirementsCard: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.shield")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.compound.iconAccentPrimary)
                .padding(.top, 1)

            Text(SetkaPackMediaRequirements.uploadHint)
                .font(.compound.bodySM)
                .foregroundColor(.compound.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .background(Color.compound.bgSubtleSecondary, in: RoundedRectangle(cornerRadius: 12))
    }

    private func packKindBadge(_ kind: SetkaPackKind) -> some View {
        Text(kind == .emoji ? "Эмодзи" : "Стикеры")
            .font(.compound.bodyXS)
            .foregroundColor(.compound.textSecondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.compound.bgSubtleSecondary, in: Capsule())
    }

    private func mediaMetaBadge(_ sticker: SetkaSticker) -> some View {
        let text: String
        if let width = sticker.width, let height = sticker.height {
            text = "\(width)x\(height)"
        } else {
            text = "media"
        }
        return Text(text)
            .font(.compound.bodyXS)
            .foregroundColor(.compound.textSecondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.compound.bgSubtleSecondary, in: Capsule())
    }

    @ViewBuilder
    private func uploadTile(kind: SetkaPackKind, isUploading: Bool, showSuccess: Bool) -> some View {
        VStack(spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.compound.borderInteractiveSecondary, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.compound.bgSubtleSecondary.opacity(0.45))
                    )
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(.compound.iconAccentPrimary)

                if isUploading {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.compound.bgCanvasDefault.opacity(0.7))
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(.compound.iconAccentPrimary)
                }

                if showSuccess && !isUploading {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.compound.bgCanvasDefault.opacity(0.64))
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundColor(.green)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .frame(width: 72, height: 72)
            Text(kind == .emoji ? "Добавить эмодзи" : "Добавить стикер")
                .font(.compound.bodyXS)
                .foregroundColor(.compound.textSecondary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: 72)
        }
    }

    @ViewBuilder
    private func stickerThumb(_ sticker: SetkaSticker, size: CGFloat = 40) -> some View {
        Group {
            if let url = URL(string: sticker.mxcUrl) {
                LoadableImage(url: url, mediaProvider: mediaProvider) {
                    Rectangle()
                        .fill(Color.compound.bgSubtleSecondary)
                }
            } else {
                Rectangle()
                    .fill(Color.compound.bgSubtleSecondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size > 60 ? 14 : 8, style: .continuous))
    }
    
    @ViewBuilder
    private func packPreviewImage(pack: SetkaStickerPack, size: CGFloat) -> some View {
        let cornerRadius: CGFloat = size > 90 ? 24 : (size > 60 ? 18 : 10)
        Group {
            if let iconMxcUrl = pack.iconMxcUrl, let url = URL(string: iconMxcUrl) {
                LoadableImage(url: url, mediaProvider: mediaProvider) {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Color.compound.bgSubtleSecondary)
                }
            } else if let firstSticker = pack.stickers.first {
                stickerThumb(firstSticker, size: size)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Color.compound.bgSubtleSecondary)
                    Image(systemName: pack.kind == .emoji ? "face.smiling" : "square.stack.3d.up")
                        .font(.system(size: size * 0.28, weight: .medium))
                        .foregroundStyle(.compound.iconSecondary)
                }
                .frame(width: size, height: size)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private func isPackEditable(_ pack: SetkaStickerPack) -> Bool {
        pack.isEditableByCurrentUser
    }
}
