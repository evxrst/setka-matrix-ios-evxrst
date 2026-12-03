//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

/// Telegram-style storage usage: a ring of what the app keeps on the device, selectable categories and one clear button.
struct SetkaStorageScreenView: View {
    @Environment(\.setkaCustomization) private var setkaCustomization
    @Bindable var context: SetkaStorageScreenViewModel.Context

    private var viewState: SetkaStorageScreenViewState {
        context.viewState
    }

    var body: some View {
        Form {
            summarySection
            categoriesSection
            clearSection
            retentionSection
        }
        .compoundList()
        .navigationTitle(UntranslatedL10n.screenStorageTitle)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            context.send(viewAction: .refresh)
        }
        .confirmationDialog(UntranslatedL10n.screenStorageClearConfirmationTitle(formatted(viewState.selectedClearableBytes)),
                            isPresented: $context.isPresentingClearConfirmation,
                            titleVisibility: .visible) {
            Button(UntranslatedL10n.screenStorageClear, role: .destructive) {
                context.send(viewAction: .clearSelected)
            }
        } message: {
            Text(clearConfirmationMessage)
        }
    }

    // MARK: - Sections

    private var summarySection: some View {
        Section {
            VStack(spacing: 16) {
                SetkaStorageRing(segments: ringSegments, isLoading: viewState.isLoading) {
                    VStack(spacing: 2) {
                        Text(viewState.isLoading ? "…" : formatted(viewState.totalBytes))
                            .font(.compound.headingMDBold)
                            .foregroundStyle(.compound.textPrimary)
                            .contentTransition(.numericText())
                        Text(UntranslatedL10n.screenStorageUsedByApp)
                            .font(.compound.bodySM)
                            .foregroundStyle(.compound.textSecondary)
                    }
                }
                .frame(width: 168, height: 168)

                if let summaryText {
                    Text(summaryText)
                        .font(.compound.bodySM)
                        .foregroundStyle(.compound.textSecondary)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        }
    }

    private var categoriesSection: some View {
        Section {
            ForEach(SetkaStorageCategory.allCases) { category in
                categoryRow(category)
            }
        } footer: {
            Text(UntranslatedL10n.screenStorageCategoriesFooter)
                .compoundListSectionFooter()
        }
    }

    private var clearSection: some View {
        Section {
            Button {
                context.isPresentingClearConfirmation = true
            } label: {
                HStack(spacing: 8) {
                    if viewState.isClearingAppFiles {
                        ProgressView()
                            .tint(.compound.textOnSolidPrimary)
                    }
                    Text(viewState.selectedClearableBytes > 0 ? UntranslatedL10n.screenStorageClearCacheSize(formatted(viewState.selectedClearableBytes)) : UntranslatedL10n.screenStorageClearCache)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.compound(.primary))
            .disabled(viewState.isLoading || viewState.isClearingAppFiles || viewState.bindings.selectedCategories.isEmpty)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
    }

    private var retentionSection: some View {
        Section {
            Picker(UntranslatedL10n.screenStorageKeepMedia, selection: Binding(get: { viewState.mediaRetentionDays },
                                                                               set: { context.send(viewAction: .updateMediaRetentionDays($0)) })) {
                Text(UntranslatedL10n.screenStorageKeepThreeDays).tag(3)
                Text(UntranslatedL10n.screenStorageKeepOneWeek).tag(7)
                Text(UntranslatedL10n.screenStorageKeepOneMonth).tag(30)
                Text(UntranslatedL10n.screenStorageKeepForever).tag(0)
            }
            Picker(UntranslatedL10n.screenStorageMaxSize, selection: Binding(get: { viewState.maxMediaCacheMegabytes },
                                                                             set: { context.send(viewAction: .updateMaxMediaCacheMegabytes($0)) })) {
                Text(UntranslatedL10n.screenStorageSizeOneGb).tag(1024)
                Text(UntranslatedL10n.screenStorageSizeFiveGb).tag(5 * 1024)
                Text(UntranslatedL10n.screenStorageSizeTwentyGb).tag(20 * 1024)
                Text(UntranslatedL10n.screenStorageSizeUnlimited).tag(0)
            }
        } header: {
            Text(UntranslatedL10n.screenStorageAutoCleanup)
                .compoundListSectionHeader()
        } footer: {
            Text(UntranslatedL10n.screenStorageAutoCleanupFooter)
                .compoundListSectionFooter()
        }
    }

    // MARK: - Rows

    private func categoryRow(_ category: SetkaStorageCategory) -> some View {
        let isSelected = viewState.bindings.selectedCategories.contains(category)
        return Button {
            context.send(viewAction: .toggleCategory(category))
        } label: {
            HStack(spacing: 12) {
                Circle()
                    .fill(color(for: category))
                    .frame(width: 12, height: 12)
                VStack(alignment: .leading, spacing: 2) {
                    Text(category.title)
                        .font(.compound.bodyLG)
                        .foregroundStyle(.compound.textPrimary)
                    Text(sizeDescription(for: category))
                        .font(.compound.bodySM)
                        .foregroundStyle(.compound.textSecondary)
                }
                Spacer(minLength: 8)
                if category.isClearable {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 22))
                        .foregroundStyle(isSelected ? color(for: category) : Color.compound.iconTertiary)
                } else {
                    CompoundIcon(\.lock, size: .small, relativeTo: .compound.bodyMD)
                        .foregroundStyle(.compound.iconTertiary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!category.isClearable)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Helpers

    private var ringSegments: [SetkaStorageRingSegment] {
        SetkaStorageCategory.allCases.map { category in
            .init(id: category, value: Double(viewState.sizes[category] ?? 0), color: color(for: category))
        }
    }

    private var summaryText: String? {
        guard !viewState.isLoading, let share = viewState.deviceShare else { return nil }
        let percent = share < 0.001 ? "<" + 0.001.formatted(.percent.precision(.fractionLength(1))) : share.formatted(.percent.precision(.fractionLength(1)))
        if let available = viewState.deviceAvailableBytes {
            return UntranslatedL10n.screenStorageDeviceShareFree(percent, formatted(available))
        }
        return UntranslatedL10n.screenStorageDeviceShare(percent)
    }

    private var clearConfirmationMessage: String {
        let selected = viewState.bindings.selectedCategories
        if selected.contains(.media) {
            return UntranslatedL10n.screenStorageClearConfirmationMedia
        }
        return UntranslatedL10n.screenStorageClearConfirmationAppFiles
    }

    private func sizeDescription(for category: SetkaStorageCategory) -> String {
        guard !viewState.isLoading else { return UntranslatedL10n.screenStorageCalculating }
        let size = viewState.sizes[category] ?? 0
        guard viewState.totalBytes > 0 else { return formatted(size) }
        let share = Double(size) / Double(viewState.totalBytes)
        return "\(formatted(size)) · \(share.formatted(.percent.precision(.fractionLength(0))))"
    }

    private func color(for category: SetkaStorageCategory) -> Color {
        switch category {
        case .media: setkaCustomization.accentColor ?? .compound.textActionAccent
        case .messages: .compound.iconInfoPrimary
        case .appFiles: .orange
        case .account: .compound.iconQuaternary
        }
    }

    private func formatted(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .file)
    }
}

// MARK: - Ring

private struct SetkaStorageRingSegment: Identifiable {
    let id: SetkaStorageCategory
    let value: Double
    let color: Color
}

private struct SetkaStorageRing<Center: View>: View {
    let segments: [SetkaStorageRingSegment]
    let isLoading: Bool
    @ViewBuilder var center: () -> Center

    private let lineWidth: CGFloat = 18
    /// Gap between segments as a fraction of the ring.
    private let gap = 0.008

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.compound.bgSubtleSecondary, lineWidth: lineWidth)

            if !isLoading {
                ForEach(arcs) { arc in
                    Circle()
                        .trim(from: arc.start, to: arc.end)
                        .stroke(arc.segment.color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                }
            }

            center()
        }
        .padding(lineWidth / 2)
        .animation(.easeInOut(duration: 0.35), value: segments.map(\.value))
    }

    private struct Arc: Identifiable {
        let segment: SetkaStorageRingSegment
        let start: Double
        let end: Double

        var id: SetkaStorageCategory {
            segment.id
        }
    }

    private var arcs: [Arc] {
        let total = segments.reduce(0) { $0 + $1.value }
        guard total > 0 else { return [] }
        let visible = segments.filter { $0.value > 0 }
        var cursor = 0.0
        return visible.map { segment in
            // Keep tiny categories visible as a sliver.
            let fraction = max(segment.value / total, 0.012)
            let start = cursor
            cursor = min(cursor + fraction, 1)
            let end = visible.count > 1 ? max(start, cursor - gap) : cursor
            return Arc(segment: segment, start: start, end: end)
        }
    }
}

// MARK: - Previews

import MatrixRustSDK

struct SetkaStorageScreenView_Previews: PreviewProvider, TestablePreview {
    static let viewModel: SetkaStorageScreenViewModel = {
        let clientProxy = ClientProxyMock(.init())
        clientProxy.storeSizesReturnValue = .success(StoreSizes(cryptoStore: 4_000_000,
                                                                stateStore: 12_000_000,
                                                                eventCacheStore: 180_000_000,
                                                                mediaStore: 1_400_000_000))
        return SetkaStorageScreenViewModel(clientProxy: clientProxy, appSettings: .volatile()) { }
    }()

    static var previews: some View {
        ElementNavigationStack {
            SetkaStorageScreenView(context: viewModel.context)
        }
    }
}
