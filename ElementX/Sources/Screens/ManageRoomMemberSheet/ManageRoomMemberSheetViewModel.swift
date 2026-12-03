//
// Copyright 2025 Element Creations Ltd.
// Copyright 2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation
import SwiftUI

typealias ManageRoomMemberSheetViewModelType = StateStoreViewModelV2<ManageRoomMemberSheetViewState, ManageRoomMemberSheetViewAction>

class ManageRoomMemberSheetViewModel: ManageRoomMemberSheetViewModelType, ManageRoomMemberSheetViewModelProtocol {
    private let roomProxy: JoinedRoomProxyProtocol
    private let userIndicatorController: UserIndicatorControllerProtocol
    private let analyticsService: AnalyticsServiceProtocol
    private let setkaAPIService: SetkaAPIServiceProtocol?
    
    private var actionsSubject: PassthroughSubject<ManageRoomMemberSheetViewModelAction, Never> = .init()
    
    var actions: AnyPublisher<ManageRoomMemberSheetViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    init(memberDetails: ManageRoomMemberDetails,
         permissions: ManageRoomMemberPermissions,
         roomProxy: JoinedRoomProxyProtocol,
         userIndicatorController: UserIndicatorControllerProtocol,
         analyticsService: AnalyticsServiceProtocol,
         mediaProvider: MediaProviderProtocol,
         setkaAPIService: SetkaAPIServiceProtocol? = nil) {
        self.userIndicatorController = userIndicatorController
        self.roomProxy = roomProxy
        self.analyticsService = analyticsService
        self.setkaAPIService = setkaAPIService
        super.init(initialViewState: .init(memberDetails: memberDetails, permissions: permissions), mediaProvider: mediaProvider)
        
        Task { await loadSetkaProfile() }
    }
    
    override func process(viewAction: ManageRoomMemberSheetViewAction) {
        switch viewAction {
        case .kick:
            displayAlert(.kick)
        case .ban:
            displayAlert(.ban)
        case .displayDetails:
            actionsSubject.send(.dismiss(shouldShowDetails: true))
        case .unban:
            displayAlert(.unban)
        }
    }
    
    private func loadSetkaProfile() async {
        guard let setkaAPIService else { return }
        let userID = state.memberDetails.id
        let isOwnUser = userID == roomProxy.ownUserID
        
        async let profileRequest = setkaAPIService.getSetkaProfile(for: userID, isOwnUser: isOwnUser)
        async let presenceRequest = setkaAPIService.getPresenceStatus(for: userID)
        
        if case .success(let rawProfile) = await profileRequest {
            let profile = rawProfile.normalized()
            state.setkaBio = profile.bio
            state.setkaColor = profile.color
            state.setkaBadgeEmojiMxcUrl = profile.badgeEmojiMxc
            state.setkaStatusEmojiMxcUrl = profile.statusEmojiMxc
            state.setkaBackgroundMxcUrl = profile.backgroundMxc
            if state.setkaPresenceText == nil {
                state.setkaPresenceText = profile.presenceState.flatMap(Self.presenceText(fromState:))
            }
        }
        
        if case .success(let raw) = await presenceRequest,
           let text = raw.flatMap(Self.presenceText(fromRaw:)) {
            state.setkaPresenceText = text
        }
    }
    
    private static func presenceText(fromRaw raw: String) -> String? {
        guard let data = raw.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return presenceText(fromState: raw)
        }
        let presence = (json["presence"] as? String)?.lowercased() ?? ""
        let currentlyActive = json["currently_active"] as? Bool ?? false
        let lastActiveAgo = json["last_active_ago"] as? Int ?? -1
        if presence == "online" || currentlyActive { return "В сети" }
        if lastActiveAgo >= 0 && lastActiveAgo <= (21 * 24 * 60 * 60 * 1000) { return "Был(-а) недавно" }
        return "Был(-а) давно"
    }
    
    private static func presenceText(fromState state: String) -> String? {
        switch state.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "online": return "В сети"
        case "recently": return "Был(-а) недавно"
        case "this_week": return "Был(-а) на этой неделе"
        case "long_ago", "long ago": return "Был(-а) давно"
        default: return nil
        }
    }
    
    private func displayAlert(_ alertType: ManageRoomMemberSheetViewAlertType) {
        let memberID = state.memberDetails.id
        let memberName = state.memberDetails.name
        
        var reason: String?
        let binding: Binding<String> = .init(get: { reason ?? "" },
                                             set: { reason = $0.isBlank ? nil : $0 })
        switch alertType {
        case .kick:
            state.bindings.alertInfo = .init(id: alertType,
                                             title: L10n.screenBottomSheetManageRoomMemberKickMemberConfirmationTitle,
                                             message: roomProxy.infoPublisher.value.isSpace ? L10n.screenBottomSheetManageRoomMemberKickMemberFromSpaceConfirmationDescription : L10n.screenBottomSheetManageRoomMemberKickMemberConfirmationDescription,
                                             primaryButton: .init(title: L10n.actionCancel, role: .cancel) { },
                                             secondaryButton: .init(title: L10n.screenBottomSheetManageRoomMemberKickMemberConfirmationAction) { [weak self] in Task { await self?.kickMember(id: memberID, name: memberName, reason: reason) } },
                                             textFields: [.init(placeholder: L10n.commonReason,
                                                                text: binding,
                                                                autoCapitalization: .sentences,
                                                                autoCorrectionDisabled: false)])
        case .ban:
            state.bindings.alertInfo = .init(id: alertType,
                                             title: L10n.screenBottomSheetManageRoomMemberBanMemberConfirmationTitle,
                                             message: roomProxy.infoPublisher.value.isSpace ? L10n.screenBottomSheetManageRoomMemberBanMemberFromSpaceConfirmationDescription : L10n.screenBottomSheetManageRoomMemberBanMemberConfirmationDescription,
                                             primaryButton: .init(title: L10n.actionCancel, role: .cancel) { },
                                             secondaryButton: .init(title: L10n.screenBottomSheetManageRoomMemberBanMemberConfirmationAction) { [weak self] in Task { await self?.banMember(id: memberID, name: memberName, reason: reason) } },
                                             textFields: [.init(placeholder: L10n.commonReason,
                                                                text: binding,
                                                                autoCapitalization: .sentences,
                                                                autoCorrectionDisabled: false)])
        case .unban:
            state.bindings.alertInfo = .init(id: alertType,
                                             title: L10n.screenBottomSheetManageRoomMemberUnbanMemberConfirmationTitle,
                                             message: L10n.screenBottomSheetManageRoomMemberUnbanMemberConfirmationDescription,
                                             primaryButton: .init(title: L10n.actionCancel, role: .cancel) { },
                                             secondaryButton: .init(title: L10n.screenBottomSheetManageRoomMemberUnbanMemberConfirmationAction) { [weak self] in Task { await self?.unbanMember(id: memberID, name: memberName) } })
        }
    }
    
    private func kickMember(id: String, name: String?, reason: String?) async {
        let indicatorTitle = L10n.screenBottomSheetManageRoomMemberRemovingUser(name ?? id)
        showManageMemberIndicator(title: indicatorTitle)
        
        switch await roomProxy.kickUser(id, reason: reason) {
        case .success:
            hideManageMemberIndicator(title: indicatorTitle)
            analyticsService.trackRoomModeration(action: .KickMember, role: nil)
            actionsSubject.send(.dismiss(shouldShowDetails: false))
        case .failure:
            showManageMemberFailure(title: indicatorTitle)
        }
    }
    
    private func banMember(id: String, name: String?, reason: String?) async {
        let indicatorTitle = L10n.screenBottomSheetManageRoomMemberBanningUser(name ?? id)
        showManageMemberIndicator(title: indicatorTitle)
        
        switch await roomProxy.banUser(id, reason: reason) {
        case .success:
            hideManageMemberIndicator(title: indicatorTitle)
            analyticsService.trackRoomModeration(action: .BanMember, role: nil)
            actionsSubject.send(.dismiss(shouldShowDetails: false))
        case .failure:
            showManageMemberFailure(title: indicatorTitle)
        }
    }
    
    private func unbanMember(id: String, name: String?) async {
        let indicatorTitle = L10n.screenBottomSheetManageRoomMemberUnbanningUser(name ?? id)
        showManageMemberIndicator(title: indicatorTitle)
        
        switch await roomProxy.unbanUser(id) {
        case .success:
            hideManageMemberIndicator(title: indicatorTitle)
            analyticsService.trackRoomModeration(action: .UnbanMember, role: nil)
            actionsSubject.send(.dismiss(shouldShowDetails: false))
        case .failure:
            showManageMemberFailure(title: indicatorTitle)
        }
    }
    
    private func showManageMemberIndicator(title: String) {
        userIndicatorController.submitIndicator(UserIndicator(id: title,
                                                              type: .toast(progress: .indeterminate),
                                                              title: title,
                                                              persistent: true))
    }
    
    private func hideManageMemberIndicator(title: String) {
        userIndicatorController.retractIndicatorWithId(title)
    }
    
    private func showManageMemberFailure(title: String) {
        userIndicatorController.retractIndicatorWithId(title)
        userIndicatorController.submitIndicator(UserIndicator(title: L10n.commonFailed, icon: \.close))
    }
}

extension ManageRoomMemberSheetViewModel: Identifiable {
    var id: String {
        state.memberDetails.id
    }
}
