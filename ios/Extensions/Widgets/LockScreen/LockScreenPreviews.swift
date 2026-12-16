// LockScreenPreviews.swift
import SwiftUI
import WidgetKit
import SharedKit

// Every size in every state, as the ticket's tests ask: 0 of 5, 3 of 5, met,
// 7 of 5, a day off, not set up, the subscription ended, and the store
// unreadable. Step through the timeline in the canvas to see each.

#Preview("Circular", as: .accessoryCircular) {
    LockScreenWidget()
} timeline: {
    LockScreenEntry.preview(.counting(counted: 0, goal: 5))
    LockScreenEntry.preview(.counting(counted: 3, goal: 5), streak: 12)
    LockScreenEntry.preview(.counting(counted: 5, goal: 5), streak: 13)
    LockScreenEntry.preview(.counting(counted: 7, goal: 5), streak: 13)
    LockScreenEntry.preview(.dayOff(counted: 2), streak: 12)
    LockScreenEntry.preview(.notSetUp)
    LockScreenEntry.preview(.subscriptionEnded)
    LockScreenEntry(date: .now, model: nil)
}

#Preview("Rectangular", as: .accessoryRectangular) {
    LockScreenWidget()
} timeline: {
    LockScreenEntry.preview(.counting(counted: 0, goal: 5))
    LockScreenEntry.preview(.counting(counted: 3, goal: 5), streak: 12)
    LockScreenEntry.preview(.counting(counted: 5, goal: 5), streak: 13)
    LockScreenEntry.preview(.counting(counted: 7, goal: 5), streak: 13)
    LockScreenEntry.preview(.dayOff(counted: 2), streak: 12)
    LockScreenEntry.preview(.notSetUp)
    LockScreenEntry.preview(.subscriptionEnded)
    LockScreenEntry(date: .now, model: nil)
}

#Preview("Inline", as: .accessoryInline) {
    LockScreenWidget()
} timeline: {
    LockScreenEntry.preview(.counting(counted: 0, goal: 5))
    LockScreenEntry.preview(.counting(counted: 3, goal: 5), streak: 12)
    LockScreenEntry.preview(.counting(counted: 5, goal: 5), streak: 13)
    LockScreenEntry.preview(.counting(counted: 7, goal: 5), streak: 13)
    LockScreenEntry.preview(.dayOff(counted: 2), streak: 12)
    LockScreenEntry.preview(.notSetUp)
    LockScreenEntry.preview(.subscriptionEnded)
    LockScreenEntry(date: .now, model: nil)
}
