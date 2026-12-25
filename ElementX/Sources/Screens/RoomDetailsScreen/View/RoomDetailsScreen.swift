//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import PhotosUI
import SwiftUI
import SwiftUIIntrospect

struct RoomDetailsScreen: View {
    @Bindable var context: RoomDetailsScreenViewModel.Context
    @ObservedObject private var setkaCustomizationStore = SetkaCustomizationStore.shared
    var setkaAPIService: SetkaAPIServiceProtocol?
    @ObservedObject var embeddedPages: SetkaRoomInfoEmbeddedPages = .placeholder

    @State private var wallpaperPickerItem: PhotosPickerItem?
    @State private var showsMoreSheet = false
    @State private var infoPage = 0
    @State private var scrollOffset: CGFloat = 0
    @State private var topInset: CGFloat = 0
    @State private var scrollBridge = SetkaRoomInfoScrollBridge()
    private let expandedHeaderHeight: CGFloat = 360
    private let collapsedHeaderHeight: CGFloat = 236
    
    var body: some View {
        Form {
            profileSpacerSection
            infoPagesSection
        }
        .compoundList()
        .scrollContentBackground(.hidden)
        .background {
            GeometryReader { geo in
                Color.clear
                    .onAppear { topInset = geo.safeAreaInsets.top }
                    .onChange(of: geo.safeAreaInsets.top) { _, newValue in
                        topInset = newValue
                    }
            }
        }
        .overlay(alignment: .top) {
            collapsingHeader
                .frame(height: headerHeight + topInset)
                .clipped()
                .offset(y: -headerSlide)
                .ignoresSafeArea(edges: .top)
                .allowsHitTesting(false)
        }
        .toolbarBackground(headerSlide > 80 ? .visible : .hidden, for: .navigationBar)
        .sheet(isPresented: $showsMoreSheet) {
            moreSheet
        }
        .introspect(.scrollView, on: .supportedVersions) { scrollView in
            bindScrollOffset(of: scrollView)
        }
        .alert(item: $context.alertInfo)
        .alert(item: $context.leaveRoomAlertItem,
               actions: leaveRoomAlertActions,
               message: leaveRoomAlertMessage)
        .alert(item: $context.ignoreUserRoomAlertItem,
               actions: blockUserAlertActions,
               message: blockUserAlertMessage)
        .toolbar {
            ToolbarItem(placement: .principal) {
                if headerSlide > 150 {
                    VStack(spacing: 0) {
                        Text(profileDisplayName)
                            .font(.compound.bodyMDSemibold)
                            .lineLimit(1)
                        Text(profileSubtitle)
                            .font(.compound.bodyXS)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                if context.viewState.canEditBaseInfo {
                    Button(L10n.actionEdit) {
                        context.send(viewAction: .processTapEdit)
                    }
                }
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .track(screen: .RoomDetails)
        .interactiveQuickLook(item: $context.mediaPreviewItem, allowEditing: false)
        .onChange(of: wallpaperPickerItem) { _, newItem in
            guard let newItem else { return }
            Task { await loadPickedWallpaper(newItem) }
        }
    }
    
    // MARK: - Private
    
    private var setkaRoomID: String {
        context.viewState.details.id
    }
    
    /// Per-room chat wallpaper override, stored locally and mirrored from the Android fork.
    private var setkaWallpaperSection: some View {
        Section {
            Picker("Обои чата", selection: Binding(get: { setkaWallpaperSelection },
                                                   set: { setkaCustomizationStore.setWallpaperStyle($0 == "default" ? nil : $0, for: setkaRoomID) })) {
                Text("По умолчанию").tag("default")
                Text("Авто").tag(SetkaRoomWallpaperStyles.auto)
                Text("Светлые").tag(SetkaRoomWallpaperStyles.light)
                Text("Тёмные").tag(SetkaRoomWallpaperStyles.dark)
                if SetkaRoomWallpaperStyles.customURI(setkaCustomizationStore.roomWallpapers[setkaRoomID]) != nil {
                    Text("Своё фото").tag(setkaCustomizationStore.roomWallpapers[setkaRoomID] ?? "default")
                }
            }

            PhotosPicker(selection: $wallpaperPickerItem, matching: .images) {
                Label("Выбрать фото или GIF", systemImage: "photo.on.rectangle")
            }

            if SetkaRoomWallpaperStyles.customURI(setkaCustomizationStore.roomWallpapers[setkaRoomID]) != nil {
                Button("Сбросить своё фото", role: .destructive) {
                    setkaCustomizationStore.setWallpaperStyle(nil, for: setkaRoomID)
                }
            }
        } header: {
            Text("Оформление")
        }
    }

    private func loadPickedWallpaper(_ item: PhotosPickerItem) async {
        guard let setkaAPIService,
              let data = try? await item.loadTransferable(type: Data.self) else { return }
        let mimeType = item.supportedContentTypes.first?.preferredMIMEType ?? "image/jpeg"
        let ext = mimeType.components(separatedBy: "/").last ?? "jpg"
        switch await setkaAPIService.uploadMedia(data: data, mimeType: mimeType, filename: "room-wallpaper.\(ext)") {
        case .success(let mxc):
            setkaCustomizationStore.setWallpaperStyle(SetkaRoomWallpaperStyles.customStyle(uri: mxc), for: setkaRoomID)
        case .failure:
            break
        }
        wallpaperPickerItem = nil
    }
    
    private var setkaWallpaperSelection: String {
        let style = setkaCustomizationStore.roomWallpapers[setkaRoomID]
        switch style {
        case SetkaRoomWallpaperStyles.auto, SetkaRoomWallpaperStyles.light, SetkaRoomWallpaperStyles.dark:
            return style ?? "default"
        default:
            if SetkaRoomWallpaperStyles.customURI(style) != nil {
                return style ?? "default"
            }
            return "default"
        }
    }
    
    private var headerCollapseDistance: CGFloat {
        expandedHeaderHeight - collapsedHeaderHeight
    }

    private var headerShrink: CGFloat {
        min(max(scrollOffset, 0), headerCollapseDistance)
    }

    private var headerSlide: CGFloat {
        max(0, scrollOffset - headerCollapseDistance)
    }

    private var headerHeight: CGFloat {
        expandedHeaderHeight - headerShrink
    }

    private var headerProgress: CGFloat {
        guard headerCollapseDistance > 0 else { return 0 }
        return headerShrink / headerCollapseDistance
    }

    private var profileSpacerSection: some View {
        Section {
            Color.clear
                .frame(height: expandedHeaderHeight)
                .allowsHitTesting(false)
                .accessibilityIdentifier(A11yIdentifiers.roomDetailsScreen.avatar)
            infoActionRow
                .padding(.top, 4)
            infoCard
                .padding(.top, 8)
        }
        .listRowInsets(.init(top: 0, leading: 0, bottom: 8, trailing: 0))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var collapsingHeader: some View {
        GeometryReader { geo in
            let progress = headerProgress
            let width = geo.size.width
            let height = geo.size.height
            let circle: CGFloat = 108
            let avatarWidth = width + (circle - width) * progress
            let avatarHeight = height + (circle - height) * progress
            let avatarTop = (topInset + 8) * progress
            ZStack(alignment: .top) {
                Color.black
                collapsedBackdrop
                    .opacity(progress)
                heroPhoto
                    .frame(width: avatarWidth, height: avatarHeight)
                    .clipShape(RoundedRectangle(cornerRadius: (circle / 2) * progress, style: .continuous))
                    .overlay {
                        LinearGradient(colors: [.black.opacity(0.05), .black.opacity(0.62)],
                                       startPoint: .center,
                                       endPoint: .bottom)
                            .opacity(1 - progress)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        // Status emoji stays on the photo corner while the header collapses.
                        statusEmojiBadge
                            .padding(.trailing, 8)
                            .padding(.bottom, 8 + (1 - progress) * 56)
                    }
                    .padding(.top, avatarTop)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .onTapGesture {
                        if let url = profileAvatarURL {
                            context.send(viewAction: .displayAvatar(url))
                        }
                    }
                profileNameBlock(centered: true)
                    .padding(.bottom, 20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .opacity(progress)
                    .allowsHitTesting(progress > 0.4)
                profileNameBlock(centered: false)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 20)
                    .opacity(1 - progress)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .allowsHitTesting(progress < 0.6)
            }
        }
    }

    @ViewBuilder
    private var collapsedBackdrop: some View {
        if let bannerURL {
            Color.black
                .overlay {
                    SetkaProfileRemoteBackgroundMedia(url: bannerURL, mediaProvider: context.mediaProvider) {
                        Color.black
                    }
                    .scaledToFill()
                }
                .clipped()
        } else {
            Color.black
        }
    }

    @ViewBuilder
    private var heroPhoto: some View {
        if let url = profileAvatarURL {
            Color.clear
                .overlay {
                    SetkaProfileRemoteBackgroundMedia(url: url, mediaProvider: context.mediaProvider) {
                        profileAvatar(size: 108)
                    }
                    .scaledToFill()
                }
                .clipped()
        } else {
            profileAvatar(size: 108)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func profileNameBlock(centered: Bool) -> some View {
        VStack(alignment: centered ? .center : .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(profileDisplayName)
                    .font(.compound.headingLGBold)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let url = badgeEmojiURL {
                    LoadableImage(url: url, mediaProvider: context.mediaProvider) {
                        Color.clear
                    }
                    .frame(width: 22, height: 22)
                }
            }
            Button {
                guard let userID = context.viewState.dmRecipientInfo?.member.id else { return }
                context.send(viewAction: .copyProfileValue(userID))
            } label: {
                Text(profileSubtitle)
                    .font(.compound.bodyMD)
                    .foregroundStyle(.white.opacity(0.84))
                    .lineLimit(1)
            }
            .buttonStyle(.plain)
            .disabled(context.viewState.dmRecipientInfo == nil)
        }
        .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
        .padding(.horizontal, centered ? 20 : 0)
    }

    private var badgeEmojiURL: URL? {
        mxcURL(context.viewState.setkaRecipientProfile?.badgeEmojiMxc)
    }

    private var statusEmojiURL: URL? {
        mxcURL(context.viewState.setkaRecipientProfile?.statusEmojiMxc)
    }

    private func mxcURL(_ raw: String?) -> URL? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        return URL(string: raw)
    }

    @ViewBuilder
    private var statusEmojiBadge: some View {
        if let url = statusEmojiURL {
            LoadableImage(url: url, mediaProvider: context.mediaProvider) {
                Color.clear
            }
            .frame(width: 28, height: 28)
            .background(Color.white, in: Circle())
            .overlay {
                Circle().strokeBorder(Color.black.opacity(0.12), lineWidth: 0.5)
            }
        }
    }

    private var bannerURL: URL? {
        guard let raw = context.viewState.setkaRecipientProfile?.backgroundMxc?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !raw.isEmpty else { return nil }
        return URL(string: raw)
    }

    private func bindScrollOffset(of scrollView: UIScrollView) {
        let offset = $scrollOffset
        let inset = $topInset
        scrollBridge.onUpdate = { nextOffset, nextInset in
            if abs(inset.wrappedValue - nextInset) > 0.5 {
                inset.wrappedValue = nextInset
            }
            if abs(offset.wrappedValue - nextOffset) > 0.5 {
                offset.wrappedValue = nextOffset
            }
        }
        scrollBridge.bind(scrollView)
    }

    private var infoActionRow: some View {
        HStack(spacing: 8) {
            ForEach(infoActions) { action in
                infoActionControl(action)
            }
        }
        .padding(.horizontal, 12)
    }

    @ViewBuilder
    private func infoActionControl(_ action: SetkaRoomInfoAction) -> some View {
        switch action {
        case .share(let url):
            ShareLink(item: url) {
                infoActionLabel(title: L10n.actionShare, icon: \.shareIos, isLoading: false)
            }
            .buttonStyle(SetkaRoomInfoPressStyle())
        case .more:
            Button {
                showsMoreSheet = true
            } label: {
                moreActionLabel
            }
            .buttonStyle(SetkaRoomInfoPressStyle())
        default:
            Button {
                perform(action)
            } label: {
                infoActionLabel(title: action.title(in: context.viewState),
                                icon: action.icon(in: context.viewState),
                                isLoading: action.isMute && context.viewState.isProcessingMuteToggleAction)
            }
            .buttonStyle(SetkaRoomInfoPressStyle())
            .disabled(action.isMute && context.viewState.isProcessingMuteToggleAction)
        }
    }

    private func infoActionLabel(title: String,
                                 icon: KeyPath<CompoundIcons, Image>,
                                 isLoading: Bool) -> some View {
        VStack(spacing: 6) {
            if isLoading {
                ProgressView()
                    .tint(.compound.iconPrimary)
                    .frame(height: 22)
            } else {
                CompoundIcon(icon, size: .medium, relativeTo: .compound.bodyMD)
                    .foregroundStyle(.compound.iconPrimary)
            }
            Text(title)
                .font(.compound.bodyXS)
                .foregroundStyle(.compound.textSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background { infoChromeFill(in: RoundedRectangle(cornerRadius: 16, style: .continuous)) }
    }

    private var moreActionLabel: some View {
        VStack(spacing: 6) {
            Image(systemName: "ellipsis")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.compound.iconPrimary)
                .frame(height: 22)
            Text("Ещё")
                .font(.compound.bodyXS)
                .foregroundStyle(.compound.textSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background { infoChromeFill(in: RoundedRectangle(cornerRadius: 16, style: .continuous)) }
    }

    private var infoCard: some View {
        let rows = profileInfoRows
        return Group {
            if !rows.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(row.title)
                                .font(.compound.bodySM)
                                .foregroundStyle(.compound.textSecondary)
                            Text(row.value)
                                .font(.compound.bodyLG)
                                .foregroundStyle(row.accent ? Color.compound.textActionAccent : Color.compound.textPrimary)
                                .textSelection(.enabled)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            context.send(viewAction: .copyProfileValue(row.value))
                        }
                    }
                }
                .padding(16)
                .background { infoChromeFill(in: RoundedRectangle(cornerRadius: 18, style: .continuous)) }
                .padding(.horizontal, 12)
            }
        }
    }

    private var infoTabStrip: some View {
        Picker("", selection: $infoPage) {
            ForEach(Array(infoTabs.enumerated()), id: \.offset) { index, tab in
                Text(tab.title)
                    .tag(index)
            }
        }
        .pickerStyle(.segmented)
        .textCase(nil)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var infoPagesSection: some View {
        Section {
            infoTabPage
        } header: {
            infoTabStrip
        }
        .listRowInsets(.init(top: 0, leading: 0, bottom: 0, trailing: 0))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var embeddedPageHeight: CGFloat {
        max(480, UIScreen.main.bounds.height - 150)
    }

    private var infoTabPage: some View {
        embeddedPage
            .frame(maxWidth: .infinity)
            .frame(height: embeddedPages.views[infoPage] == nil ? 280 : embeddedPageHeight)
            .clipped()
            .animation(.spring(duration: 0.35, bounce: 0.05), value: infoPage)
            .simultaneousGesture(infoPageDrag)
            .onAppear { embeddedPages.request(infoPage) }
            .onChange(of: infoPage) { _, page in
                embeddedPages.request(page)
            }
    }

    @ViewBuilder
    private var embeddedPage: some View {
        if let page = embeddedPages.views[infoPage] {
            page
        } else if embeddedPages.failedPages.contains(infoPage) {
            VStack(spacing: 12) {
                Text("Не удалось загрузить")
                    .font(.compound.bodyLG)
                    .foregroundStyle(.compound.textSecondary)
                Button("Повторить") {
                    embeddedPages.retry(infoPage)
                }
                .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if embeddedPages.canLoad {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if infoTabs.indices.contains(infoPage) {
            infoTabPageContent(infoTabs[infoPage], index: infoPage)
        }
    }

    private func infoTabPageContent(_ tab: SetkaRoomInfoTab, index: Int) -> some View {
        Button {
            context.send(viewAction: tab.action)
        } label: {
            VStack(spacing: 14) {
                CompoundIcon(tab.icon, size: .custom(44), relativeTo: .compound.headingLGBold)
                    .foregroundStyle(.compound.iconSecondary)
                Text(tab.title)
                    .font(.compound.headingMDBold)
                    .foregroundStyle(.compound.textPrimary)
                Text(tab.subtitle)
                    .font(.compound.bodyMD)
                    .foregroundStyle(.compound.textSecondary)
                    .multilineTextAlignment(.center)
                if index == 2, !context.viewState.pinnedEventsActionState.isLoading {
                    Text(context.viewState.pinnedEventsActionState.count)
                        .font(.compound.bodySMSemibold)
                        .foregroundStyle(.compound.textSecondary)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 36)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var infoPageDrag: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { value in
                let dx = value.translation.width
                let dy = value.translation.height
                guard abs(dx) > abs(dy), abs(dx) > 48 else { return }
                let next = infoPage + (dx < 0 ? 1 : -1)
                guard infoTabs.indices.contains(next) else { return }
                withAnimation(.spring(duration: 0.35, bounce: 0.05)) {
                    infoPage = next
                }
            }
    }

    private var moreSheet: some View {
        ElementNavigationStack {
            Form {
                topicSection
                if context.viewState.dmRecipientInfo != nil {
                    inviteToNewRoomSection
                } else {
                    peopleSection
                }
                configurationSection
                setkaWallpaperSection
                securitySection
                if let recipient = context.viewState.dmRecipientInfo?.member {
                    ignoreUserSection(user: recipient)
                } else if context.viewState.reportRoomEnabled {
                    reportRoomSection
                }
                leaveRoomSection
            }
            .compoundList()
            .navigationTitle("Ещё")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.actionDone) {
                        showsMoreSheet = false
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder
    private func profileAvatar(size: CGFloat) -> some View {
        if let recipient = context.viewState.dmRecipientInfo?.member {
            LoadableAvatarImage(url: recipient.avatarURL,
                                name: recipient.name,
                                contentID: recipient.id,
                                avatarSize: .custom(size),
                                mediaProvider: context.mediaProvider)
        } else {
            RoomAvatarImage(avatar: context.viewState.details.avatar,
                            avatarSize: .custom(size),
                            mediaProvider: context.mediaProvider)
        }
    }

    private var profileDisplayName: String {
        if let recipient = context.viewState.dmRecipientInfo?.member {
            return SetkaAppServices.shared.contactDisplayName(for: context.viewState.details.id)
                ?? recipient.name
                ?? recipient.id
        }
        return context.viewState.details.name ?? context.viewState.details.id
    }

    private var profileSubtitle: String {
        if let presence = context.viewState.setkaRecipientPresenceText, !presence.isEmpty {
            return presence
        }
        if context.viewState.dmRecipientInfo != nil {
            return context.viewState.dmRecipientInfo?.member.id ?? ""
        }
        return "\(context.viewState.joinedMembersCount) участников"
    }

    private var profileAvatarURL: URL? {
        if let url = context.viewState.dmRecipientInfo?.member.avatarURL {
            return url
        }
        switch context.viewState.details.avatar {
        case .room(_, _, let url), .space(_, _, let url):
            return url
        case .heroes(let users):
            return users.first?.avatarURL
        case .tombstoned:
            return nil
        }
    }

    private var infoActions: [SetkaRoomInfoAction] {
        var items: [SetkaRoomInfoAction] = []
        if context.viewState.canJoinCall, !ProcessInfo.processInfo.isiOSAppOnMac {
            items.append(.call(voice: context.viewState.isDirect))
        }
        items.append(.mute)
        if let link = context.viewState.dmRecipientInfo?.member.permalink ?? context.viewState.permalink {
            items.append(.share(link))
        }
        items.append(.more)
        return Array(items.prefix(4))
    }

    private var infoTabs: [SetkaRoomInfoTab] {
        [
            SetkaRoomInfoTab(title: L10n.screenMediaBrowserListModeMedia,
                             subtitle: "Фото и видео",
                             icon: \.image,
                             action: .processTapMediaEvents),
            SetkaRoomInfoTab(title: L10n.screenMediaBrowserListModeFiles,
                             subtitle: "Файлы и музыка",
                             icon: \.document,
                             action: .processTapMediaEvents),
            SetkaRoomInfoTab(title: "Закрепы",
                             subtitle: "Сообщения, которые закрепили",
                             icon: \.pin,
                             action: .processTapPinnedEvents),
            SetkaRoomInfoTab(title: L10n.screenPollsHistoryTitle,
                             subtitle: "Опросы комнаты",
                             icon: \.polls,
                             action: .processTapPolls)
        ]
    }

    private var profileInfoRows: [SetkaRoomInfoFact] {
        if context.viewState.dmRecipientInfo != nil {
            return setkaRecipientInfoRows().map { row in
                SetkaRoomInfoFact(title: row.title,
                                  value: row.value,
                                  accent: row.title == "Телефон" || row.title == "Почта")
            }
        }
        var rows: [SetkaRoomInfoFact] = []
        if let topic = context.viewState.topicSummary, !topic.characters.isEmpty {
            rows.append(SetkaRoomInfoFact(title: L10n.commonTopic, value: String(topic.characters), accent: false))
        }
        if let alias = context.viewState.details.canonicalAlias, !alias.isEmpty {
            rows.append(SetkaRoomInfoFact(title: "Адрес", value: alias, accent: true))
        }
        return rows
    }

    private func perform(_ action: SetkaRoomInfoAction) {
        switch action {
        case .call(let voice):
            context.send(viewAction: .processTapCall(isVoiceCall: voice))
        case .mute:
            context.send(viewAction: .processToggleMuteNotifications)
        case .media:
            context.send(viewAction: .processTapMediaEvents)
        case .people:
            context.send(viewAction: .processTapPeople)
        case .invite:
            context.send(viewAction: .processTapInvite)
        case .edit:
            context.send(viewAction: .processTapEdit)
        case .share:
            break
        case .more:
            showsMoreSheet = true
        }
    }

    @ViewBuilder
    private func infoChromeFill<S: Shape>(in shape: S) -> some View {
        if #available(iOS 26, *) {
            shape.fill(Color.clear).glassEffect(.regular, in: shape)
        } else {
            shape.fill(.ultraThinMaterial)
        }
    }
    
    private func setkaRecipientInfoRows() -> [(title: String, value: String)] {
        var rows: [(title: String, value: String)] = []
        let profile = context.viewState.setkaRecipientProfile
        
        if let phone = profile?.phone?.trimmingCharacters(in: .whitespacesAndNewlines),
           !phone.isEmpty {
            rows.append(("Телефон", phone))
        }
        
        if let email = profile?.email?.trimmingCharacters(in: .whitespacesAndNewlines),
           !email.isEmpty {
            rows.append(("Почта", email))
        }
        
        if let bio = profile?.bio?.trimmingCharacters(in: .whitespacesAndNewlines),
           !bio.isEmpty {
            rows.append(("О себе", bio))
        }
        
        return rows
    }

    @ViewBuilder
    private var topicSection: some View {
        if context.viewState.hasTopicSection,
           context.viewState.topicSummary?.characters.isEmpty != false {
            Section {
                ListRow(label: .plain(title: L10n.screenRoomDetailsAddTopicTitle),
                        kind: .button { context.send(viewAction: .processTapAddTopic) })
                    .accessibilityIdentifier(A11yIdentifiers.roomDetailsScreen.addTopic)
            } header: {
                Text(L10n.commonTopic)
                    .compoundListSectionHeader()
            }
        }
    }
    
    private var inviteToNewRoomSection: some View {
        Section {
            ListRow(label: .default(title: L10n.actionInvite, icon: \.userAdd),
                    kind: .navigationLink {
                        context.send(viewAction: .processTapInvite)
                    })
        }
    }
    
    private var configurationSection: some View {
        Section {
            ListRow(label: .default(title: L10n.screenRoomDetailsNotificationTitle, icon: \.notifications),
                    details: context.viewState.notificationSettingsState.isLoading ? .isWaiting(true)
                        : context.viewState.notificationSettingsState.isError ? .systemIcon(.exclamationmarkCircle)
                        : .title(context.viewState.notificationSettingsState.label),
                    kind: .navigationLink {
                        context.send(viewAction: .processTapNotifications)
                    })
                    .disabled(context.viewState.notificationSettingsState.isLoading)
                    .accessibilityIdentifier(A11yIdentifiers.roomDetailsScreen.notifications)
            
            ListRow(label: .default(title: L10n.commonFavourite, icon: \.favourite),
                    kind: .toggle($context.isFavourite))
                .accessibilityIdentifier(A11yIdentifiers.roomDetailsScreen.favourite)
                .onChange(of: context.isFavourite) { _, newValue in
                    context.send(viewAction: .toggleFavourite(isFavourite: newValue))
                }
            
            if context.viewState.canSeeSecurityAndPrivacy {
                ListRow(label: .default(title: L10n.screenRoomDetailsSecurityAndPrivacyTitle, icon: \.lock),
                        kind: .navigationLink {
                            context.send(viewAction: .processTapSecurityAndPrivacy)
                        })
            }
        }
    }
    
    private var peopleSection: some View {
        Section {
            if context.viewState.hasMemberIdentityVerificationStateViolations {
                ListRow(label: .default(title: L10n.commonPeople, icon: \.user),
                        details: .icon(CompoundIcon(\.infoSolid).foregroundStyle(.compound.iconCriticalPrimary)),
                        kind: .navigationLink {
                            context.send(viewAction: .processTapPeople)
                        })
                        .accessibilityIdentifier(A11yIdentifiers.roomDetailsScreen.people)
                
            } else {
                ListRow(label: .default(title: L10n.commonPeople, icon: \.user),
                        details: .title(String(context.viewState.joinedMembersCount)),
                        kind: .navigationLink {
                            context.send(viewAction: .processTapPeople)
                        })
                        .accessibilityIdentifier(A11yIdentifiers.roomDetailsScreen.people)
            }
            
            if context.viewState.canSeeKnockingRequests {
                ListRow(label: .default(title: L10n.screenRoomDetailsRequestsToJoinTitle, icon: \.askToJoin),
                        details: context.viewState.knockRequestsCount > 0 ? .counter(context.viewState.knockRequestsCount) : nil,
                        kind: .navigationLink {
                            context.send(viewAction: .processTapRequestsToJoin)
                        })
            }
            
            if context.viewState.canEditRolesOrPermissions, context.viewState.dmRecipientInfo == nil {
                ListRow(label: .default(title: L10n.screenRoomDetailsRolesAndPermissions, icon: \.admin),
                        kind: .navigationLink {
                            context.send(viewAction: .processTapRolesAndPermissions)
                        })
            }
        }
    }
    
    @ViewBuilder
    private var securitySection: some View {
        if context.viewState.isEncrypted {
            Section {
                ListRow(label: .default(title: L10n.screenRoomDetailsEncryptionEnabledTitle,
                                        description: L10n.screenRoomDetailsEncryptionEnabledSubtitle,
                                        icon: \.lock),
                        kind: .label)
                    .accessibilityAddTraits(.isHeader)
            } header: {
                Text(L10n.commonSecurity)
                    .compoundListSectionHeader()
            }
        }
    }
    
    private func ignoreUserSection(user: RoomMemberDetails) -> some View {
        Section {
            ListRow(label: .default(title: user.isIgnored ? L10n.screenDmDetailsUnblockUser : L10n.screenDmDetailsBlockUser,
                                    icon: \.block,
                                    role: user.isIgnored ? nil : .destructive),
                    details: .isWaiting(context.viewState.isProcessingIgnoreRequest),
                    kind: .button {
                        context.send(viewAction: user.isIgnored ? .processTapUnignore : .processTapIgnore)
                    })
                    .disabled(context.viewState.isProcessingIgnoreRequest)
        }
    }
    
    private var reportRoomSection: some View {
        Section {
            if context.viewState.reportRoomEnabled {
                ListRow(label: .action(title: L10n.actionReportRoom,
                                       icon: \.chatProblem,
                                       role: .destructive),
                        kind: .button { context.send(viewAction: .processTapReport) })
            }
        }
    }
    
    private var leaveRoomSection: some View {
        Section {
            ListRow(label: .action(title: L10n.screenRoomDetailsLeaveRoomTitle,
                                   icon: \.leave,
                                   role: .destructive),
                    kind: .button { context.send(viewAction: .processTapLeave) })
        }
    }
    
    @ViewBuilder
    private func leaveRoomAlertActions(_ item: LeaveRoomAlertItem) -> some View {
        Button(item.cancelTitle, role: .cancel) { }
        Button(item.confirmationTitle, role: .destructive) {
            context.send(viewAction: .confirmLeave)
        }
    }
    
    private func leaveRoomAlertMessage(_ item: LeaveRoomAlertItem) -> some View {
        Text(item.subtitle)
    }
    
    @ViewBuilder
    private func blockUserAlertActions(_ item: RoomDetailsScreenViewStateBindings.IgnoreUserAlertItem) -> some View {
        Button(item.cancelTitle, role: .cancel) { }
        Button(item.confirmationTitle,
               role: item.action == .ignore ? .destructive : nil) {
            context.send(viewAction: item.viewAction)
        }
    }
    
    private func blockUserAlertMessage(_ item: RoomDetailsScreenViewStateBindings.IgnoreUserAlertItem) -> some View {
        Text(item.description)
    }
}

/// Coalesces scroll callbacks to one update per turn and ignores sub-point jitter.
/// A raw KVO observer was allocating a task on every offset tick and redrawing the profile in a loop.
private final class SetkaRoomInfoScrollBridge {
    var onUpdate: ((CGFloat, CGFloat) -> Void)?
    private var observation: NSKeyValueObservation?
    private var scheduled = false
    private var offset: CGFloat = 0
    private var inset: CGFloat = 0

    func bind(_ scrollView: UIScrollView) {
        guard observation == nil else { return }
        observation = scrollView.observe(\.contentOffset, options: [.initial, .new]) { [weak self] scrollView, _ in
            guard let self else { return }
            let inset = scrollView.adjustedContentInset.top
            self.inset = inset
            self.offset = max(0, scrollView.contentOffset.y + inset)
            guard !scheduled else { return }
            scheduled = true
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.scheduled = false
                self.onUpdate?(self.offset, self.inset)
            }
        }
    }
}

private struct SetkaRoomInfoFact {
    let title: String
    let value: String
    let accent: Bool
}

private struct SetkaRoomInfoTab {
    let title: String
    let subtitle: String
    let icon: KeyPath<CompoundIcons, Image>
    let action: RoomDetailsScreenViewAction
}

private enum SetkaRoomInfoAction: Identifiable {
    case call(voice: Bool)
    case mute
    case media
    case people
    case invite
    case edit
    case share(URL)
    case more

    var id: String {
        switch self {
        case .call(let voice):
            "call-\(voice)"
        case .mute:
            "mute"
        case .media:
            "media"
        case .people:
            "people"
        case .invite:
            "invite"
        case .edit:
            "edit"
        case .share(let url):
            "share-\(url.absoluteString)"
        case .more:
            "more"
        }
    }

    var isMute: Bool {
        if case .mute = self { return true }
        return false
    }

    @MainActor
    func title(in state: RoomDetailsScreenViewState) -> String {
        switch self {
        case .call(let voice):
            voice ? L10n.actionCall : L10n.commonVideo
        case .mute:
            state.notificationShortcutButtonTitle
        case .media:
            L10n.screenMediaBrowserTitle
        case .people:
            L10n.commonPeople
        case .invite:
            L10n.actionInvite
        case .edit:
            L10n.actionEdit
        case .share:
            L10n.actionShare
        case .more:
            "Ещё"
        }
    }

    @MainActor
    func icon(in state: RoomDetailsScreenViewState) -> KeyPath<CompoundIcons, Image> {
        switch self {
        case .call(let voice):
            voice ? \.voiceCall : \.videoCall
        case .mute:
            state.notificationShortcutButtonIcon
        case .media:
            \.image
        case .people:
            \.user
        case .invite:
            \.userAdd
        case .edit:
            \.edit
        case .share:
            \.shareIos
        case .more:
            \.settings
        }
    }
}

private struct SetkaRoomInfoPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(duration: 0.28, bounce: 0.2), value: configuration.isPressed)
    }
}

// MARK: - Previews

import MatrixRustSDK

struct RoomDetailsScreen_Previews: PreviewProvider, TestablePreview {
    static let genericWorldReadableRoomViewModel = makeGenericRoomViewModel(historyVisibility: .worldReadable)
    static let genericJoinedRoomViewModel = makeGenericRoomViewModel(historyVisibility: .joined)
    static let simpleRoomViewModel = makeSimpleRoomViewModel()
    static let dmRoomViewModel = makeDMViewModel(verificationState: .notVerified)
    static let dmRoomVerifiedViewModel = makeDMViewModel(verificationState: .verified)
    static let dmRoomVerificationViolationViewModel = makeDMViewModel(verificationState: .verificationViolation)
    
    static var previews: some View {
        RoomDetailsScreen(context: genericJoinedRoomViewModel.context)
            .snapshotPreferences(expect: genericJoinedRoomViewModel.context.observe(\.viewState.permalink).map { $0 != nil })
            .previewDisplayName("Generic Room - Joined History Visibility")
            .previewLayout(.sizeThatFits)
            .frame(height: 1400)
        
        RoomDetailsScreen(context: genericWorldReadableRoomViewModel.context)
            .snapshotPreferences(expect: genericWorldReadableRoomViewModel.context.observe(\.viewState.permalink).map { $0 != nil })
            .previewDisplayName("Generic Room - World Readable History Visibility")
            .previewLayout(.sizeThatFits)
            .frame(height: 1400)
        
        RoomDetailsScreen(context: simpleRoomViewModel.context)
            .snapshotPreferences(expect: simpleRoomViewModel.context.observe(\.viewState.permalink).map { $0 != nil })
            .previewDisplayName("Simple Room")
            .previewLayout(.sizeThatFits)
            .frame(height: 1200)
        
        RoomDetailsScreen(context: dmRoomViewModel.context)
            .snapshotPreferences(expect: dmRoomViewModel.context.observe(\.viewState.accountOwner).map { $0 != nil })
            .previewDisplayName("DM Room")
            .previewLayout(.sizeThatFits)
            .frame(height: 1350)
        
        RoomDetailsScreen(context: dmRoomVerifiedViewModel.context)
            .snapshotPreferences(expect: dmRoomVerifiedViewModel.context.observe(\.viewState.dmRecipientInfo?.verificationState).map { $0 == .verified })
            .previewDisplayName("DM Room Verified")
            .previewLayout(.sizeThatFits)
            .frame(height: 1350)
        
        RoomDetailsScreen(context: dmRoomVerificationViolationViewModel.context)
            .snapshotPreferences(expect: dmRoomVerificationViolationViewModel.context.observe(\.viewState.accountOwner).map { $0 != nil })
            .previewDisplayName("DM Room Verification Violation")
            .previewLayout(.sizeThatFits)
            .frame(height: 1350)
    }
    
    private static func makeGenericRoomViewModel(historyVisibility: RoomHistoryVisibility) -> RoomDetailsScreenViewModel {
        let knockRequests: [KnockRequestProxyMock] = [.init()]
        
        let members: [RoomMemberProxyMock] = [
            .mockMeAdmin,
            .mockAlice,
            .mockBob,
            .mockCharlie
        ]
        
        let roomProxy = JoinedRoomProxyMock(.init(id: "room_a_id",
                                                  name: "Room A",
                                                  topic: """
                                                  Discussions about Element X iOS | https://github.com/vector-im/element-x-ios
                                                  
                                                  Feature Status: https://github.com/vector-im/element-x-ios/issues/1225
                                                  
                                                  App Store: https://apple.co/3r6LJHZ
                                                  TestFlight: https://testflight.apple.com/join/uZbeZCOi
                                                  """,
                                                  isDirect: false,
                                                  isEncrypted: true,
                                                  canonicalAlias: "#alias:domain.com",
                                                  historyVisibility: historyVisibility,
                                                  members: members,
                                                  knockRequestsState: .loaded(knockRequests),
                                                  joinRule: .knock))
        
        let notificationSettingsProxyMockConfiguration = NotificationSettingsProxyMockConfiguration()
        notificationSettingsProxyMockConfiguration.roomMode.isDefault = false
        
        let notificationSettingsProxy = NotificationSettingsProxyMock(with: notificationSettingsProxyMockConfiguration)
        
        return .init(roomProxy: roomProxy,
                     userSession: UserSessionMock(.init()),
                     analyticsService: AnalyticsServiceMock(.init()),
                     userIndicatorController: UserIndicatorControllerMock(),
                     notificationSettingsProxy: notificationSettingsProxy,
                     attributedStringBuilder: AttributedStringBuilder(mentionBuilder: MentionBuilder()),
                     appSettings: .volatile())
    }
    
    private static func makeSimpleRoomViewModel() -> RoomDetailsScreenViewModel {
        let knockRequests: [KnockRequestProxyMock] = [.init()]
        
        let members: [RoomMemberProxyMock] = [
            .mockMeAdmin,
            .mockAlice,
            .mockBob,
            .mockCharlie
        ]
        let roomProxy = JoinedRoomProxyMock(.init(id: "simple_room_id",
                                                  name: "Room A",
                                                  isDirect: false,
                                                  isEncrypted: false,
                                                  members: members,
                                                  knockRequestsState: .loaded(knockRequests),
                                                  joinRule: .knock))
        
        let notificationSettingsProxy = NotificationSettingsProxyMock(with: .init())
        
        return .init(roomProxy: roomProxy,
                     userSession: UserSessionMock(.init()),
                     analyticsService: AnalyticsServiceMock(.init()),
                     userIndicatorController: UserIndicatorControllerMock(),
                     notificationSettingsProxy: notificationSettingsProxy,
                     attributedStringBuilder: AttributedStringBuilder(mentionBuilder: MentionBuilder()),
                     appSettings: .volatile())
    }
    
    private static func makeDMViewModel(verificationState: UserIdentityVerificationState) -> RoomDetailsScreenViewModel {
        let members: [RoomMemberProxyMock] = [
            .mockMe,
            .mockDan
        ]
        
        let roomProxy = JoinedRoomProxyMock(.init(id: "dm_room_id",
                                                  name: "Dan",
                                                  topic: "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut labore et dolore magna aliqua.",
                                                  isDirect: true,
                                                  isEncrypted: true,
                                                  members: members,
                                                  heroes: [.mockDan]))
        
        let clientProxyMock = ClientProxyMock(.init())
        
        clientProxyMock.userIdentityForFallBackToServerClosure = { userID, _ in
            let identity = switch userID {
            case RoomMemberProxyMock.mockDan.userID:
                UserIdentityProxyMock(.init(verificationState: verificationState))
            default:
                UserIdentityProxyMock(.init())
            }
            
            return .success(identity)
        }
        
        let notificationSettingsProxy = NotificationSettingsProxyMock(with: .init())
        
        return .init(roomProxy: roomProxy,
                     userSession: UserSessionMock(.init(clientProxy: clientProxyMock)),
                     analyticsService: AnalyticsServiceMock(.init()),
                     userIndicatorController: UserIndicatorControllerMock(),
                     notificationSettingsProxy: notificationSettingsProxy,
                     attributedStringBuilder: AttributedStringBuilder(mentionBuilder: MentionBuilder()),
                     appSettings: .volatile())
    }
}
