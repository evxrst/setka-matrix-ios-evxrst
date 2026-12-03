//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

enum SetkaCallWebCustomizer {
    /// Element Call 0.29 reads `config.json` before it looks for a call transport.
    /// The embedded bundle has none, and this homeserver does not advertise one,
    /// so the page stops with `MISSING_MATRIX_RTC_TRANSPORT`. Answer that fetch
    /// with the same JWT service the Android client uses.
    static var liveKitConfigScript: String {
        let serviceURL = SetkaServer.liveKitJWTServiceURL.absoluteString
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return """
        (function () {
            if (window.__setkaLiveKitConfigInstalled) return;
            window.__setkaLiveKitConfigInstalled = true;
            const body = JSON.stringify({
                livekit: { livekit_service_url: "\(serviceURL)" }
            });
            const original = window.fetch.bind(window);
            window.fetch = function (input, init) {
                const raw = typeof input === "string" ? input : (input && input.url) || "";
                let path = raw;
                try { path = new URL(raw, window.location.href).pathname; } catch (e) {}
                if (raw === "config.json" || path === "/config.json" || path.endsWith("/config.json")) {
                    return Promise.resolve(new Response(body, {
                        status: 200,
                        headers: { "Content-Type": "application/json" }
                    }));
                }
                return original(input, init);
            };
        })();
        """
    }

    static func resolvedWallpaperURL(style: String?,
                                     defaultStyle: String?,
                                     colorScheme: ColorScheme) -> URL? {
        let resolved = style?.nilIfEmpty ?? defaultStyle?.nilIfEmpty
        switch resolved {
        case SetkaRoomWallpaperStyles.auto, nil:
            return SetkaWallpaperDefaults.defaultWallpaperURL(isDark: colorScheme == .dark)
        case SetkaRoomWallpaperStyles.light:
            return SetkaWallpaperDefaults.lightWallpaperURL
        case SetkaRoomWallpaperStyles.dark:
            return SetkaWallpaperDefaults.darkWallpaperURL
        default:
            if let uri = SetkaRoomWallpaperStyles.customURI(resolved) {
                return URL(string: uri)
            }
            return nil
        }
    }

    static func injectionScript(customization: SetkaCustomization,
                                wallpaperStyle: String?,
                                colorScheme: ColorScheme) -> String {
        func quoted(_ value: String?) -> String {
            guard let value, !value.isEmpty else { return "" }
            return value
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "'", with: "\\'")
        }

        let accent = quoted(customization.accentColorHex)
        let topBarBg = quoted(customization.topBarBackgroundColorHex)
        let topBarText = quoted(customization.topBarTextColorHex)
        let headerBlur = customization.enableBlurEffects ? "10px" : "0px"
        let footerBlur = customization.enableBlurEffects ? "12px" : "0px"
        let transitionMs = customization.enableChatAnimations ? "150ms" : "0ms"
        let audioBgImage: String = {
            guard customization.callAudioBackgroundStyle == SetkaCallAudioBackgroundStyles.wallpaper,
                  let url = resolvedWallpaperURL(style: wallpaperStyle,
                                                 defaultStyle: customization.defaultRoomWallpaperStyle,
                                                 colorScheme: colorScheme)?.absoluteString else {
                return ""
            }
            return quoted(url)
        }()

        return """
        (function () {
            const root = document.documentElement;
            if (!root) return;
            root.style.setProperty('--setka-call-header-blur', '\(headerBlur)');
            root.style.setProperty('--setka-call-footer-blur', '\(footerBlur)');
            root.style.setProperty('--setka-call-transition-duration', '\(transitionMs)');
            if ('\(accent)') root.style.setProperty('--setka-call-accent', '\(accent)');
            if ('\(topBarBg)') root.style.setProperty('--setka-call-topbar-bg', '\(topBarBg)');
            if ('\(topBarText)') root.style.setProperty('--setka-call-topbar-text', '\(topBarText)');
            if ('\(audioBgImage)') {
                root.style.setProperty('--setka-call-audio-bg-image', "url('\(audioBgImage)')");
            } else {
                root.style.removeProperty('--setka-call-audio-bg-image');
            }
            let styleTag = document.getElementById('setka-native-call-style');
            if (!styleTag) {
                styleTag = document.createElement('style');
                styleTag.id = 'setka-native-call-style';
                document.head.appendChild(styleTag);
            }
            styleTag.textContent = `
                [data-testid="lobby_joinCall"] {
                    display: none !important;
                }
            `;
            if (!window.__setkaNativeCallLobbyJoinObserverInstalled) {
                window.__setkaNativeCallLobbyJoinObserverInstalled = true;
                const hideLobbyJoin = () => {
                    document.querySelectorAll('[data-testid="lobby_joinCall"]').forEach((node) => {
                        node.style.display = 'none';
                    });
                };
                hideLobbyJoin();
                const observerTarget = document.body || document.documentElement;
                if (observerTarget) {
                    new MutationObserver(hideLobbyJoin).observe(observerTarget, {
                        childList: true,
                        subtree: true,
                    });
                }
            }
        })();
        """
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
