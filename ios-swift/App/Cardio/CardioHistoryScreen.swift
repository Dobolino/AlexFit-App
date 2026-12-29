import AlexFitCore
import SwiftUI

/// Verlauf pro Sportart und alle Einträge.
struct CardioHistoryScreen: View {
    let state: AppState
    let today: Day
    @State private var range = TrendRange.quarter
    @State private var form: CardioFormTarget?

    var body: some View {
        let entries = state.store.data[.cardio].compactMap { raw in CardioEntry(json: raw).map { (raw: raw, entry: $0) } }.filter { range.contains($0.entry.date, today: today) }
        ScrollView {
            LazyVStack(spacing: 14) {
                RangePicker(range: $range)
                if entries.isEmpty {
                    ContentUnavailableView("Keine Einträge", systemImage: "figure.run", description: Text("In diesem Zeitraum ist kein Cardio erfasst."))
                } else {
                    AdaptiveStack(spacing: 10) {
                        Tile(value: "\(entries.count)", title: "Einheiten")
                        Tile(value: clock(entries.reduce(0) { $0 + $1.entry.totalSeconds }), title: "Gesamtzeit")
                    }
                    ForEach(CardioType.allCases, id: \.self) { type in
                        let stats = CardioStats(type, entries.map(\.entry))
                        if !stats.entries.isEmpty { card(stats) }
                    }
                    Card {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Einträge").caps().foregroundStyle(.secondary)
                            ForEach(Array(entries.reversed().enumerated()), id: \.offset) { index, item in
                                if index > 0 { Divider() }
                                Button { form = .edit(item.raw, item.entry) } label: { CardioRow(entry: item.entry) }.buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding()
        }
        .screenBackground()
        .navigationTitle("Cardio-Verlauf").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Nachtragen", systemImage: "plus") { form = .new(entries.last?.entry.type ?? .rowing, today) } }
        .sheet(item: $form) { CardioForm(state: state, target: $0) }
    }

    private func card(_ stats: CardioStats) -> some View {
        let measure = CardioMeasure(stats.type)
        let points = stats.entries.enumerated().compactMap { index, entry in measure.value(entry).map { TrendPoint(id: index, day: entry.date, value: $0) } }
        return Card {
            VStack(alignment: .leading, spacing: 8) {
                Label(stats.type.title, systemImage: stats.type.symbol).font(.display(.title3))
                Text(["\(stats.entries.count) \(stats.entries.count == 1 ? "Einheit" : "Einheiten")", clock(Int((stats.minutes * 60).rounded())), stats.average.map { "im Mittel \(measure.text($0))" }]
                    .compactMap { $0 }.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
                if points.count >= 2 {
                    TrendChart(title: stats.type.title, points: points, color: .sea, text: measure.text, axis: measure.axis)
                    Text(measure.caption).font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text(points.isEmpty ? "Ohne Distanz gibt es kein Tempo." : "Eine Kurve erscheint ab zwei Einheiten mit Werten.").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }
}
