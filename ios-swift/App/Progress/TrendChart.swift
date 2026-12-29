import AlexFitCore
import Charts
import SwiftUI

struct TrendPoint: Identifiable, Hashable {
    let id: Int
    let day: Day
    let value: Double
}

/// Verlauf eines einzelnen Werts. Halten und ziehen zeigt den Wert eines Tages.
struct TrendChart: View {
    let title: String
    let points: [TrendPoint]
    var color: Color = .flame
    var goal: Double?
    let text: (Double) -> String
    let axis: (Double) -> String
    @State private var selection: Date?

    private var selected: TrendPoint? {
        guard let selection else { return nil }
        return points.min { abs($0.day.noon.timeIntervalSince(selection)) < abs($1.day.noon.timeIntervalSince(selection)) }
    }
    private func date(_ point: TrendPoint) -> String { point.day.text(.dateTime.day().month().year()) }
    private var domain: ClosedRange<Double> {
        let values = points.map(\.value) + [goal].compactMap { $0 }
        let low = values.min() ?? 0, high = values.max() ?? 1, space = max((high - low) * 0.12, abs(high) * 0.01, 0.5)
        return max(0, low - space)...(high + space)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let shown = selected ?? points.last {
                Text("\(selected == nil ? "Zuletzt " : "")\(date(shown)): \(text(shown.value))").font(.subheadline.weight(.semibold))
            }
            Chart {
                if let goal {
                    RuleMark(y: .value("Ziel", goal)).foregroundStyle(.secondary).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        .annotation(position: .top, alignment: .leading) { Text("Ziel \(axis(goal))").font(.caption).foregroundStyle(.secondary) }
                }
                ForEach(points) { point in
                    LineMark(x: .value("Datum", point.day.noon), y: .value(title, point.value)).foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .accessibilityLabel(date(point)).accessibilityValue(text(point.value)).accessibilityHidden(points.count <= 40)
                    if points.count <= 40 {
                        PointMark(x: .value("Datum", point.day.noon), y: .value(title, point.value)).foregroundStyle(color).symbolSize(point.id == points.last?.id ? 90 : 45)
                            .accessibilityLabel(date(point)).accessibilityValue(text(point.value))
                    }
                }
                if let selected {
                    RuleMark(x: .value("Datum", selected.day.noon)).foregroundStyle(Color.line)
                    PointMark(x: .value("Datum", selected.day.noon), y: .value(title, selected.value)).foregroundStyle(color).symbolSize(140).accessibilityHidden(true)
                }
            }
            .chartYScale(domain: domain)
            .chartXScale(range: .plotDimension(padding: 10))
            .chartXSelection(value: $selection)
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { mark in
                    AxisGridLine().foregroundStyle(Color.line)
                    AxisValueLabel { if let value = mark.as(Double.self) { Text(axis(value)) } }
                }
            }
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated)) } }
            .frame(height: 190)
            .accessibilityLabel(title)
        }
    }
}

/// Zeitraum einer Auswertung.
enum TrendRange: Int, CaseIterable {
    case month = 30, quarter = 90, half = 180, year = 365, all = 0
    var title: String {
        switch self {
        case .month: "1 M"
        case .quarter: "3 M"
        case .half: "6 M"
        case .year: "1 J"
        case .all: "Alle"
        }
    }
    func contains(_ day: Day, today: Day) -> Bool { self == .all || day >= today + -rawValue }
}

struct RangePicker: View {
    @Binding var range: TrendRange
    var body: some View {
        Picker("Zeitraum", selection: $range) { ForEach(TrendRange.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
    }
}
