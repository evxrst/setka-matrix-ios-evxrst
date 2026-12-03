//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum SetkaLaunchGreeting {
    enum Period: Equatable {
        case morning
        case afternoon
        case evening
        case night

        init(hour: Int) {
            switch hour {
            case 5..<12:
                self = .morning
            case 12..<18:
                self = .afternoon
            case 18..<22:
                self = .evening
            default:
                self = .night
            }
        }
    }

    /// Local handle shown in greetings, e.g. `@alice` from `@alice:setka-matrix.ru`.
    static func handle(from userID: String?) -> String? {
        guard let userID, !userID.isEmpty else { return nil }

        var localPart = userID
        if localPart.hasPrefix("@") {
            localPart.removeFirst()
        }
        if let colon = localPart.firstIndex(of: ":") {
            localPart = String(localPart[..<colon])
        }
        guard !localPart.isEmpty else { return nil }
        return "@\(localPart)"
    }

    static func message(userID: String?,
                        now: Date = .now,
                        calendar: Calendar = .current) -> String {
        let hour = calendar.component(.hour, from: now)
        let handle = handle(from: userID)

        switch Period(hour: hour) {
        case .morning:
            if let handle {
                return UntranslatedL10n.screenSetkaLaunchGreetingMorning(handle)
            }
            return UntranslatedL10n.screenSetkaLaunchGreetingMorningGeneric
        case .afternoon:
            if let handle {
                return UntranslatedL10n.screenSetkaLaunchGreetingAfternoon(handle)
            }
            return UntranslatedL10n.screenSetkaLaunchGreetingAfternoonGeneric
        case .evening:
            if let handle {
                return UntranslatedL10n.screenSetkaLaunchGreetingEvening(handle)
            }
            return UntranslatedL10n.screenSetkaLaunchGreetingEveningGeneric
        case .night:
            if let handle {
                return UntranslatedL10n.screenSetkaLaunchGreetingNight(handle)
            }
            return UntranslatedL10n.screenSetkaLaunchGreetingNightGeneric
        }
    }
}
