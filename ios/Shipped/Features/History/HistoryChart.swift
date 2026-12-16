// HistoryChart.swift
// The grid as an accessible chart, so VoiceOver's Audio Graphs and chart
// rotor can play and summarise it: one point a day, commits against days.
import Accessibility
import Foundation
import SwiftUI
import SharedKit

struct HistoryChart: AXChartDescriptorRepresentable {
    let weeks: [HistoryWeek]
    let timeZone: TimeZone
    let locale: Locale

    func makeChartDescriptor() -> AXChartDescriptor {
        let counted = weeks.flatMap(\.days).compactMap { day in day.count.map { (day, $0) } }
        let names = counted.map { day, _ in HistoryText.date(day.day, timeZone: timeZone, locale: locale) }
        let points = zip(counted, names).map { entry, name in
            AXDataPoint(x: name, y: Double(entry.1), additionalValues: [], label: HistoryText.status(entry.0))
        }
        let highest = Double(max(counted.map(\.1).max() ?? 0, counted.compactMap(\.0.countingGoal).max() ?? 0, 1))
        let xAxis = AXCategoricalDataAxisDescriptor(title: HistoryText.dayAxis, categoryOrder: names)
        let yAxis = AXNumericDataAxisDescriptor(
            title: HistoryText.commitsAxis,
            range: 0...highest,
            gridlinePositions: []
        ) { value in
            value.formatted(.number.precision(.fractionLength(0)).locale(locale))
        }
        let series = AXDataSeriesDescriptor(name: HistoryText.commitsAxis, isContinuous: false, dataPoints: points)
        return AXChartDescriptor(
            title: HistoryText.chartTitle,
            summary: HistoryText.summary(weeks),
            xAxis: xAxis,
            yAxis: yAxis,
            additionalAxes: [],
            series: [series]
        )
    }
}
