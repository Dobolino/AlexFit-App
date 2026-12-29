import AlexFitCore
import SwiftUI

enum BodyMeasure: String, CaseIterable, Hashable {
    case weight = "Gewicht", waist = "Bauchumfang", bodyFat = "Körperfett"
    var unit: String { switch self { case .weight: "kg"; case .waist: "cm"; case .bodyFat: "%" } }
    var symbol: String { switch self { case .weight: "scalemass"; case .waist: "ruler"; case .bodyFat: "percent" } }
    func text(_ value: Double) -> String { "\(value.formatted(.number.precision(.fractionLength(0...2)))) \(unit)" }
    func signed(_ value: Double) -> String {
        let rounded = (value * 100).rounded() / 100
        return "\(rounded > 0 ? "+" : rounded < 0 ? "−" : "±")\(self == .bodyFat ? "\(axis(abs(rounded))) %-Punkte" : text(abs(rounded)))"
    }
    func axis(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...1))) }
}

struct BodyScreen: View {
    let state: AppState
    let today: Day
    @State var measure: BodyMeasure
    @State private var range = TrendRange.quarter
    @State private var form: BodyFormTarget?

    private struct Value: Identifiable { let id: Int; let day: Day; let value: Double; let note: String }

    private func values(_ data: AppData) -> [Value] {
        let all: [(Day, Double, String)] = switch measure {
        case .weight: data.weights.map { ($0.date, $0.kg, $0.bodyFat.map { "Körperfett \(BodyMeasure.bodyFat.text($0))" } ?? "") }
        case .bodyFat: data.weights.compactMap { entry in entry.bodyFat.map { (entry.date, $0, "") } }
        case .waist: data.waists.map { ($0.date, $0.cm, "") }
        }
        return all.enumerated().sorted { ($0.element.0, $0.offset) < ($1.element.0, $1.offset) }.map { Value(id: $0.offset, day: $0.element.0, value: $0.element.1, note: $0.element.2) }
            .filter { range.contains($0.day, today: today) }
    }

    var body: some View {
        let data = state.store.data, values = values(data)
        ScrollView {
            LazyVStack(spacing: 14) {
                Picker("Messwert", selection: $measure) { ForEach(BodyMeasure.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                if measure == .weight { trend(data) }
                Card {
                    VStack(alignment: .leading, spacing: 12) {
                        RangePicker(range: $range)
                        if values.count >= 2 {
                            TrendChart(title: measure.rawValue, points: values.map { TrendPoint(id: $0.id, day: $0.day, value: $0.value) },
                                       goal: measure == .weight ? data.weightGoal?.goal : nil, text: measure.text, axis: measure.axis).id(measure)
                        } else {
                            Text(values.isEmpty ? "Keine Messung in diesem Zeitraum." : "Eine Kurve erscheint ab zwei Messungen.").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 90)
                        }
                        Text(measure == .waist ? "Immer auf Nabelhöhe messen, entspannt ausgeatmet." : "Einzelwerte schwanken. Schau auch auf Bauchumfang und Kraftverlauf.").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if !values.isEmpty {
                    Card {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Messungen").caps().foregroundStyle(.secondary)
                            ForEach(values.reversed()) { value in
                                if value.id != values.last?.id { Divider() }
                                Button { form = .init(measure: measure == .waist ? .waist : .weight, day: value.day, isEditing: true) } label: {
                                    LinkRow(title: measure.text(value.value), detail: value.day.text(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year()) + (value.note.isEmpty ? "" : " · \(value.note)"), symbol: measure.symbol, color: .flame)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding()
        }
        .screenBackground()
        .navigationTitle("Körperwerte").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Eintragen", systemImage: "plus") { form = .init(measure: measure == .waist ? .waist : .weight, day: today) } }
        .sheet(item: $form) { BodyForm(state: state, target: $0) }
    }

    private func trend(_ data: AppData) -> some View {
        let trend = WeightTrend(data.weights, until: today)
        return AdaptiveStack(spacing: 10) {
            Tile(value: trend.current.map(measure.text) ?? "–", title: "Mittel 7 Tage", detail: "\(trend.currentCount) \(trend.currentCount == 1 ? "Messtag" : "Messtage")")
            Tile(value: trend.isReady ? trend.change.map(measure.signed) ?? "–" : "–", title: "Pro Woche", detail: trend.isReady ? "gegenüber der Vorwoche" : "Braucht je 3 Messtage pro Woche")
        }
    }
}

struct BodyFormTarget: Identifiable {
    let measure: BodyMeasure
    let day: Day
    var isEditing = false
    var id: String { "\(measure.rawValue)-\(day.iso)-\(isEditing)" }
}

/// Eine Messung eintragen oder ändern. Pro Tag gilt ein Wert.
struct BodyForm: View {
    let state: AppState
    let target: BodyFormTarget
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    @State private var value: String
    @State private var bodyFat: String
    @State private var note: String
    @State private var problem: String?
    @State private var asksToDelete = false
    @FocusState private var isFocused: Bool

    init(state: AppState, target: BodyFormTarget) {
        self.state = state
        self.target = target
        let data = state.store.data, weight = target.isEditing ? data.weights.last { $0.date == target.day } : nil
        func text(_ value: Double?) -> String { value.map { $0.formatted(.number.precision(.fractionLength(0...2)).grouping(.never)) } ?? "" }
        _date = State(initialValue: target.day.noon)
        _value = State(initialValue: !target.isEditing ? "" : text(target.measure == .waist ? data.waists.last { $0.date == target.day }?.cm : weight?.kg))
        _bodyFat = State(initialValue: text(weight?.bodyFat))
        _note = State(initialValue: target.isEditing ? data.weightNote(on: target.day) : "")
    }

    private var isWaist: Bool { target.measure == .waist }
    private var day: Day { Day(date) }

    var body: some View {
        let data = state.store.data, weight = data.weights.last { $0.date == day }, waist = data.waists.last { $0.date == day }
        NavigationStack {
            ThemedForm {
                Section {
                    if target.isEditing { LabeledContent("Datum", value: day.short) } else { DatePicker("Datum", selection: $date, in: ...max(Date.now, target.day.noon), displayedComponents: .date) }
                    NumberField(title: target.measure.rawValue, unit: target.measure.unit, text: $value).focused($isFocused)
                } footer: {
                    if !target.isEditing, let old = isWaist ? waist?.cm : weight?.kg { Text("Für diesen Tag gibt es schon \(target.measure.text(old)). Der neue Wert ersetzt ihn.") }
                    if !isWaist, !target.isEditing, day != Day(.now), state.health.isOn(.body) { Text("Nachgetragenes Gewicht hat keine Uhrzeit und kommt darum nicht in Apple Health.") }
                }
                if !isWaist {
                    Section("Freiwillig") {
                        NumberField(title: "Körperfett", unit: "%", text: $bodyFat, prompt: "keine Angabe")
                        TextField("Notiz", text: $note, axis: .vertical)
                    }
                }
                if target.isEditing { Section { Button("Messung löschen", role: .destructive) { asksToDelete = true } } }
            }
            .keyboardDone()
            .navigationTitle(target.measure.rawValue).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(role: .confirm, action: save) { Text("Sichern").onBright() }.disabled(decimal(value) == nil || (!bodyFat.isEmpty && decimal(bodyFat) == nil)) }
            }
            .alert("Messung löschen?", isPresented: $asksToDelete) {
                Button("Löschen", role: .destructive) { finish { if isWaist { $0.deleteWaist(on: target.day) } else if let weight { $0.deleteWeight(weight) } } }
                Button("Abbrechen", role: .cancel) {}
            } message: { Text(!isWaist && weight?.bodyFat != nil ? "Gewicht und Körperfett vom \(day.short) werden gelöscht." : "Der Wert vom \(day.short) wird gelöscht.") }
            .problemAlert("Nicht gespeichert", $problem)
            .onAppear { if !target.isEditing { isFocused = true } }
        }
        .tint(.flame)
    }

    private func save() {
        guard let number = decimal(value) else { return }
        finish { data in
            if isWaist { return try data.saveWaist(WaistEntry(date: day, cm: number)) }
            // Beim Ersetzen bleiben Körperfett und Notiz erhalten, wenn du nichts Neues eingibst.
            let old = target.isEditing ? nil : data.weights.last { $0.date == day }
            try data.saveWeight(WeightEntry(date: day, kg: number, bodyFat: decimal(bodyFat) ?? old?.bodyFat), note: note.isEmpty && old != nil ? data.weightNote(on: day) : note, at: .now)
        }
    }
    private func finish(_ change: (inout AppData) throws -> Void) {
        problem = state.change(change)
        if problem == nil { dismiss() }
    }
}

struct GoalForm: View {
    let state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var start: String
    @State private var goal: String
    @State private var problem: String?

    init(state: AppState) {
        self.state = state
        let old = state.store.data.weightGoal
        func text(_ value: Double?) -> String { value.map { $0.formatted(.number.precision(.fractionLength(0...2)).grouping(.never)) } ?? "" }
        _start = State(initialValue: text(old?.start)); _goal = State(initialValue: text(old?.goal))
    }
    var body: some View {
        NavigationStack {
            ThemedForm {
                Section {
                    NumberField(title: "Startgewicht", unit: "kg", text: $start)
                    NumberField(title: "Zielgewicht", unit: "kg", text: $goal)
                } footer: { Text("Nur für den Balken unter «Fortschritt». Deine Messungen ändern sich nicht.") }
            }
            .keyboardDone()
            .navigationTitle("Gewichtsziel").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) {
                        guard let start = decimal(start), let goal = decimal(goal) else { return }
                        problem = state.change { try $0.setWeightGoal(start: start, goal: goal) }
                        if problem == nil { dismiss() }
                    } label: { Text("Sichern").onBright() }
                    .disabled(decimal(start) == nil || decimal(goal) == nil)
                }
            }
            .problemAlert("Nicht gespeichert", $problem)
        }
        .tint(.flame).presentationDetents([.medium, .large])
    }
}
