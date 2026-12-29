import AlexFitCore
import SwiftUI

struct TrainingLogScreen: View {
    let state: AppState
    let today: Day
    private enum Filter: String, CaseIterable { case all = "Alle", strength = "Kraft", cardio = "Cardio" }
    @State private var filter = Filter.all
    @State private var search = ""

    var body: some View {
        let entries = state.store.data.trainingLog(today: today).filter { filter == .all || $0.isCardio == (filter == .cardio) }.filter(matches)
        ScrollView {
            LazyVStack(spacing: 10) {
                Picker("Art", selection: $filter) { ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                if entries.isEmpty {
                    if search.isEmpty { ContentUnavailableView("Noch keine Einheiten", systemImage: "clock.arrow.circlepath") } else { ContentUnavailableView.search(text: search) }
                } else {
                    Text("\(entries.count) \(entries.count == 1 ? "Einheit" : "Einheiten")").font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(entries) { entry in
                    NavigationLink { LogDetailScreen(state: state, entry: entry) } label: { LogRow(entry: entry).padding(.horizontal).padding(.vertical, 4).surface(radius: 20) }.buttonStyle(.plain)
                }
            }
            .padding()
        }
        .screenBackground()
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Übung, Notiz oder Datum")
        .navigationTitle("Trainingsverlauf").navigationBarTitleDisplayMode(.inline)
    }

    private func matches(_ entry: LogEntry) -> Bool {
        let words = search.split(separator: " ")
        guard !words.isEmpty else { return true }
        let text = ([entry.title, entry.note, entry.date?.iso ?? "", entry.date?.text(.dateTime.weekday(.wide).day().month(.wide).year()) ?? ""]
            + entry.exercises.flatMap { [$0.name, ExerciseCatalog.shared.title($0.name)] }).joined(separator: " ")
        return words.allSatisfy { text.localizedStandardContains($0) }
    }
}

struct LogRow: View {
    let entry: LogEntry
    var showsDate = true
    var body: some View {
        let records = entry.exercises.flatMap(\.sets).filter(\.isRecord).count
        let parts = [
            entry.cardio.map(\.details) ?? entry.seconds.map { "\(Int(($0 / 60).rounded())) Min." },
            entry.source == .history && !entry.exercises.isEmpty ? "\(entry.exercises.count) \(entry.exercises.count == 1 ? "Übung" : "Übungen")" : nil,
            entry.done > 0 ? "\(Int(entry.done)) \(entry.done == 1 ? "Satz" : "Sätze")" : nil, records > 0 ? "\(records) \(records == 1 ? "Bestwert" : "Bestwerte")" : nil,
        ].compactMap { $0 }
        LinkRow(title: entry.title.swiss, detail: ((showsDate ? [entry.date?.short ?? "Ohne Datum"] : []) + parts).joined(separator: " · "),
                symbol: entry.cardio?.type.symbol ?? (entry.isCardio ? "figure.run" : "dumbbell"), color: entry.isCardio ? .sea : .violet)
    }
}

struct LogDetailScreen: View {
    let state: AppState
    let entry: LogEntry
    @Environment(\.dismiss) private var dismiss
    @State private var asksToDelete = false
    @State private var problem: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Card {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(entry.title.swiss).font(.display(.title))
                        Text(entry.date?.text(.dateTime.weekday(.wide).day().month(.wide).year()) ?? "Datum nicht gespeichert").foregroundStyle(.secondary)
                        FlowLayout {
                            Chip(entry.status.rawValue, symbol: entry.status == .partial ? "circle.lefthalf.filled" : "checkmark")
                            Chip(entry.cardio.map { clock($0.totalSeconds) } ?? entry.seconds.map { "\(Int(($0 / 60).rounded())) Min." } ?? "Dauer nicht gespeichert", symbol: "clock")
                            if entry.done > 0 { Chip(entry.planned.map { "\(Int(entry.done)) von \(Int($0)) Sätzen" } ?? "\(Int(entry.done)) \(entry.done == 1 ? "Satz" : "Sätze")") }
                            if entry.volume > 0 { Chip("\(Int(entry.volume.rounded()).formatted()) kg bewegt") }
                            if let cardio = entry.cardio {
                                if let distance = cardio.distance { Chip(distance) }
                                if let tempo = cardio.tempo { Chip(tempo) }
                                if let pulse = cardio.heartRate { Chip("\(Int(pulse)) bpm") }
                                if let intensity = cardio.intensity { Chip(intensity.title) }
                            }
                        }
                        if !entry.note.isEmpty { Text(entry.note) }
                    }
                }
                HealthEntryCard(raw: entry.raw, source: entry.source)
                ForEach(Array(entry.exercises.enumerated()), id: \.offset) { _, exercise in card(exercise) }
                if entry.source == .history, entry.exercises.isEmpty { Text("Zu dieser Einheit sind keine Übungen gespeichert.").foregroundStyle(.secondary) }
                Button("Einheit löschen", role: .destructive) { asksToDelete = true }.buttonStyle(.bordered).padding(.top, 8)
            }
            .padding()
        }
        .screenBackground()
        .navigationTitle(entry.isCardio ? "Cardio" : "Training").navigationBarTitleDisplayMode(.inline)
        .alert("Einheit löschen?", isPresented: $asksToDelete) {
            Button("Löschen", role: .destructive) {
                problem = state.change { $0.delete(entry.raw, from: entry.source) }
                if problem == nil { dismiss() }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: { Text("\(entry.title.swiss)\(entry.date.map { " vom \($0.short)" } ?? "") wird aus dem Verlauf entfernt. Auch Serie und Bestwerte rechnen dann ohne diese Einheit.") }
        .problemAlert("Nicht gelöscht", $problem)
    }

    private func card(_ exercise: LogEntry.Exercise) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Text(ExerciseCatalog.shared.title(exercise.name)).font(.display(.title3))
                Text(exercise.basis.rawValue).font(.footnote).foregroundStyle(.secondary)
                if exercise.sets.isEmpty { Text("Keine Sätze gespeichert.").foregroundStyle(.secondary) }
                ForEach(Array(exercise.sets.enumerated()), id: \.offset) { index, set in
                    Divider()
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\(index + 1)").foregroundStyle(.secondary).monospacedDigit()
                        VStack(alignment: .leading, spacing: 2) {
                            Text(text(set)).fontWeight(.semibold)
                            let extra = [set.rpe.map { "RPE \($0.formatted())" }, set.drops.isEmpty ? nil : "Dropsatz: \(set.drops.map { $0.formatted() }.joined(separator: " + ")) Wdh."].compactMap { $0 }
                            if !extra.isEmpty { Text(extra.joined(separator: " · ")).font(.footnote).foregroundStyle(.secondary) }
                        }
                        Spacer(minLength: 0)
                        if set.isRecord { Label("Bestwert", systemImage: "trophy.fill").font(.footnote.weight(.semibold)).foregroundStyle(Color.gold) }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
    private func text(_ set: LogEntry.Set) -> String {
        let load = set.isBodyweight ? "Körpergewicht" + ((set.weight ?? 0) > 0 ? " + \(set.weight!.kg)" : "") : set.weight.map(\.kg) ?? "Last nicht gespeichert"
        let amount = set.amount.map { "\($0.formatted()) \(set.isTime ? "s" : "Wdh.")" } ?? (set.isTime ? "Zeit fehlt" : "Wiederholungen fehlen")
        return "\(load) × \(amount)"
    }
}
