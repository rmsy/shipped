// PassCopy.swift
import SwiftUI

/// Every string the Emergency pass screen shows or VoiceOver reads, from
/// `EmergencyPass.xcstrings`. The board's copy, a placeholder until Isaac
/// approves it (#129). Times and days follow the phone's time zone and
/// locale.
enum PassCopy {
    private static let table = "EmergencyPass"

    static var title: Text {
        Text("Emergency pass", tableName: table, comment: "Title of the Emergency pass screen.")
    }

    // MARK: Available

    static var headline: Text {
        Text("Need a minute?", tableName: table, comment: "Emergency pass: headline while this week's pass is unused.")
    }

    static var lede: Text {
        Text("Unlock everything for one hour. One pass a week. It resets Monday.", tableName: table,
             comment: "Emergency pass: under the headline while this week's pass is unused.")
    }

    static var holdToUse: Text {
        Text("hold to use", tableName: table,
             comment: "Emergency pass: inside the ring, under the pass's minutes (“60”), before it is pressed.")
    }

    static var keepHolding: Text {
        Text("keep holding", tableName: table,
             comment: "Emergency pass: inside the ring while it is pressed and filling.")
    }

    static func passesLeft(_ count: Int) -> Text {
        Text("\(count) pass left this week", tableName: table,
             comment: "Emergency pass: under the ring while this week's pass is unused.")
    }

    static var holdLabel: Text {
        Text("Hold to use your pass", tableName: table,
             comment: "VoiceOver: the ring that uses the emergency pass when pressed and held.")
    }

    static var holdHint: Text {
        Text("Asks before using your pass.", tableName: table,
             comment: "VoiceOver hint: activating the ring asks to confirm before the pass is used.")
    }

    static var useFailed: String {
        String(localized: "Couldn’t start your pass. Try again.", table: table,
               comment: "Emergency pass: under the ring when using the pass failed.")
    }

    // MARK: Confirming, for VoiceOver and Switch Control

    static var confirmTitle: Text {
        Text("Use your pass now?", tableName: table,
             comment: "Emergency pass: title of the confirmation VoiceOver and Switch Control users get instead of pressing and holding.")
    }

    static var confirmMessage: Text {
        Text("Your apps open for one hour.", tableName: table,
             comment: "Emergency pass: message of the confirmation before using the pass.")
    }

    static var confirmUse: Text {
        Text("Use pass", tableName: table, comment: "Emergency pass: the confirmation's button that uses the pass.")
    }

    static var confirmCancel: Text {
        Text("Cancel", tableName: table, comment: "Emergency pass: the confirmation's button that keeps the pass.")
    }

    // MARK: Running

    static var running: Text {
        Text("Everything is open.", tableName: table, comment: "Emergency pass: headline while the pass runs.")
    }

    static func locksAgain(at time: Date, timeZone: TimeZone) -> Text {
        let clock = time.formatted(Date.FormatStyle(timeZone: timeZone).hour().minute())
        return Text("Apps lock again at \(clock).", tableName: table,
                    comment: "Emergency pass: while the pass runs, when it ends, as in “Apps lock again at 3:34 PM.”")
    }

    static var left: Text {
        Text("left", tableName: table, comment: "Emergency pass: inside the ring, under the time left (“47:12”).")
    }

    static func minutesLeft(_ minutes: Int) -> Text {
        Text("\(minutes) minutes left", tableName: table,
             comment: "VoiceOver: the ring while the pass runs, the minutes left rounded up.")
    }

    // MARK: Used

    static var used: Text {
        Text("Used", tableName: table, comment: "Emergency pass: inside the ring once this week's pass was used.")
    }

    static func usedAt(_ time: Date, timeZone: TimeZone) -> String {
        time.formatted(Date.FormatStyle(timeZone: timeZone).weekday(.wide).hour().minute())
    }

    static func usedLabel(_ time: Date, timeZone: TimeZone) -> Text {
        let when = usedAt(time, timeZone: timeZone)
        return Text("Used \(when)", tableName: table,
                    comment: "VoiceOver: the ring once this week's pass was used, with when, as in “Used Tuesday, 3:12 PM”.")
    }

    static func nextPass(_ time: Date, timeZone: TimeZone) -> Text {
        let day = time.formatted(Date.FormatStyle(timeZone: timeZone).weekday(.wide))
        return Text("Your next pass is \(day).", tableName: table,
                    comment: "Emergency pass: headline once this week's pass was used; the weekday the next one comes, as in “Monday”.")
    }

    static var onePerWeek: Text {
        Text("One pass a week.", tableName: table, comment: "Emergency pass: under the headline once this week's pass was used.")
    }
}
