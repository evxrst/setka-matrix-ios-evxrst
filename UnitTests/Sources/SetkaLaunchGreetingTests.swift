//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import Foundation
import Testing

struct SetkaLaunchGreetingTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    @Test
    func handleStripsHomeserver() {
        #expect(SetkaLaunchGreeting.handle(from: "@alice:setka-matrix.ru") == "@alice")
        #expect(SetkaLaunchGreeting.handle(from: "@bob:matrix.org") == "@bob")
        #expect(SetkaLaunchGreeting.handle(from: "carol:example.com") == "@carol")
        #expect(SetkaLaunchGreeting.handle(from: nil) == nil)
        #expect(SetkaLaunchGreeting.handle(from: "") == nil)
        #expect(SetkaLaunchGreeting.handle(from: "@") == nil)
    }

    @Test(arguments: [
        (5, SetkaLaunchGreeting.Period.morning),
        (11, .morning),
        (12, .afternoon),
        (17, .afternoon),
        (18, .evening),
        (21, .evening),
        (22, .night),
        (0, .night),
        (4, .night)
    ])
    func periodForHour(hour: Int, expected: SetkaLaunchGreeting.Period) {
        #expect(SetkaLaunchGreeting.Period(hour: hour) == expected)
    }

    @Test
    func morningGreetingUsesHandle() {
        let text = SetkaLaunchGreeting.message(userID: "@alice:setka-matrix.ru",
                                               now: date(hour: 9),
                                               calendar: calendar)
        #expect(text == UntranslatedL10n.screenSetkaLaunchGreetingMorning("@alice"))
    }

    @Test
    func eveningGreetingWithoutUser() {
        let text = SetkaLaunchGreeting.message(userID: nil,
                                               now: date(hour: 19),
                                               calendar: calendar)
        #expect(text == UntranslatedL10n.screenSetkaLaunchGreetingEveningGeneric)
    }

    @Test
    func nightGreetingUsesHandle() {
        let text = SetkaLaunchGreeting.message(userID: "@alice:setka-matrix.ru",
                                               now: date(hour: 23),
                                               calendar: calendar)
        #expect(text == UntranslatedL10n.screenSetkaLaunchGreetingNight("@alice"))
    }

    private func date(hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: hour)) ?? Date(timeIntervalSince1970: 0)
    }
}
