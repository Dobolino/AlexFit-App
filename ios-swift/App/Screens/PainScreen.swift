import AlexFitCore
import SwiftUI

/// Beschwerden melden. Regeln und Texte wie in der Web-App, ohne medizinische Beurteilung.
struct PainScreen: View {
    let state: AppState
    let today: Day
    @State private var date = Date.now
    @State private var stage: PainReport.Stage
    @State private var exercise: String
    @State private var score = 0
    @State private var isNeurological = false
    @State private var note = ""
    @State private var warning: String?
    @State private var problem: String?
    @State private var savedCount = 0
    @State private var showsSaved = false

    /// Aus dem laufenden Training ist die aktuelle Übung schon gewählt.
    init(state: AppState, today: Day, exercise: String? = nil) {
        self.state = state; self.today = today
        _stage = State(initialValue: exercise == nil ? .before : .during)
        _exercise = State(initialValue: exercise ?? "")
    }

    var body: some View {
        let catalog = ExerciseCatalog.shared, data = state.store.data
        let names = Set(catalog.library.map(\.name) + (data.activeWorkout?.draft.exercises.map(\.definition.name) ?? [])).sorted { catalog.title($0).localizedStandardCompare(catalog.title($1)) == .orderedAscending }
        ThemedForm {
            Section {
                DatePicker("Datum", selection: $date, in: ...Date.now, displayedComponents: .date)
                Picker("Zeitpunkt", selection: $stage) { ForEach(PainReport.Stage.allCases, id: \.self) { Text($0.title).tag($0) } }
                Picker("Betrifft", selection: $exercise) {
                    Text("Allgemeine Nackenbeschwerden").tag("")
                    ForEach(names, id: \.self) { Text(catalog.title($0)).tag($0) }
                }
                .pickerStyle(.navigationLink)
            }
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Stärke")
                        Spacer()
                        Text("\(score)").font(.display(.title)).foregroundStyle(score > 0 ? Color.flame : .primary)
                        Text("von 10").foregroundStyle(.secondary)
                    }
                    Slider(value: Binding(get: { Double(score) }, set: { score = Int($0.rounded()) }), in: 0...10, step: 1)
                        .accessibilityLabel("Stärke der Beschwerden").accessibilityValue("\(score) von 10")
                }
                Toggle("Neue oder zunehmende Taubheit, Kribbeln, Schwäche oder unsicheres Gehen", isOn: $isNeurological)
                TextField("Notiz, optional", text: $note, axis: .vertical)
            } footer: {
                Text("Beschwerdeauslösende Übungen werden pausiert. Bei neuen oder zunehmenden neurologischen Symptomen Training unterbrechen und dringend medizinisch abklären lassen.")
            }
            Section {
                Button(action: save) { Text("Beschwerden speichern").bigLabel() }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: 18))
                    .listRowInsets(.init()).listRowBackground(Color.clear)
            }
            let reports = data.painReports.reversed().prefix(20)
            if !reports.isEmpty {
                Section("Letzte Meldungen") {
                    ForEach(Array(reports.enumerated()), id: \.offset) { _, report in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(report.date.short) · \(report.score.formatted()) von 10").font(.headline)
                            Text([report.exercise.isEmpty ? "Allgemein" : catalog.title(report.exercise), report.stage?.title].compactMap { $0 }.joined(separator: " · ")).font(.subheadline)
                            if let note = report.note, !note.isEmpty { Text(note).font(.subheadline).foregroundStyle(.secondary) }
                            Text(Safety.message(for: report)).font(.footnote).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .screenBackground()
        .navigationTitle("Nacken & Beschwerden").navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.success, trigger: savedCount)
        .alert("Beschwerden gespeichert", isPresented: Binding(get: { warning != nil }, set: { if !$0 { warning = nil } })) {
            Button("Verstanden") {}
        } message: { Text(warning ?? "") }
        .alert("Gespeichert", isPresented: $showsSaved) { Button("OK") {} } message: { Text("Keine Beschwerden erfasst.") }
        .problemAlert("Nicht gespeichert", $problem)
    }

    private func save() {
        let report = PainReport(date: Day(date), stage: stage, exercise: exercise, score: Double(score), neurological: isNeurological,
                                note: note.trimmingCharacters(in: .whitespacesAndNewlines), createdAt: Date.now.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        problem = state.change { $0.logPain(report, id: UUID().uuidString.lowercased(), now: Date.now.timeIntervalSince1970 * 1000) }
        guard problem == nil else { return }
        savedCount += 1
        if score > 0 || isNeurological { warning = Safety.message(for: report) } else { showsSaved = true }
        (score, isNeurological, note) = (0, false, "")
    }
}

extension PainReport.Stage {
    var title: String {
        switch self {
        case .before: "Vor dem Training"
        case .during: "Während des Trainings"
        case .after: "Nach dem Training"
        case .nextDay: "Am Folgetag"
        }
    }
}
