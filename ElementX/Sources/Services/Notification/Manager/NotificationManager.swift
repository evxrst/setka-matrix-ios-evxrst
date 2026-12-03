//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation
import UIKit
import UserNotifications

final class NotificationManager: NSObject, NotificationManagerProtocol {
    private let notificationCenter: UserNotificationCenterProtocol
    private let appSettings: AppSettings
    
    private var userSession: UserSessionProtocol?
    /// Cached until a user session is ready — APNs can deliver the token before login finishes.
    private var pendingDeviceToken: Data?
    
    private var cancellables = Set<AnyCancellable>()
    private var notificationsEnabled = false
    
    init(notificationCenter: UserNotificationCenterProtocol,
         appSettings: AppSettings) {
        self.notificationCenter = notificationCenter
        self.appSettings = appSettings
        super.init()
    }
    
    // MARK: NotificationManagerProtocol
    
    weak var delegate: NotificationManagerDelegate?
    
    func start() {
        let replyAction = UNTextInputNotificationAction(identifier: NotificationConstants.Action.inlineReply,
                                                        title: L10n.actionQuickReply,
                                                        options: [])
        let messageCategory = UNNotificationCategory(identifier: NotificationConstants.Category.message,
                                                     actions: [replyAction],
                                                     intentIdentifiers: [],
                                                     options: [])
        
        let inviteCategory = UNNotificationCategory(identifier: NotificationConstants.Category.invite,
                                                    actions: [],
                                                    intentIdentifiers: [],
                                                    options: [])
        let callCategory = UNNotificationCategory(identifier: NotificationConstants.Category.call,
                                                  actions: [],
                                                  intentIdentifiers: [],
                                                  options: [])
        notificationCenter.setNotificationCategories([messageCategory, inviteCategory, callCategory])
        notificationCenter.delegate = self
        
        notificationsEnabled = appSettings.enableNotifications
        MXLog.info("App setting 'enableNotifications' is '\(notificationsEnabled)'")
        
        // Listen for changes to AppSettings.enableNotifications
        appSettings.$enableNotifications
            .sink { [weak self] newValue in
                self?.enableNotifications(newValue)
            }
            .store(in: &cancellables)
        
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in
                self?.removeReceivedWhileOfflineNotification()
                self?.reregisterPusherIfNeeded()
            }
            .store(in: &cancellables)
    }
    
    func requestAuthorization() {
        guard appSettings.enableNotifications, !userSession.isNil else { return }
        Task {
            do {
                let permissionGranted = try await notificationCenter.requestAuthorization(options: [.alert, .sound, .badge])
                MXLog.info("Permission granted: \(permissionGranted)")
                await MainActor.run {
                    if permissionGranted {
                        self.delegate?.registerForRemoteNotifications()
                    } else {
                        MXLog.error("Notification permission denied — push messages will not arrive until the user enables them in Settings")
                    }
                }
            } catch {
                MXLog.error("Request authorization failed: \(error)")
            }
        }
    }
    
    func register(with deviceToken: Data) async -> Bool {
        pendingDeviceToken = deviceToken
        guard let userSession else {
            MXLog.info("Stored APNs device token (\(deviceToken.count) bytes); will register pusher once the user session is ready")
            return false
        }
        return await setPusher(with: deviceToken, clientProxy: userSession.clientProxy, retryCount: 3)
    }
    
    func setUserSession(_ userSession: UserSessionProtocol?) {
        self.userSession = userSession
        
        guard let userSession else { return }
        
        // If notification permissions were given previously then attempt re-registering
        // for remote notifications on startup. Otherwise let the onboarding flow handle it
        Task { [weak self] in
            guard let self else { return }
            await ensureMessageAndCallNotifications()
            
            let authorizationStatus = await notificationCenter.authorizationStatus()
            switch authorizationStatus {
            case .authorized, .provisional:
                guard appSettings.enableNotifications else {
                    MXLog.info("Notifications authorized but app setting is disabled")
                    return
                }
                await MainActor.run { [weak self] in
                    self?.delegate?.registerForRemoteNotifications()
                }
                
                // Race fix: token may have arrived before the session existed.
                if let pendingDeviceToken {
                    let success = await setPusher(with: pendingDeviceToken, clientProxy: userSession.clientProxy, retryCount: 3)
                    MXLog.info("Deferred pusher registration after session ready: \(success)")
                }
            case .denied:
                MXLog.error("Notification authorization denied — check iOS Settings → Setka → Notifications")
            case .notDetermined:
                MXLog.info("Notification authorization not determined yet — requesting permission")
                if appSettings.enableNotifications {
                    requestAuthorization()
                }
            @unknown default:
                MXLog.warning("Unknown notification authorization status: \(authorizationStatus.rawValue)")
            }
            
            let settings = await notificationCenter.notificationSettings()
            MXLog.info("Notification authorization=\(authorizationStatus.rawValue) alert=\(settings.alertSetting == .enabled) sound=\(settings.soundSetting == .enabled) badge=\(settings.badgeSetting == .enabled) appId=\(appSettings.pusherAppID) gateway=\(appSettings.pushGatewayNotifyEndpoint.absoluteString)")
        }
    }
    
    func registrationFailed(with error: Error) {
        MXLog.error("Device token registration failed with error: \(error). Check Push Notifications capability and provisioning profile for \(InfoPlistReader.main.baseBundleIdentifier).")
    }
    
    func showLocalNotification(with title: String, subtitle: String?) async {
        let content = UNMutableNotificationContent()
        content.title = title
        if let subtitle {
            content.subtitle = subtitle
        }
        let request = UNNotificationRequest(identifier: ProcessInfo.processInfo.globallyUniqueString,
                                            content: content,
                                            trigger: nil)
        do {
            try await notificationCenter.add(request)
            MXLog.info("Show local notification succeeded")
        } catch {
            MXLog.error("Show local notification failed: \(error)")
        }
    }
    
    func removeDeliveredMessageNotifications(for roomID: String) async {
        let notificationsIdentifiers = await notificationCenter
            .deliveredNotifications()
            .filter { $0.request.content.roomID == roomID }
            .map(\.request.identifier)
        notificationCenter.removeDeliveredNotifications(withIdentifiers: notificationsIdentifiers)
    }
    
    func removeDeliveredNotificationsForFullyReadRooms(_ rooms: [RoomSummary]) async {
        let roomsToLastMessageDates = rooms
            .filter { $0.hasUnreadMessages == false }
            .reduce(into: [:]) { partialResult, roomSummary in
                partialResult[roomSummary.id] = roomSummary.lastMessageDate
            }
        
        let notificationsIdentifiers = await notificationCenter
            .deliveredNotifications()
            .filter { notification in
                guard let roomID = notification.request.content.roomID,
                      let lastMessageDate = roomsToLastMessageDates[roomID] else {
                    return false
                }
                
                return notification.date <= lastMessageDate
            }
            .map(\.request.identifier)
        
        notificationCenter.removeDeliveredNotifications(withIdentifiers: notificationsIdentifiers)
    }
    
    private func removeReceivedWhileOfflineNotification() {
        notificationCenter.removeDeliveredNotifications(withIdentifiers: [NotificationServiceExtensionActor.receivedWhileOfflineNotificationID])
    }
    
    private func reregisterPusherIfNeeded() {
        guard appSettings.enableNotifications, userSession != nil else { return }
        Task { [weak self] in
            guard let self else { return }
            await ensureMessageAndCallNotifications()
            guard let pendingDeviceToken, let clientProxy = userSession?.clientProxy else { return }
            let authorizationStatus = await notificationCenter.authorizationStatus()
            guard authorizationStatus == .authorized || authorizationStatus == .provisional else { return }
            _ = await setPusher(with: pendingDeviceToken, clientProxy: clientProxy, retryCount: 1)
        }
    }
    
    private func setPusher(with deviceToken: Data, clientProxy: ClientProxyProtocol, retryCount: Int) async -> Bool {
        for attempt in 1...max(retryCount, 1) {
            do {
                let defaultPayload = APNSPayload(aps: APSInfo(mutableContent: 1,
                                                              alert: APSAlert(locKey: "Notification",
                                                                              locArgs: [])),
                                                 pusherNotificationClientIdentifier: clientProxy.pusherNotificationClientIdentifier)
                
                let configuration = try await PusherConfiguration(identifiers: .init(pushkey: deviceToken.base64EncodedString(),
                                                                                     appId: appSettings.pusherAppID),
                                                                  kind: .http(data: .init(url: appSettings.pushGatewayNotifyEndpoint.absoluteString,
                                                                                          format: .eventIdOnly,
                                                                                          defaultPayload: defaultPayload.toJsonString())),
                                                                  appDisplayName: "\(InfoPlistReader.main.bundleDisplayName) (iOS)",
                                                                  deviceDisplayName: UIDevice.current.name,
                                                                  profileTag: pusherProfileTag(),
                                                                  lang: Bundle.app.preferredLocalizations.first ?? "en")
                try await clientProxy.setPusher(with: configuration)
                MXLog.info("Set pusher succeeded (attempt \(attempt)/\(retryCount), appId: \(appSettings.pusherAppID), gateway: \(appSettings.pushGatewayNotifyEndpoint.absoluteString), pushkeyBytes: \(deviceToken.count))")
                pendingDeviceToken = deviceToken
                return true
            } catch {
                MXLog.error("Set pusher failed (attempt \(attempt)/\(retryCount), appId: \(appSettings.pusherAppID), gateway: \(appSettings.pushGatewayNotifyEndpoint.absoluteString)): \(error)")
                if attempt < retryCount {
                    try? await Task.sleep(for: .seconds(Double(attempt) * 1.5))
                }
            }
        }
        return false
    }
    
    /// Turns on message, mention, invite and call push rules once per install.
    /// A later change in Settings is left alone.
    private func ensureMessageAndCallNotifications() async {
        guard appSettings.enableNotifications, !appSettings.setkaDidApplyNotificationDefaults else { return }
        guard let settings = userSession?.clientProxy.notificationSettings else { return }
        
        for isEncrypted in [false, true] {
            for isOneToOne in [false, true] {
                let mode = await settings.getDefaultRoomNotificationMode(isEncrypted: isEncrypted, isOneToOne: isOneToOne)
                guard mode == .mute else { continue }
                do {
                    try await settings.setDefaultRoomNotificationMode(isEncrypted: isEncrypted, isOneToOne: isOneToOne, mode: .allMessages)
                } catch {
                    MXLog.error("Failed enabling message notifications (encrypted: \(isEncrypted), direct: \(isOneToOne)): \(error)")
                }
            }
        }
        
        if await (try? settings.isRoomMentionEnabled()) == false {
            try? await settings.setRoomMentionEnabled(enabled: true)
        }
        if await (try? settings.isInviteForMeEnabled()) == false {
            try? await settings.setInviteForMeEnabled(enabled: true)
        }
        
        let callsAlreadyOn = await (try? settings.isCallEnabled()) == true
        if !callsAlreadyOn {
            do {
                try await settings.setCallEnabled(enabled: true)
            } catch {
                MXLog.error("Failed enabling call notifications: \(error)")
                return
            }
        }
        
        appSettings.setkaDidApplyNotificationDefaults = true
        MXLog.info("Applied default message and call notification rules")
    }
    
    private func pusherProfileTag() -> String {
        if let currentTag = appSettings.pusherProfileTag {
            return currentTag
        }
        let chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"
        let newTag = (0..<16).map { _ in
            let offset = Int.random(in: 0..<chars.count)
            return String(chars[chars.index(chars.startIndex, offsetBy: offset)])
        }.joined()
        
        appSettings.pusherProfileTag = newTag
        return newTag
    }
    
    private func enableNotifications(_ enable: Bool) {
        guard notificationsEnabled != enable else { return }
        notificationsEnabled = enable
        MXLog.info("App setting 'enableNotifications' changed to '\(enable)'")
        if enable {
            requestAuthorization()
            Task { await self.ensureMessageAndCallNotifications() }
        } else {
            delegate?.unregisterForRemoteNotifications()
        }
    }
}

// MARK: - UNUserNotificationCenterDelegate

extension NotificationManager: UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        guard appSettings.enableInAppNotifications else {
            return []
        }
        guard let delegate else {
            return [.badge, .sound, .list, .banner]
        }
        
        guard delegate.shouldDisplayInAppNotification(content: notification.request.content) else {
            return []
        }
        
        return [.badge, .sound, .list, .banner]
    }
    
    @MainActor
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        switch response.actionIdentifier {
        case NotificationConstants.Action.inlineReply:
            guard let response = response as? UNTextInputNotificationResponse else {
                return
            }
            await delegate?.handleInlineReply(self,
                                              content: response.notification.request.content,
                                              replyText: response.userText)
        case UNNotificationDefaultActionIdentifier:
            await delegate?.notificationTapped(content: response.notification.request.content)
        default:
            break
        }
    }
}

extension UNUserNotificationCenter: UserNotificationCenterProtocol { }
