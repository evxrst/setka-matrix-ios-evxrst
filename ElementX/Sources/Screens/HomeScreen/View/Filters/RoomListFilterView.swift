//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct RoomListFilterView: View {
    let title: String
    var badge: Int?
    @Binding var isActive: Bool
    var selectionNamespace: Namespace.ID
    var selectionAnimation: Animation = .spring(response: 0.42, dampingFraction: 0.82)
    /// Embedded in chrome card — prefer opaque fills so glass doesn't bleed past the clip.
    var compact = false
    /// One shared bar: the selected pill slides, inactive chips stay clear.
    var sharedBar = false
    /// The selected fill grows to the slot instead of hugging the title.
    var fillsSlot = false
    
    private static let selectionID = "roomListFilterSelection"
    
    var body: some View {
        Button {
            withAnimation(selectionAnimation) {
                isActive = true
            }
        } label: {
            HStack(spacing: 6) {
                Text(title)
                    .font(.compound.bodyMDSemibold)
                    .foregroundStyle(isActive ? Color.compound.textPrimary : Color.compound.textSecondary)
                
                if let badge, badge > 0 {
                    Text(badge > 99 ? "99+" : "\(badge)")
                        .font(.compound.bodyXS.weight(.semibold))
                        .foregroundStyle(.compound.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.compound.bgSubtlePrimary.opacity(0.85), in: Capsule())
                }
            }
            .padding(.horizontal, fillsSlot ? 10 : (compact ? 12 : 14))
            .padding(.vertical, compact ? 7 : 9)
            .frame(maxWidth: fillsSlot ? .infinity : nil)
            .background {
                selectionBackground
            }
            .overlay {
                inactiveGlassStroke
            }
            .contentShape(Capsule())
        }
        .buttonStyle(SetkaFolderChipButtonStyle())
        .animation(selectionAnimation, value: isActive)
    }
    
    @ViewBuilder
    private var selectionBackground: some View {
        if isActive {
            if compact {
                Capsule()
                    .fill(sharedBar ? Color.compound.bgCanvasDefault : Color.compound.bgSubtlePrimary)
                    .matchedGeometryEffect(id: Self.selectionID, in: selectionNamespace)
            } else if #available(iOS 26, *), !ProcessInfo.isRunningUnitTests {
                Capsule()
                    .fill(.clear)
                    .glassEffect(.regular.interactive(), in: Capsule())
                    .matchedGeometryEffect(id: Self.selectionID, in: selectionNamespace)
            } else {
                Capsule()
                    .fill(.ultraThinMaterial)
                    .overlay {
                        Capsule()
                            .fill(Color.compound.bgSubtlePrimary.opacity(0.42))
                    }
                    .matchedGeometryEffect(id: Self.selectionID, in: selectionNamespace)
            }
        } else if sharedBar {
            EmptyView()
        } else if compact {
            Capsule()
                .fill(Color.compound.bgSubtleSecondary)
        } else if #available(iOS 26, *), !ProcessInfo.isRunningUnitTests {
            Capsule()
                .fill(.clear)
                .glassEffect(.regular, in: Capsule())
                .opacity(0.55)
        } else {
            Capsule()
                .fill(.ultraThinMaterial.opacity(0.55))
        }
    }
    
    @ViewBuilder
    private var inactiveGlassStroke: some View {
        if !isActive, !sharedBar {
            Capsule()
                .strokeBorder(Color.compound.borderInteractiveSecondary.opacity(0.28), lineWidth: 0.5)
        }
    }
}

private struct SetkaFolderChipButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.62), value: configuration.isPressed)
    }
}

// MARK: - Previews

struct RoomListFilterView_Previews: PreviewProvider, TestablePreview {
    struct PreviewHost: View {
        @Namespace private var namespace
        
        var body: some View {
            HStack {
                RoomListFilterView(title: "Все", isActive: .constant(true), selectionNamespace: namespace)
                RoomListFilterView(title: "Личные", isActive: .constant(false), selectionNamespace: namespace)
                RoomListFilterView(title: "Группы", badge: 28, isActive: .constant(false), selectionNamespace: namespace)
            }
            .padding()
        }
    }
    
    static var previews: some View {
        PreviewHost()
    }
}
