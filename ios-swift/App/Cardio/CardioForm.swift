import AlexFitCore
import SwiftUI

enum CardioFormTarget: Identifiable {
    case new(CardioType, Day)
    /// Der gespeicherte Eintrag und seine lesbare Form.
    case edit(JSONValue, CardioEntry)
    var id: String { switch self { case .new: "neu"; case .edit(let raw, _): "\(raw.hashValue)" } }
}

/// Cardio nachtragen oder ändern.
struct CardioForm: View {
    let state: AppState
    private let raw: JSONValue?
    private let original: CardioEntry
    @Environment(\.dismiss) private var dismiss
    @State private var type: CardioType
    @State private var date: Date
    @State private var hours: Int
    @State private var minutes: Int
    @State private var seconds: Int
    @State private var distance: String
    @State private var heartRate: String
    @State private var intensity: CardioEntry.Intensity?
    @State private var note: String
    @State private var problem: String?
    @State private var asksToDelete = false
    private enum Field { case distance, heartRate, note }
    @FocusState private var focus: Field?

    init(state: AppState, target: CardioFormTarget) {
        self.state = state
        switch target {
        case .new(let type, let today): (raw, original) = (nil, CardioEntry(type: type, date: today, minutes: 0))
        case .edit(let json, let entry): (raw, original) = (json, entry)
        }
        let total = original.totalSeconds
        func text(_ value: Double?) -> String { value.map { $0.formatted(.number.precision(.fractionLength(0...2)).grouping(.never)) } ?? "" }
        _type = State(initialValue: original.type); _date = State(initialValue: original.date.noon)
        _hours = State(initialValue: min(23, total / 3600)); _minutes = State(initialValue: total / 60 % 60); _seconds = State(initialValue: total % 60)
        _distance = State(initialValue: text(original.type == .rowing ? original.meters : original.km))
        _heartRate = State(initialValue: text(original.heartRate)); _intensity = State(initialValue: original.intensity); _note = State(initialValue: original.note)
    }

    private var entry: CardioEntry {
        var entry = original
        let time = hours * 3600 + minutes * 60 + seconds, value = decimal(distance).flatMap { $0 > 0 ? $0 : nil }
        entry.type = type
        entry.date = Day(date)
        // Unveränderte Zeit behält ihre volle Genauigkeit.
        if time != original.totalSeconds { entry.minutes = CardioEntry.minutes(hours: hours, minutes: minutes, seconds: seconds) }
        entry.km = type == .rowing || type == .hiit ? nil : value
        entry.meters = type == .rowing ? value : nil
        entry.heartRate = decimal(heartRate).flatMap { $0 > 0 ? $0 : nil }
        entry.intensity = intensity
        entry.note = note
        return entry
    }
    private var isValid: Bool {
        entry.minutes > 0 && (distance.isEmpty || type == .hiit || (decimal(distance) ?? 0) > 0) && (heartRate.isEmpty || (30...250).contains(decimal(heartRate) ?? 0))
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroll in ThemedForm {
                Section {
                    if raw == nil {
                        Picker("Sportart", selection: $type) { ForEach(CardioType.allCases, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) } }
                    } else {
                        LabeledContent("Sportart", value: type.title)
                    }
                    DatePicker("Datum", selection: $date, in: ...max(Date.now, original.date.noon), displayedComponents: .date)
                }
                Section("Dauer") {
                    HStack(spacing: 0) {
                        wheel("Stunden", "Std.", $hours, 24); wheel("Minuten", "Min.", $minutes, 60); wheel("Sekunden", "Sek.", $seconds, 60)
                    }
                    .frame(height: 130)
                }
                Section {
                    if let unit = type.distanceUnit { NumberField(title: "Distanz", unit: unit, text: $distance, prompt: "keine").focused($focus, equals: .distance).id(Field.distance) }
                    if let tempo = entry.tempo, entry.minutes > 0 { LabeledContent("Tempo", value: tempo) }
                    NumberField(title: "Puls im Mittel", unit: "bpm", text: $heartRate, prompt: "kein", keyboard: .numberPad).focused($focus, equals: .heartRate).id(Field.heartRate)
                    IntensityPicker(selection: $intensity)
                    TextField("Notiz", text: $note, axis: .vertical).focused($focus, equals: .note).id(Field.note)
                } header: { Text("Freiwillig") } footer: { Text("Kalorien schätzt die App nicht, denn das wären keine Messwerte.") }
                if raw != nil { Section { Button("Eintrag löschen", role: .destructive) { asksToDelete = true } } }
            }
            // Sonst liegt «Fertig» über dem Feld, in das man gerade tippt.
            .task(id: focus) {
                guard let focus, (try? await Task.sleep(for: .milliseconds(350))) != nil else { return }
                withAnimation { scroll.scrollTo(focus, anchor: .center) }
            }
            }
            .keyboardDone()
            .navigationTitle(raw == nil ? "Cardio nachtragen" : "Cardio ändern").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(role: .confirm, action: save) { Text("Sichern").onBright() }.disabled(!isValid) }
            }
            .alert("Eintrag löschen?", isPresented: $asksToDelete) {
                Button("Löschen", role: .destructive) {
                    guard let raw else { return }
                    problem = state.change { $0.delete(raw, from: .cardio) }
                    if problem == nil { dismiss() }
                }
                Button("Abbrechen", role: .cancel) {}
            } message: { Text("\(original.type.title) vom \(original.date.short) wird gelöscht.") }
            .problemAlert("Nicht gespeichert", $problem)
        }
        .tint(.sea)
    }

    private func wheel(_ title: String, _ unit: String, _ value: Binding<Int>, _ count: Int) -> some View {
        Picker(title, selection: value) { ForEach(0..<count, id: \.self) { Text("\($0) \(unit)").tag($0) } }.pickerStyle(.wheel)
    }

    private func save() {
        problem = state.change { try $0.saveCardio(entry, replacing: raw, id: UUID().uuidString.lowercased()) }
        if problem == nil { dismiss() }
    }
}
