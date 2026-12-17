import SwiftUI
import WidgetKit

/// Every widget and Live Activity the extension offers. Each widget ticket
/// adds its own line here (#101, #126, #127).
@main
struct WidgetsBundle: WidgetBundle {
    var body: some Widget {
        LockScreenWidget()
        TodayWidget()
        TodaysCommitsWidget()
        StreakWidget()
        WeekWidget()
        PassLiveActivity()
    }
}
