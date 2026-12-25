//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct SetkaCustomizationScreenView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var context: SetkaCustomizationScreenViewModel.Context
    var mediaProvider: MediaProviderProtocol?
    @State private var showImportPicker = false
    @State private var exportDocument: SetkaThemeDocument?
    @State private var showExportPicker = false
    @State private var showResetConfirmation = false
    @State private var subpage: SetkaCustomizationSubpage?

    var body: some View {
        Form {
            themeSection
            chatSection
            moreSection
            themeFileSection
        }
        .compoundList()
        .navigationTitle(UntranslatedL10n.screenSettingsAppearance)
        .navigationBarTitleDisplayMode(.inline)
        .setkaLoadingOverlay(context.viewState.isUploadingHomeBackground, message: UntranslatedL10n.screenSetkaCustomizationUploadingBackground)
        .navigationDestination(item: $subpage) { subpage in
            SetkaCustomizationSubpageView(subpage: subpage, context: context)
        }
        .fileImporter(isPresented: $showImportPicker, allowedContentTypes: [.setkaTheme, .json]) { result in
            if case .success(let url) = result {
                let needsAccess = url.startAccessingSecurityScopedResource()
                defer { if needsAccess { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) {
                    context.send(viewAction: .importTheme(data))
                }
            }
        }
        .fileExporter(isPresented: $showExportPicker,
                      document: exportDocument,
                      contentType: .setkaTheme,
                      defaultFilename: "setka-theme-\(Int(Date().timeIntervalSince1970))") { _ in
            exportDocument = nil
        }
        .confirmationDialog(UntranslatedL10n.screenSetkaCustomizationResetAppearanceTitle, isPresented: $showResetConfirmation, titleVisibility: .visible) {
            Button(UntranslatedL10n.screenSetkaCustomizationReset, role: .destructive) {
                context.send(viewAction: .resetToDefaults)
            }
        } message: {
            Text(UntranslatedL10n.screenSetkaCustomizationResetMessage)
        }
    }

    // MARK: - Sections

    private var themeSection: some View {
        Section {
            Picker(UntranslatedL10n.screenSetkaCustomizationTheme, selection: Binding(get: { context.viewState.appAppearance },
                                                                                      set: { context.send(viewAction: .updateAppAppearance($0)) })) {
                Text(L10n.themeSystem).tag(AppAppearance.system)
                Text(L10n.themeLight).tag(AppAppearance.light)
                Text(L10n.themeDark).tag(AppAppearance.dark)
            }
            .pickerStyle(.segmented)

            SetkaAccentColorPaletteRow(accentColorHex: context.viewState.accentColorHex) { hex in
                context.send(viewAction: .updateColor(.accent, hex))
            }
        } header: {
            Text(UntranslatedL10n.screenSetkaCustomizationThemeAndColor)
                .compoundListSectionHeader()
        }
    }

    private var chatSection: some View {
        Section {
            Picker(UntranslatedL10n.screenSetkaCustomizationChatWallpapers, selection: Binding(get: { defaultWallpaperSelection },
                                                                                               set: { context.send(viewAction: .updateDefaultRoomWallpaperStyle($0 == "none" ? "" : $0)) })) {
                Text(UntranslatedL10n.screenSetkaCustomizationWallpaperNone).tag("none")
                Text(UntranslatedL10n.screenSetkaCustomizationWallpaperAuto).tag(SetkaRoomWallpaperStyles.auto)
                Text(UntranslatedL10n.screenSetkaCustomizationWallpaperLight).tag(SetkaRoomWallpaperStyles.light)
                Text(UntranslatedL10n.screenSetkaCustomizationWallpaperDark).tag(SetkaRoomWallpaperStyles.dark)
            }

            SetkaCustomizationSliderRow(title: UntranslatedL10n.screenSetkaCustomizationTextSize,
                                        valueText: percentText(context.viewState.messageScale),
                                        value: context.viewState.messageScale,
                                        range: 0.85...1.4,
                                        step: 0.05) {
                context.send(viewAction: .updateMessageScale($0))
            }
        } header: {
            Text(UntranslatedL10n.screenSetkaCustomizationChats)
                .compoundListSectionHeader()
        } footer: {
            Text(UntranslatedL10n.screenSetkaCustomizationChatsFooter)
                .compoundListSectionFooter()
        }
    }

    private var moreSection: some View {
        Section {
            ForEach(SetkaCustomizationSubpage.allCases) { page in
                ListRow(label: .default(title: page.title, description: page.summary, icon: page.icon),
                        kind: .navigationLink { subpage = page })
            }
        } header: {
            Text(UntranslatedL10n.screenSetkaCustomizationMore)
                .compoundListSectionHeader()
        }
    }

    private var themeFileSection: some View {
        Section {
            ListRow(label: .action(title: UntranslatedL10n.screenSetkaCustomizationExportTheme, icon: \.shareIos),
                    kind: .button {
                        if let data = exportThemeData() {
                            exportDocument = SetkaThemeDocument(data: data)
                            showExportPicker = true
                        }
                    })
            ListRow(label: .action(title: UntranslatedL10n.screenSetkaCustomizationImportTheme, icon: \.download),
                    kind: .button { showImportPicker = true })
            ListRow(label: .action(title: UntranslatedL10n.screenSetkaCustomizationResetAppearance, icon: \.restart, role: .destructive),
                    kind: .button { showResetConfirmation = true })
        } footer: {
            Text(UntranslatedL10n.screenSetkaCustomizationThemeFileFooter)
                .compoundListSectionFooter()
        }
    }

    // MARK: - Helpers

    private func percentText(_ scale: Float) -> String {
        "\(Int((scale * 100).rounded()))%"
    }

    /// Encodes the live customization as Android-compatible `.setkathemes` JSON.
    private func exportThemeData() -> Data? {
        let themeFile = SetkaThemeFile(customization: SetkaCustomizationStore.shared.customization)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(themeFile)
    }

    private var defaultWallpaperSelection: String {
        let style = context.viewState.defaultRoomWallpaperStyle
        switch style {
        case SetkaRoomWallpaperStyles.auto, SetkaRoomWallpaperStyles.light, SetkaRoomWallpaperStyles.dark:
            return style
        default:
            return "none"
        }
    }
}

// MARK: - Subpages

enum SetkaCustomizationSubpage: String, CaseIterable, Identifiable, Hashable {
    case chatColors
    case bubbles
    case homeScreen
    case calls
    case performance

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .chatColors: UntranslatedL10n.screenSetkaCustomizationChatColors
        case .bubbles: UntranslatedL10n.screenSetkaCustomizationBubbles
        case .homeScreen: UntranslatedL10n.screenSetkaCustomizationHomeScreen
        case .calls: UntranslatedL10n.screenSetkaCustomizationCalls
        case .performance: UntranslatedL10n.screenSetkaCustomizationPerformance
        }
    }

    var summary: String {
        switch self {
        case .chatColors: UntranslatedL10n.screenSetkaCustomizationChatColorsSubtitle
        case .bubbles: UntranslatedL10n.screenSetkaCustomizationBubblesSubtitle
        case .homeScreen: UntranslatedL10n.screenSetkaCustomizationHomeScreenSubtitle
        case .calls: UntranslatedL10n.screenSetkaCustomizationCallsSubtitle
        case .performance: UntranslatedL10n.screenSetkaCustomizationPerformanceSubtitle
        }
    }

    var icon: KeyPath<CompoundIcons, Image> {
        switch self {
        case .chatColors: \.chat
        case .bubbles: \.image
        case .homeScreen: \.room
        case .calls: \.voiceCallSolid
        case .performance: \.chart
        }
    }
}

private struct SetkaCustomizationSubpageView: View {
    let subpage: SetkaCustomizationSubpage
    @Bindable var context: SetkaCustomizationScreenViewModel.Context
    @State private var homeBackgroundPickerItem: PhotosPickerItem?

    var body: some View {
        Form {
            switch subpage {
            case .chatColors: chatColorsSections
            case .bubbles: bubblesSections
            case .homeScreen: homeScreenSections
            case .calls: callsSections
            case .performance: performanceSections
            }
        }
        .compoundList()
        .navigationTitle(subpage.title)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: homeBackgroundPickerItem) { _, newItem in
            guard let newItem else { return }
            Task { await loadPickedHomeBackground(newItem) }
        }
    }

    // MARK: Chat colours

    @ViewBuilder
    private var chatColorsSections: some View {
        Section {
            SetkaOutgoingBubblePreview(fromHex: context.viewState.outgoingBubbleColorHex,
                                       toHex: context.viewState.outgoingBubbleGradientToColorHex,
                                       radius: CGFloat(context.viewState.bubbleRadius))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(SetkaOutgoingBubblePreset.all) { preset in
                        Button {
                            context.send(viewAction: .updateColor(.outgoingBubble, preset.from))
                            context.send(viewAction: .updateColor(.outgoingBubbleGradientTo, preset.to))
                        } label: {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(LinearGradient(colors: [preset.fromColor, preset.toColor],
                                                     startPoint: .topLeading,
                                                     endPoint: .bottomTrailing))
                                .frame(width: 44, height: 44)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(.white.opacity(0.45), lineWidth: 1)
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(preset.title)
                    }
                }
                .padding(.vertical, 4)
            }
        } header: {
            Text("Свои сообщения")
                .compoundListSectionHeader()
        } footer: {
            Text("Превью обновляется сразу. Цвет применяется к вашим пузырям в чатах.")
                .compoundListSectionFooter()
        }

        Section {
            colorRow(title: UntranslatedL10n.screenSetkaCustomizationHeaderBackground, target: .topBarBackground, hex: context.viewState.topBarBackgroundColorHex)
            colorRow(title: UntranslatedL10n.screenSetkaCustomizationHeaderText, target: .topBarText, hex: context.viewState.topBarTextColorHex)
            colorRow(title: UntranslatedL10n.screenSetkaCustomizationComposer, target: .composerBackground, hex: context.viewState.composerBackgroundColorHex)
        } header: {
            Text(UntranslatedL10n.screenSetkaCustomizationHeaderAndComposer)
                .compoundListSectionHeader()
        }

        Section {
            colorRow(title: UntranslatedL10n.screenSetkaCustomizationIncoming, target: .incomingBubble, hex: context.viewState.incomingBubbleColorHex)
            colorRow(title: UntranslatedL10n.screenSetkaCustomizationIncomingGradient, target: .incomingBubbleGradientTo, hex: context.viewState.incomingBubbleGradientToColorHex)
            colorRow(title: UntranslatedL10n.screenSetkaCustomizationOutgoing, target: .outgoingBubble, hex: context.viewState.outgoingBubbleColorHex)
            colorRow(title: UntranslatedL10n.screenSetkaCustomizationOutgoingGradient, target: .outgoingBubbleGradientTo, hex: context.viewState.outgoingBubbleGradientToColorHex)
        } header: {
            Text(UntranslatedL10n.screenSetkaCustomizationMessageBubbles)
                .compoundListSectionHeader()
        } footer: {
            Text(UntranslatedL10n.screenSetkaCustomizationBubblesFooter)
                .compoundListSectionFooter()
        }

        Section {
            colorRow(title: UntranslatedL10n.screenSetkaCustomizationServiceBubble, target: .serviceBubble, hex: context.viewState.serviceBubbleColorHex)
            colorRow(title: UntranslatedL10n.screenSetkaCustomizationText, target: .serviceText, hex: context.viewState.serviceTextColorHex)
        } header: {
            Text(UntranslatedL10n.screenSetkaCustomizationServiceMessages)
                .compoundListSectionHeader()
        }
    }

    // MARK: Bubbles

    @ViewBuilder
    private var bubblesSections: some View {
        Section {
            SetkaCustomizationSliderRow(title: UntranslatedL10n.screenSetkaCustomizationCornerRadius,
                                        valueText: "\(context.viewState.bubbleRadius)",
                                        value: Float(context.viewState.bubbleRadius),
                                        range: 0...24,
                                        step: 1) {
                context.send(viewAction: .updateBubbleRadius(Int($0)))
            }
            SetkaCustomizationSliderRow(title: UntranslatedL10n.screenSetkaCustomizationBubbleWidth,
                                        valueText: "\(context.viewState.bubbleWidthPercent)%",
                                        value: Float(context.viewState.bubbleWidthPercent),
                                        range: 50...95,
                                        step: 1) {
                context.send(viewAction: .updateBubbleWidth(Int($0)))
            }
        } header: {
            Text(UntranslatedL10n.screenSetkaCustomizationBubblesHeader)
                .compoundListSectionHeader()
        }

        Section {
            SetkaCustomizationSliderRow(title: UntranslatedL10n.screenSetkaCustomizationWallpaperDimming,
                                        valueText: "\(context.viewState.timelineOverlayOpacity)%",
                                        value: Float(context.viewState.timelineOverlayOpacity),
                                        range: 0...100,
                                        step: 1) {
                context.send(viewAction: .updateTimelineOverlayOpacity(Int($0)))
            }
            SetkaCustomizationSliderRow(title: UntranslatedL10n.screenSetkaCustomizationWallpaperBlur,
                                        valueText: "\(context.viewState.wallpaperBlur)",
                                        value: Float(context.viewState.wallpaperBlur),
                                        range: 0...40,
                                        step: 1) {
                context.send(viewAction: .updateWallpaperBlur(Int($0)))
            }
            SetkaCustomizationSliderRow(title: UntranslatedL10n.screenSetkaCustomizationComposerOpacity,
                                        valueText: "\(context.viewState.composerBackgroundOpacity)%",
                                        value: Float(context.viewState.composerBackgroundOpacity),
                                        range: 50...100,
                                        step: 1) {
                context.send(viewAction: .updateComposerOpacity(Int($0)))
            }
        } header: {
            Text(UntranslatedL10n.screenSetkaCustomizationChatBackground)
                .compoundListSectionHeader()
        }
    }

    // MARK: Home screen

    @ViewBuilder
    private var homeScreenSections: some View {
        Section {
            colorRow(title: UntranslatedL10n.screenSetkaCustomizationBackgroundColor, target: .homeBackground, hex: context.viewState.homeBackgroundColorHex)

            if context.viewState.isUploadingHomeBackground {
                SetkaLoadingView(message: UntranslatedL10n.screenSetkaCustomizationUploadingBackground, style: .compact)
            } else {
                PhotosPicker(selection: $homeBackgroundPickerItem, matching: .images) {
                    Label(context.viewState.homeBackgroundImageURLString.isEmpty ? UntranslatedL10n.screenSetkaCustomizationChoosePhoto : UntranslatedL10n.screenSetkaCustomizationReplacePhoto,
                          systemImage: "photo.on.rectangle")
                }
            }

            if !context.viewState.homeBackgroundImageURLString.isEmpty {
                Button(UntranslatedL10n.screenSetkaCustomizationRemovePhoto, role: .destructive) {
                    context.send(viewAction: .clearHomeBackgroundImage)
                }
            }

            ListRow(label: .plain(title: UntranslatedL10n.screenSetkaCustomizationBackgroundMotion),
                    kind: .toggle(Binding(get: { context.viewState.homeBackgroundMotionEnabled },
                                          set: { _ in context.send(viewAction: .toggleHomeBackgroundMotion) })))
        } header: {
            Text(UntranslatedL10n.screenSetkaCustomizationBackground)
                .compoundListSectionHeader()
        }

        Section {
            ListRow(label: .plain(title: UntranslatedL10n.screenSetkaCustomizationTransparentChatList),
                    kind: .toggle(Binding(get: { context.viewState.transparentRoomList },
                                          set: { _ in context.send(viewAction: .toggleTransparentRoomList) })))

            if context.viewState.transparentRoomList {
                ListRow(label: .plain(title: UntranslatedL10n.screenSetkaCustomizationChatsInBubbles),
                        kind: .toggle(Binding(get: { context.viewState.transparentRoomListBubbles },
                                              set: { _ in context.send(viewAction: .toggleTransparentRoomListBubbles) })))

                if context.viewState.transparentRoomListBubbles {
                    SetkaCustomizationSliderRow(title: UntranslatedL10n.screenSetkaCustomizationBubbleOpacity,
                                                valueText: "\(context.viewState.roomListBubbleOpacity)%",
                                                value: Float(context.viewState.roomListBubbleOpacity),
                                                range: 40...95,
                                                step: 1) {
                        context.send(viewAction: .updateRoomListBubbleOpacity(Int($0)))
                    }
                    colorRow(title: UntranslatedL10n.screenSetkaCustomizationBubbleColor, target: .roomListBubble, hex: context.viewState.roomListBubbleColorHex)
                }
            }
        } header: {
            Text(UntranslatedL10n.screenSetkaCustomizationChatList)
                .compoundListSectionHeader()
        } footer: {
            Text(UntranslatedL10n.screenSetkaCustomizationTransparentListFooter)
                .compoundListSectionFooter()
        }

        Section {
            SetkaCustomizationSliderRow(title: UntranslatedL10n.screenSetkaCustomizationInterfaceScale,
                                        valueText: "\(Int((context.viewState.uiScale * 100).rounded()))%",
                                        value: context.viewState.uiScale,
                                        range: 0.8...1.5,
                                        step: 0.05) {
                context.send(viewAction: .updateUIScale($0))
            }
        }
    }

    // MARK: Calls

    private var callsSections: some View {
        Section {
            Picker(UntranslatedL10n.screenSetkaCustomizationAudioCallBackground, selection: Binding(get: { context.viewState.callAudioBackgroundStyle },
                                                                                                    set: { context.send(viewAction: .updateCallAudioBackgroundStyle($0)) })) {
                Text(UntranslatedL10n.screenSetkaCustomizationGradient).tag(SetkaCallAudioBackgroundStyles.gradient)
                Text(UntranslatedL10n.screenSetkaCustomizationChatWallpaper).tag(SetkaCallAudioBackgroundStyles.wallpaper)
            }
            ListRow(label: .plain(title: UntranslatedL10n.screenSetkaCustomizationEarpieceDefault),
                    kind: .toggle(Binding(get: { context.viewState.callPreferEarpieceByDefault },
                                          set: { _ in context.send(viewAction: .toggleCallPreferEarpieceByDefault) })))
            ListRow(label: .plain(title: UntranslatedL10n.screenSetkaCustomizationProximitySensor),
                    kind: .toggle(Binding(get: { context.viewState.callProximitySensorEnabled },
                                          set: { _ in context.send(viewAction: .toggleCallProximitySensorEnabled) })))
        }
    }

    // MARK: Performance

    @ViewBuilder
    private var performanceSections: some View {
        Section {
            ListRow(label: .plain(title: UntranslatedL10n.screenSetkaCustomizationChatAnimations),
                    kind: .toggle(Binding(get: { context.viewState.enableChatAnimations },
                                          set: { _ in context.send(viewAction: .toggleChatAnimations) })))
            ListRow(label: .plain(title: UntranslatedL10n.screenSetkaCustomizationBlurEffects),
                    kind: .toggle(Binding(get: { context.viewState.enableBlurEffects },
                                          set: { _ in context.send(viewAction: .toggleBlurEffects) })))
            SetkaCustomizationSliderRow(title: UntranslatedL10n.screenSetkaCustomizationMessagesOnOpen,
                                        valueText: "\(context.viewState.initialTimelineItemCount)",
                                        value: Float(context.viewState.initialTimelineItemCount),
                                        range: 1...50,
                                        step: 1) {
                context.send(viewAction: .updateInitialTimelineItemCount(Int($0)))
            }
        } footer: {
            Text(UntranslatedL10n.screenSetkaCustomizationPerformanceFooter)
                .compoundListSectionFooter()
        }

        Section {
            ListRow(label: .plain(title: UntranslatedL10n.screenSetkaCustomizationShowEncryptionStatus),
                    kind: .toggle(Binding(get: { context.viewState.showEncryptionStatus },
                                          set: { _ in context.send(viewAction: .toggleEncryptionStatus) })))
        }
    }

    // MARK: Rows

    private func colorRow(title: String, target: SetkaColorTarget, hex: String) -> some View {
        HStack(spacing: 8) {
            ColorPicker(title, selection: Binding(get: { SetkaCustomization.parseColor(hex) ?? .clear },
                                                  set: { context.send(viewAction: .updateColor(target, $0.setkaHexString)) }),
                        supportsOpacity: true)

            if !hex.isEmpty {
                Button {
                    context.send(viewAction: .updateColor(target, ""))
                } label: {
                    CompoundIcon(\.close, size: .small, relativeTo: .compound.bodyMD)
                        .foregroundColor(.compound.iconSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(UntranslatedL10n.screenSetkaCustomizationResetColor)
            }
        }
    }

    private func loadPickedHomeBackground(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self) else { return }
        let mimeType = item.supportedContentTypes.first?.preferredMIMEType ?? "image/jpeg"
        context.send(viewAction: .setHomeBackgroundImage(data, mimeType))
        homeBackgroundPickerItem = nil
    }
}

// MARK: - Rows

private struct SetkaCustomizationSliderRow: View {
    let title: String
    let valueText: String
    let value: Float
    let range: ClosedRange<Float>
    let step: Float
    let onChange: (Float) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.compound.bodyMD)
                    .foregroundStyle(.compound.textPrimary)
                Spacer()
                Text(valueText)
                    .font(.compound.bodyMD)
                    .foregroundStyle(.compound.textSecondary)
                    .monospacedDigit()
            }
            Slider(value: Binding(get: { value }, set: onChange), in: range, step: step)
        }
    }
}

/// Telegram-style row of preset accent swatches plus a custom picker.
private struct SetkaAccentColorPaletteRow: View {
    let accentColorHex: String
    let onSelect: (String) -> Void

    private static let presets = ["#E53935", "#FB8C00", "#43A047", "#00ACC1", "#1E88E5", "#8E24AA", "#D81B60"]

    private var selectedHex: String {
        accentColorHex.isEmpty ? SetkaCustomization.defaultAccentColorHex : accentColorHex.uppercased()
    }

    private var isCustom: Bool {
        !Self.presets.contains(selectedHex)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(UntranslatedL10n.screenSetkaCustomizationAccentColor)
                .font(.compound.bodyMD)
                .foregroundStyle(.compound.textPrimary)

            HStack(spacing: 0) {
                ForEach(Self.presets, id: \.self) { hex in
                    Button {
                        onSelect(hex)
                    } label: {
                        swatch(color: SetkaCustomization.parseColor(hex) ?? .clear, isSelected: selectedHex == hex)
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                }

                ColorPicker("", selection: Binding(get: { SetkaCustomization.parseColor(selectedHex) ?? .clear },
                                                   set: { onSelect($0.setkaHexString) }),
                            supportsOpacity: false)
                    .labelsHidden()
                    .overlay {
                        if isCustom {
                            Circle()
                                .strokeBorder(Color.compound.textPrimary, lineWidth: 2)
                                .padding(-4)
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(UntranslatedL10n.screenSetkaCustomizationCustomColor)
            }
        }
        .padding(.vertical, 4)
    }

    private func swatch(color: Color, isSelected: Bool) -> some View {
        Circle()
            .fill(color)
            .frame(width: 28, height: 28)
            .padding(4)
            .overlay {
                if isSelected {
                    Circle().strokeBorder(color, lineWidth: 2)
                }
            }
            .contentShape(Circle())
    }
}

// MARK: - Outgoing bubble preview

private struct SetkaOutgoingBubblePreset: Identifiable {
    let title: String
    let from: String
    let to: String

    var id: String {
        from + to
    }

    var fromColor: Color {
        SetkaCustomization.parseColor(from) ?? .blue
    }

    var toColor: Color {
        SetkaCustomization.parseColor(to) ?? fromColor
    }

    static let all: [SetkaOutgoingBubblePreset] = [
        .init(title: "Синий", from: "#2AABEE", to: "#229ED9"),
        .init(title: "Зелёный", from: "#5FD068", to: "#2E8B57"),
        .init(title: "Закат", from: "#FF7A59", to: "#C2418A"),
        .init(title: "Фиолетовый", from: "#7C5CFF", to: "#4C6FFF"),
        .init(title: "Ночь", from: "#1C1C1E", to: "#3A3A3C")
    ]
}

private struct SetkaOutgoingBubblePreview: View {
    let fromHex: String
    let toHex: String
    let radius: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            bubble("Привет! Как дела?", outgoing: false)
            HStack(spacing: 0) {
                Spacer(minLength: 36)
                bubble("Отлично, смотри какой цвет", outgoing: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.black.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func bubble(_ text: String, outgoing: Bool) -> some View {
        Text(text)
            .font(.compound.bodyMD)
            .foregroundStyle(outgoing ? Color.white : Color.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background { fill(outgoing: outgoing) }
    }

    @ViewBuilder
    private func fill(outgoing: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if outgoing, let from = SetkaCustomization.parseColor(fromHex) {
            let to = SetkaCustomization.parseColor(toHex) ?? from
            shape.fill(LinearGradient(colors: [from, to], startPoint: .topLeading, endPoint: .bottomTrailing))
        } else if outgoing {
            shape.fill(Color.compound._bgBubbleOutgoing)
        } else {
            shape.fill(Color.compound._bgBubbleIncoming)
        }
    }
}

// MARK: - Theme document

struct SetkaThemeDocument: FileDocument {
    static var readableContentTypes: [UTType] {
        [.setkaTheme, .json]
    }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

// MARK: - Color hex helper

extension Color {
    /// Serialises the colour to a hex string compatible with Android (`#RRGGBB` or `#AARRGGBB`).
    var setkaHexString: String {
        let uiColor = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard uiColor.getRed(&r, green: &g, blue: &b, alpha: &a) else { return "" }

        let red = Int((r * 255).rounded())
        let green = Int((g * 255).rounded())
        let blue = Int((b * 255).rounded())
        let alpha = Int((a * 255).rounded())

        if alpha < 255 {
            return String(format: "#%02X%02X%02X%02X", alpha, red, green, blue)
        }
        return String(format: "#%02X%02X%02X", red, green, blue)
    }
}

// MARK: - Previews

struct SetkaCustomizationScreenView_Previews: PreviewProvider, TestablePreview {
    static let viewModel = SetkaCustomizationScreenViewModel(store: SetkaCustomizationStore(userDefaults: UserDefaults(suiteName: "io.setka.preview") ?? .standard),
                                                             appSettings: .volatile())

    static var previews: some View {
        ElementNavigationStack {
            SetkaCustomizationScreenView(context: viewModel.context)
        }
    }
}
