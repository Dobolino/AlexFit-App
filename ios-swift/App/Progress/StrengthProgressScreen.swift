import AlexFitCore
import SwiftUI

/// Verlauf jeder Übung und Sätze pro Muskelgruppe.
struct StrengthProgressScreen: View {
    let data: AppData
    let today: Day
    @State var selected: String?
    @State private var range = TrendRange.all
    @State private var showsMaximum = false

    var body: some View {
        let series = data.exerciseSeries(today: today).filter { !$0.points.isEmpty }, muscles = data.setsPerMuscle(today: today)
        ScrollView {
            LazyVStack(spacing: 14) {
                if let current = series.first(where: { $0.name == selected }) ?? series.first {
                    chart(current, series)
                    if !muscles.isEmpty { volume(muscles) }
                    Card {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Bestwerte").caps().foregroundStyle(.secondary)
                            ForEach(series) { item in
                                if item.id != series.first?.id { Divider() }
                                HStack(alignment: .firstTextBaseline) {
                                    Text(ExerciseCatalog.shared.title(item.name))
                                    Spacer(minLength: 12)
                                    Text(item.measure.text(item.best)).fontWeight(.semibold).monospacedDigit()
                                }
                                .padding(.vertical, 12).accessibilityElement(children: .combine)
                            }
                        }
                    }
                } else {
                    ContentUnavailableView("Noch kein Training", systemImage: "dumbbell", description: Text("Nach deinem ersten Krafttraining siehst du hier deinen Verlauf."))
                }
            }
            .padding()
        }
        .screenBackground()
        .navigationTitle("Kraftverlauf").navigationBarTitleDisplayMode(.inline)
    }

    private func chart(_ item: ExerciseSeries, _ all: [ExerciseSeries]) -> some View {
        let isMaximum = showsMaximum && item.measure == .weight
        let points = item.points.enumerated().filter { range.contains($0.element.day, today: today) }.compactMap { index, point in
            (isMaximum ? point.maximum : point.value).map { TrendPoint(id: index, day: point.day, value: $0) }
        }
        return Card {
            VStack(alignment: .leading, spacing: 12) {
                Menu {
                    Picker("Übung", selection: Binding(get: { item.name }, set: { selected = $0 })) { ForEach(all) { Text(ExerciseCatalog.shared.title($0.name)).tag($0.name) } }
                } label: {
                    HStack {
                        Text(ExerciseCatalog.shared.title(item.name)).font(.display(.title2)).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.up.chevron.down").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityHint("Andere Übung wählen")
                RangePicker(range: $range)
                if item.measure == .weight {
                    Picker("Anzeige", selection: $showsMaximum) { Text("Bestes Gewicht").tag(false); Text("Geschätztes Maximum").tag(true) }.pickerStyle(.segmented)
                }
                if points.count >= 2 {
                    TrendChart(title: ExerciseCatalog.shared.title(item.name), points: points, text: item.measure.text, axis: { $0.formatted(.number.precision(.fractionLength(0...1))) }).id("\(item.name)\(isMaximum)")
                } else {
                    Text(points.isEmpty ? "Kein Wert in diesem Zeitraum." : "Eine Kurve erscheint ab zwei Trainings.").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 90)
                }
                Text(isMaximum ? "Aus Gewicht und Wiederholungen geschätzt, kein gemessener Wert." : item.measure.caption).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func volume(_ muscles: [(muscle: String, sets: Int)]) -> some View {
        let most = muscles.map(\.sets).max() ?? 1
        return Card {
            VStack(alignment: .leading, spacing: 12) {
                Text("Sätze in den letzten 7 Tagen").caps().foregroundStyle(.secondary)
                ForEach(muscles, id: \.muscle) { item in
                    VStack(spacing: 5) {
                        HStack { Text(item.muscle.swiss); Spacer(); Text("\(item.sets)").fontWeight(.semibold).monospacedDigit() }
                        GeometryReader { Capsule().fill(Color.flame).frame(width: max(6, $0.size.width * Double(item.sets) / Double(max(1, most)))) }.frame(height: 6)
                    }
                    .accessibilityElement(children: .ignore).accessibilityLabel("\(item.muscle.swiss), \(item.sets) \(item.sets == 1 ? "Satz" : "Sätze")")
                }
                Text("Ohne Übungen auf Zeit.").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

extension ExerciseSeries.Measure {
    func text(_ value: Double) -> String {
        switch self {
        case .weight: value.kg
        case .reps: "\(Int(value)) Wdh."
        case .seconds: "\(Int(value)) s"
        }
    }
    var caption: String {
        switch self {
        case .weight: "Schwerster Satz pro Training, in kg wie eingetragen."
        case .reps: "Meiste Wiederholungen in einem Satz pro Training."
        case .seconds: "Längster Satz pro Training, in Sekunden."
        }
    }
}
