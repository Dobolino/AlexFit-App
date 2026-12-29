import AlexFitCore
import SwiftUI

struct TemplatesScreen: View {
    let state: AppState
    let today: Day
    @State private var deleting: WorkoutTemplate?
    @State private var problem: String?

    var body: some View {
        let data = state.store.data, phase = data.program(today: today).phase
        ThemedList { ForEach(data.workoutTemplates) { template in
            NavigationLink { TemplateScreen(state: state, today: today, id: template.id) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(template.name.swiss).font(.display(.title3))
                    Text(["\(template.exercises.count) Übungen", template.created?.text(.dateTime.day().month().year())].compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(.secondary)
                    if let day = template.scheduledDay { Chip("Standard für \(TrainingPlan.title(day, in: phase))", symbol: "pin", isAccent: true) }
                }
            }
            .swipeActions { Button("Löschen", systemImage: "trash", role: .destructive) { deleting = template } }
        } }
        .overlay {
            if data.workoutTemplates.isEmpty {
                ContentUnavailableView("Noch keine Vorlagen", systemImage: "square.stack", description: Text("Im laufenden Training unter «Mehr» speicherst du den Aufbau als Vorlage."))
            }
        }
        .screenBackground()
        .navigationTitle("Eigene Vorlagen").navigationBarTitleDisplayMode(.inline)
        .alert("Vorlage löschen?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { template in
            Button("Löschen", role: .destructive) { problem = state.change { $0.deleteTemplate(template.id) } }
            Button("Abbrechen", role: .cancel) {}
        } message: { template in Text("«\(template.name.swiss)» wird gelöscht. Gespeicherte Trainings bleiben.") }
        .problemAlert("Nicht gelöscht", $problem)
    }
}

private struct TemplateScreen: View {
    let state: AppState
    let today: Day
    let id: String
    @State private var problem: String?
    @State private var asksToReplace = false

    var body: some View {
        let data = state.store.data, phase = data.program(today: today).phase, catalog = ExerciseCatalog.shared
        if let template = data.workoutTemplates.first(where: { $0.id == id }) {
            ThemedList {
                Section {
                    Picker("Standard für", selection: Binding(get: { template.scheduledDay }, set: { day in problem = state.change { $0.scheduleTemplate(id, for: day) } })) {
                        Text("Keinen Tag").tag(String?.none)
                        ForEach(TrainingPlan.phase(phase).days.filter { !$0.isFlexibleCardio }, id: \.id) { Text($0.name).tag(String?.some($0.id)) }
                    }
                } footer: { Text("Als Standard ersetzt die Vorlage den Plan dieses Trainingstags. Ohne Tag gilt wieder der Plan deiner Phase.") }
                Section("Übungen") {
                    ForEach(Array(template.exercises.enumerated()), id: \.offset) { _, exercise in
                        LabeledContent(catalog.title(exercise.name), value: "\(exercise.sets ?? 3) × \(exercise.reps ?? "offen")")
                    }
                }
            }
            .screenBackground()
            .navigationTitle(template.name.swiss).navigationBarTitleDisplayMode(.inline)
            .toolbarVisibility(.hidden, for: .tabBar)
            .actionBar {
                Button { if data.activeWorkout == nil { start() } else { asksToReplace = true } } label: { Label("Als freies Training starten", systemImage: "play.fill").bigLabel() }
                    .buttonStyle(.borderedProminent)
                    .confirmationDialog("Es läuft bereits ein Training.", isPresented: $asksToReplace, titleVisibility: .visible) {
                        Button("Neu starten", role: .destructive, action: start)
                    } message: { Text("Das laufende Training wird verworfen.") }
            }
            .problemAlert("Das ging nicht", $problem)
        }
    }

    private func start() { problem = state.workout.start(templateID: id, today: today) }
}
