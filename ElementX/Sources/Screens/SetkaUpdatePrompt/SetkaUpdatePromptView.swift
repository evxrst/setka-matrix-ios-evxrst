//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

@MainActor
final class SetkaUpdateController: ObservableObject {
    @Published var updateInfo: SetkaUpdateInfo?
    @Published var isPresented = false

    private let dismissedVersionDefaultsKey = "setka_dismissed_update_version"

    var installedVersionName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-"
    }

    func checkForUpdateIfNeeded() {
        guard !ProcessInfo.isRunningUITests,
              !ProcessInfo.isRunningUnitTests,
              !ProcessInfo.isRunningAccessibilityTests else { return }

        Task {
            guard let info = await SetkaUpdateService.checkForUpdate() else { return }
            let versionKey = updateVersionKey(for: info.manifest)
            if !info.manifest.isMandatoryUpdate, UserDefaults.standard.string(forKey: dismissedVersionDefaultsKey) == versionKey {
                return
            }
            updateInfo = info
            isPresented = true
        }
    }

    func dismissPrompt() {
        guard let manifest = updateInfo?.manifest, !manifest.isMandatoryUpdate else { return }
        UserDefaults.standard.set(updateVersionKey(for: manifest), forKey: dismissedVersionDefaultsKey)
        isPresented = false
    }

    func openUpdateURL() {
        guard let url = updateInfo?.updateURL else { return }
        UIApplication.shared.open(url)
    }

    private func updateVersionKey(for manifest: SetkaUpdateManifest) -> String {
        if let versionName = manifest.versionName?.trimmingCharacters(in: .whitespacesAndNewlines), !versionName.isEmpty {
            return versionName
        }
        if let versionCode = manifest.versionCode {
            return "code-\(versionCode)"
        }
        return "unknown"
    }
}

struct SetkaUpdatePromptView: View {
    let updateInfo: SetkaUpdateInfo
    let installedVersionName: String
    let onUpdate: () -> Void
    let onDismiss: () -> Void

    private var manifest: SetkaUpdateManifest { updateInfo.manifest }

    private var remoteVersionLabel: String {
        manifest.versionName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            ?? manifest.versionCode.map(String.init)
            ?? "-"
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.66)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(manifest.title?.nilIfEmpty ?? "Доступно обновление")
                        .font(.compound.headingMDBold)
                        .foregroundColor(.compound.textPrimary)

                    if manifest.isMandatoryUpdate {
                        Text("Обязательное обновление")
                            .font(.compound.bodySMSemibold)
                            .foregroundColor(.compound.textCriticalPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.compound.bgCriticalSubtle, in: Capsule())
                    }
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(manifest.message?.nilIfEmpty ?? "Доступна новая версия приложения.")
                            .font(.compound.bodyMD)
                            .foregroundColor(.compound.textPrimary)

                        Text("Установлено: \(installedVersionName)\nДоступно: \(remoteVersionLabel)")
                            .font(.compound.bodySM)
                            .foregroundColor(.compound.textSecondary)

                        if let changelog = manifest.changelog?.trimmingCharacters(in: .whitespacesAndNewlines), !changelog.isEmpty {
                            Text(changelog)
                                .font(.compound.bodyMD)
                                .foregroundColor(.compound.textPrimary)
                        }
                    }
                }
                .frame(maxHeight: 320)

                HStack {
                    Spacer()
                    if !manifest.isMandatoryUpdate {
                        Button("Позже", action: onDismiss)
                            .buttonStyle(.compound(.secondary))
                    }
                    Button(updateInfo.updateURL == nil ? "OK" : "Обновить", action: onUpdate)
                        .buttonStyle(.compound(.primary))
                }
            }
            .padding(24)
            .background(Color.compound.bgCanvasDefault, in: RoundedRectangle(cornerRadius: 28))
            .padding(24)
        }
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
