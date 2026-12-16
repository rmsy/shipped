// HistoryChart.swift
// The grid as an accessible chart, so VoiceOver's Audio Graphs and chart
// rotor can play and summarise it: one point a day, commits against days.
import Accessibility
import Foundation
import SharedKit

struct HistoryChart: AXChartDescriptorRepresentable {
    let weeks: [HistoryWeek]
    let timeZone: TimeZone
    let locale: Locale

    func makeChartDescriptor() -> AXChartDescriptor {
        let days = weeks.flatMap(\.days).filter { $0.isSelectable && $0.count != nil }
        let names = days.map { HistoryText.date($0.day, timeZone: timeZone, locale: locale) }
        let points = zip(days, names).map { day, name in
            AXDataPoint(x: name, y: Double(day.count ?? 0), additionalValues: [], label: HistoryText.status(day))
        }
        let highest = Double(max(days.compactMap(\.count).max() ?? 0, days.compactMap(\.goal).max() ?? 0, 1))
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
