//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

enum CompactMediaPlayerPlacement {
    case homeHeader
    case roomBanner
}

/// Mini-player bar only. Expanded UI is presented as a bottom sheet from `Application`.
struct CompactMediaPlayerView: View {
    @ObservedObject var model: CompactMediaPlayerModel
    let placement: CompactMediaPlayerPlacement
    @GestureState private var dragOffset: CGSize = .zero

    init(model: CompactMediaPlayerModel, placement: CompactMediaPlayerPlacement = .homeHeader) {
        self.model = model
        self.placement = placement
    }

    var body: some View {
        VStack(spacing: 0) {
            if model.isVisible, let item = model.currentItem {
                compactBar(item: item)
                    .offset(x: dragOffset.width)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.88), value: model.isVisible)
        .animation(.spring(response: 0.28, dampingFraction: 0.9), value: model.currentItem?.id)
    }

    // MARK: - Compact (Telegram mini-player)

    @ViewBuilder
    private func compactBar(item: CompactMediaPlayerItem) -> some View {
        switch placement {
        case .homeHeader:
            compactBarContent(item: item)
                .background(compactBackground)
        case .roomBanner:
            roomBannerBar(item: item)
        }
    }

    private func roomBannerBar(item: CompactMediaPlayerItem) -> some View {
        compactBarContent(item: item)
            .frame(maxWidth: .infinity)
    }

    private func compactBarContent(item: CompactMediaPlayerItem) -> some View {
        let metrics = CompactBarMetrics(placement: placement)

        return VStack(spacing: 0) {
            HStack(spacing: metrics.rowSpacing) {
                Button {
                    model.togglePlayPause()
                } label: {
                    Image(systemName: model.showsPauseButton ? "pause.fill" : "play.fill")
                        .font(.system(size: metrics.controlIconSize, weight: .semibold))
                        .foregroundStyle(Color.compound.textPrimary)
                        .frame(width: metrics.controlSize, height: metrics.controlSize)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.showsPauseButton ? L10n.a11yPause : L10n.a11yPlay)

                VStack(alignment: .leading, spacing: metrics.titleSpacing) {
                    Text(item.title)
                        .font(metrics.titleFont)
                        .foregroundStyle(Color.compound.textPrimary)
                        .lineLimit(1)
                    if metrics.showsSubtitle {
                        Text(CompactMediaPlayerFormatting.subtitle(for: item))
                            .font(metrics.subtitleFont)
                            .foregroundStyle(Color.compound.textSecondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture {
                    model.isShowingRoomPlaylist = model.hasRoomPlaylist
                    model.isExpanded = true
                }
                .simultaneousGesture(dismissDragGesture)

                Button {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.92)) {
                        model.dismiss()
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: metrics.closeIconSize, weight: .semibold))
                        .foregroundStyle(Color.compound.textPrimary)
                        .frame(width: metrics.controlSize, height: metrics.controlSize)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(UntranslatedL10n.setkaPlayerClose)
            }
            .padding(.horizontal, metrics.horizontalPadding)
            .padding(.top, metrics.topPadding)
            .padding(.bottom, metrics.bottomPadding)

            CompactMediaPlayerProgressLine(clock: model.playbackClock, model: model, lineHeight: 2)
        }
    }

    @ViewBuilder
    private var compactBackground: some View {
        switch placement {
        case .homeHeader:
            // Parent `filtersAndPlayerChrome` supplies the bubble / glass card.
            Color.clear
        case .roomBanner:
            // Background comes from `RoomChatTopChrome` glass container.
            Color.clear
        }
    }

    private var dismissDragGesture: some Gesture {
        DragGesture(minimumDistance: 14)
            .updating($dragOffset) { value, state, _ in
                state = CGSize(width: value.translation.width, height: 0)
            }
            .onEnded { value in
                let horizontal = abs(value.translation.width)
                let vertical = abs(value.translation.height)
                if horizontal > dismissThreshold, horizontal > vertical * 1.6 {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.92)) {
                        model.dismiss()
                    }
                }
            }
    }

    private var dismissThreshold: CGFloat {
        placement == .homeHeader ? 130 : 185
    }
}

@MainActor
private struct CompactBarMetrics {
    let rowSpacing: CGFloat
    let controlSize: CGFloat
    let controlIconSize: CGFloat
    let closeIconSize: CGFloat
    let titleSpacing: CGFloat
    let titleFont: Font
    let subtitleFont: Font
    let showsSubtitle: Bool
    let horizontalPadding: CGFloat
    let topPadding: CGFloat
    let bottomPadding: CGFloat

    init(placement: CompactMediaPlayerPlacement) {
        switch placement {
        case .homeHeader:
            rowSpacing = 12
            controlSize = 28
            controlIconSize = 17
            closeIconSize = 13
            titleSpacing = 1
            titleFont = .compound.bodyMDSemibold
            subtitleFont = .compound.bodySM
            showsSubtitle = true
            horizontalPadding = 14
            topPadding = 8
            bottomPadding = 6
        case .roomBanner:
            rowSpacing = 10
            controlSize = 28
            controlIconSize = 15
            closeIconSize = 12
            titleSpacing = 1
            titleFont = .compound.bodyMDSemibold
            subtitleFont = .compound.bodyXS
            showsSubtitle = true
            horizontalPadding = 12
            topPadding = 6
            bottomPadding = 4
        }
    }
}

/// Isolated progress strip. Observes the clock, not the player model, so ticks stay in this view.
private struct CompactMediaPlayerProgressLine: View {
    @ObservedObject var clock: CompactMediaPlayerClock
    let model: CompactMediaPlayerModel
    var lineHeight: CGFloat = 2

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.compound.borderInteractiveSecondary.opacity(0.45))
                Capsule()
                    .fill(Color.compound.textPrimary)
                    .frame(width: max(1, geometry.size.width * clock.progress))
            }
            .frame(height: lineHeight)
            .contentShape(Rectangle())
            .animation(.linear(duration: 0.25), value: clock.progress)
            .gesture(CompactMediaPlayerFormatting.progressDrag(width: geometry.size.width, model: model))
        }
        .frame(height: lineHeight)
    }
}

// MARK: - Expanded bottom sheet (Telegram-style)

struct CompactMediaPlayerExpandedSheet: View {
    @Environment(\.setkaCustomization) private var setkaCustomization
    @ObservedObject var model: CompactMediaPlayerModel

    private var accent: Color {
        setkaCustomization.accentColor ?? Color.compound.textActionAccent
    }

    var body: some View {
        Group {
            if let item = model.currentItem {
                expandedContent(item: item)
            } else {
                Color.compound.bgCanvasDefault
                    .onAppear { model.isExpanded = false }
            }
        }
        .background(Color.compound.bgCanvasDefault)
        // Medium + large so the room audio list can be stretched like Telegram.
        .presentationDetents(model.hasRoomPlaylist ? [.medium, .large] : [.height(280), .medium])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.compound.bgCanvasDefault)
        .onChange(of: model.isVisible) { _, visible in
            if !visible {
                model.isExpanded = false
            }
        }
    }

    private func expandedContent(item: CompactMediaPlayerItem) -> some View {
        VStack(spacing: 0) {
            if model.hasRoomPlaylist {
                playlistList
                Divider()
                    .opacity(0.5)
            }

            expandedTrackHeader(item: item)
            scrubber
                .padding(.horizontal, 16)
            CompactMediaPlayerTimes(clock: model.playbackClock, duration: model.currentItemDuration)
            expandedTransport
            Spacer(minLength: 0)
        }
        .padding(.top, 8)
    }

    private func expandedTrackHeader(item: CompactMediaPlayerItem) -> some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.compound.bgSubtleSecondary)
                .frame(width: 44, height: 44)
                .overlay {
                    Image(systemName: CompactMediaPlayerFormatting.iconName(for: item.type))
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Color.compound.iconSecondary)
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.compound.bodyLGSemibold)
                    .foregroundStyle(Color.compound.textPrimary)
                    .lineLimit(1)
                Text(CompactMediaPlayerFormatting.subtitle(for: item))
                    .font(.compound.bodySM)
                    .foregroundStyle(Color.compound.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            Button {
                model.cyclePlaybackSpeed()
            } label: {
                Text(model.playbackSpeed.label)
                    .font(.compound.bodySMSemibold)
                    .foregroundStyle(accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(UntranslatedL10n.setkaPlayerSpeed)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private var expandedTransport: some View {
        HStack(spacing: 0) {
            transportButton(systemName: "backward.fill",
                            disabled: model.currentIndex <= 0 && model.progress <= 0.05,
                            accessibilityLabel: UntranslatedL10n.setkaPlayerPrevious) {
                model.previousTrack()
            }

            Button {
                model.togglePlayPause()
            } label: {
                Image(systemName: model.showsPauseButton ? "pause.fill" : "play.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(Color.compound.textPrimary)
                    .frame(width: 64, height: 64)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.showsPauseButton ? L10n.a11yPause : L10n.a11yPlay)

            transportButton(systemName: "forward.fill",
                            disabled: model.currentIndex >= model.playlist.count - 1,
                            accessibilityLabel: UntranslatedL10n.setkaPlayerNext) {
                model.nextTrack()
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private var playlistList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(model.playlist.enumerated()), id: \.element.id) { index, item in
                    HStack(spacing: 12) {
                        Button {
                            if model.currentIndex == index {
                                model.togglePlayPause()
                            } else {
                                model.playItem(at: index)
                            }
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(accent)
                                    .frame(width: 36, height: 36)
                                Image(systemName: model.showsPauseButton(forPlaylistIndex: index) ? "pause.fill" : "play.fill")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(model.showsPauseButton(forPlaylistIndex: index) ? L10n.a11yPause : L10n.a11yPlay)

                        Button {
                            model.playItem(at: index)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.compound.bodyMDSemibold)
                                    .foregroundStyle(Color.compound.textPrimary)
                                    .lineLimit(1)
                                Text(CompactMediaPlayerFormatting.subtitle(for: item))
                                    .font(.compound.bodySM)
                                    .foregroundStyle(Color.compound.textSecondary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
            }
        }
        // Grows with the sheet detent so the room audio list can be stretched.
        .frame(maxHeight: .infinity)
    }

    private func transportButton(systemName: String,
                                 disabled: Bool,
                                 accessibilityLabel: String,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.compound.textPrimary)
                .frame(width: 56, height: 56)
                .opacity(disabled ? 0.28 : 1)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityLabel(accessibilityLabel)
        .frame(maxWidth: .infinity)
    }

    private var scrubber: some View {
        CompactMediaPlayerScrubber(clock: model.playbackClock, model: model)
    }
}

private struct CompactMediaPlayerTimes: View {
    @ObservedObject var clock: CompactMediaPlayerClock
    let duration: TimeInterval

    var body: some View {
        let current = clock.progress * duration
        HStack {
            Text(CompactMediaPlayerFormatting.formatTime(current))
                .font(.compound.bodyXS)
                .foregroundStyle(Color.compound.textSecondary)
                .monospacedDigit()
            Spacer()
            Text(CompactMediaPlayerFormatting.formatTime(max(duration - current, 0)))
                .font(.compound.bodyXS)
                .foregroundStyle(Color.compound.textSecondary)
                .monospacedDigit()
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }
}

private struct CompactMediaPlayerScrubber: View {
    @ObservedObject var clock: CompactMediaPlayerClock
    let model: CompactMediaPlayerModel

    var body: some View {
        GeometryReader { geometry in
            let thumbX = max(0, min(geometry.size.width, geometry.size.width * clock.progress))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.compound.borderInteractiveSecondary.opacity(0.55))
                    .frame(height: 3)
                Capsule()
                    .fill(Color.compound.textPrimary)
                    .frame(width: max(3, thumbX), height: 3)
                Circle()
                    .fill(Color.compound.textPrimary)
                    .frame(width: 14, height: 14)
                    .offset(x: thumbX - 7)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(CompactMediaPlayerFormatting.progressDrag(width: geometry.size.width, model: model))
        }
        .frame(height: 24)
    }
}

// MARK: - Shared helpers

enum CompactMediaPlayerFormatting {
    static func subtitle(for item: CompactMediaPlayerItem) -> String {
        if !item.senderName.isEmpty {
            return item.senderName
        }
        switch item.type {
        case .audio: return "Unknown Artist"
        case .voiceMessage: return L10n.commonVoiceMessage
        case .videoNote: return UntranslatedL10n.commonVideoMessage
        }
    }

    static func iconName(for type: CompactMediaPlayerItem.MediaType) -> String {
        switch type {
        case .audio: "music.note"
        case .voiceMessage: "waveform"
        case .videoNote: "video"
        }
    }

    static func formatTime(_ time: TimeInterval) -> String {
        let minutes = Int(time) / 60
        let seconds = Int(time) % 60
        return "\(minutes):\(String(format: "%02d", seconds))"
    }

    @MainActor
    static func progressDrag(width: CGFloat, model: CompactMediaPlayerModel) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard width > 0 else { return }
                model.seek(to: max(0, min(1, value.location.x / width)))
            }
    }
}

struct CompactMediaPlayerView_Previews: PreviewProvider {
    static var previews: some View {
        VStack {
            Spacer()
            CompactMediaPlayerView(model: CompactMediaPlayerModel())
        }
    }
}
