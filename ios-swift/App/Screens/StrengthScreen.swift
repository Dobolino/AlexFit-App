import AlexFitCore
import SwiftUI

/// Phase, Trainingstage und alles, was zum Plan gehört.
struct StrengthScreen: View {
    let state: AppState
    let today: Day
    @Binding var tab: AppTab
    @State private var showsPhases = false

    private var data: AppData { state.store.data }

    var body: some View {
        let program = data.program(today: today), phase = TrainingPlan.phase(program.phase)
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if Safety.isTrainingOnHold(reports: data.painReports) {
                        Card {
                            Label {
                                Text("Training pausiert: gemeldete neurologische Symptome medizinisch abklären.")
                            } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.flame) }
                        }
                    }
                    phaseCard(program, phase)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Trainingstage").caps().foregroundStyle(.secondary)
                        ForEach(phase.days, id: \.id) { day in
                            if day.isFlexibleCardio {
                                Button { tab = .cardio } label: { Card { row(day) } }
                            } else {
                                NavigationLink(value: Destination.day(day.id)) { Card { row(day) } }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    links
                }
                .padding(.horizontal).padding(.bottom)
            }
            .screenBackground()
            .navigationTitle("Krafttraining")
            .navigationDestination(for: Destination.self) { destination in
                switch destination {
                case .day(let id): PlanDayScreen(state: state, today: today, dayID: id)
                case .week: WeekPlanScreen(state: state, today: today)
                case .templates: TemplatesScreen(state: state, today: today)
                case .pain: PainScreen(state: state, today: today)
                case .blocks: BlockedExercisesScreen(state: state)
                case .dumbbells: DumbbellsScreen(state: state)
                }
            }
        }
        .sheet(isPresented: $showsPhases) { PhaseSheet(state: state, today: today) }
    }

    private enum Destination: Hashable { case day(String), week, templates, pain, blocks, dumbbells }

    private func phaseCard(_ program: ProgramState, _ phase: TrainingPhase) -> some View {
        let week = min(phase.weeks, max(1, program.phaseStart.days(to: today) / 7 + 1))
        return Card {
            VStack(alignment: .leading, spacing: 10) {
                Text("\(phase.label) · Woche \(week) von \(phase.weeks)").caps().foregroundStyle(.tint)
                Text(phase.subtitle).font(.display(.largeTitle))
                Chip("Reserve \(phase.reserve) Wiederholungen", symbol: "gauge.with.needle", isAccent: true)
                Text(phase.guidance).font(.subheadline).foregroundStyle(.secondary)
                if let next = program.suggestedPhase(today: today) {
                    Label("Die geplante Zeit ist um. Als Nächstes folgt \(TrainingPlan.phase(next).subtitle).", systemImage: "arrow.forward.circle").font(.subheadline)
                }
                Button("Phase wechseln") { showsPhases = true }.buttonStyle(.bordered)
            }
        }
    }

    private func row(_ day: PlanDay) -> some View {
        let phase = data.program(today: today).phase, schedule = data.schedule
        let planned = (0..<7).map { today.monday + $0 }.first { schedule.activity(on: $0, phase: phase) == day.id }
        let exercises = data.customPlan(for: day.id) ?? day.exercises
        let last = data.workouts.last { $0.dayID == day.id && $0.name == day.name }
        let detail = day.isFlexibleCardio ? "Im Tab Cardio" : "\(exercises.count) Übungen · \(exercises.reduce(0) { $0 + ($1.sets ?? 3) }) Sätze"
        return DayRow(caption: planned?.text(.dateTime.weekday(.wide)) ?? "Diese Woche nicht geplant", title: day.name,
                      detail: last.map { "\(detail) · zuletzt \($0.date.text(.dateTime.day().month(.abbreviated)))" } ?? detail, color: Color(hex: day.color)) {
            if planned == today { Chip("Heute", isAccent: true) }
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
        }
    }

    private var links: some View {
        let blocked = data.blockedExercises.count, templates = data.workoutTemplates.count
        return Card {
            VStack(spacing: 0) {
                link(.week, "Wochenplan", "Tage ändern und Training verschieben", "calendar")
                link(.templates, "Eigene Vorlagen", templates == 0 ? "Noch keine" : "\(templates) gespeichert", "square.stack")
                link(.pain, "Nacken & Beschwerden", "Melden und Verlauf ansehen", "cross.case")
                link(.blocks, "Übungssperren", blocked == 0 ? "Keine Übung gesperrt" : "\(blocked) gesperrt", "nosign")
                link(.dumbbells, "Hantelstufen", "\(data.dumbbells.weights.count) Gewichte", "dumbbell", isLast: true)
            }
            .buttonStyle(.plain)
        }
    }
    @ViewBuilder private func link(_ destination: Destination, _ title: String, _ detail: String, _ symbol: String, isLast: Bool = false) -> some View {
        NavigationLink(value: destination) { LinkRow(title: title, detail: detail, symbol: symbol, color: AppTab.strength.color) }
        if !isLast { Divider() }
    }
}

/// Vorschau eines Trainingstags mit letztem Stand und Start.
struct PlanDayScreen: View {
    let state: AppState
    let today: Day
    let dayID: String
    @Environment(\.openURL) private var openURL
    @State private var muscles: ExerciseName?
    @State private var problem: String?
    @State private var asksToReplace = false

    private var data: AppData { state.store.data }

    var body: some View {
        let phase = data.program(today: today).phase, custom = data.customPlan(for: dayID)
        if let day = TrainingPlan.phase(phase).day(dayID) {
            let exercises = custom ?? day.exercises, history = data.workouts, blocked = data.blockedExercises
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Card {
                        VStack(spacing: 12) {
                            if let anatomy = Anatomy.shared { BodyFigures(anatomy: anatomy, primary: PlanDay.muscles(of: exercises.map(\.name)), height: 180) }
                            Text("\(exercises.count) Übungen · \(exercises.reduce(0) { $0 + ($1.sets ?? 3) }) Sätze · \(day.duration)").font(.subheadline).foregroundStyle(.secondary)
                            if custom != nil { Chip("Dein gespeicherter Plan", symbol: "pin", isAccent: true) }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    checklist("Aufwärmen", ExerciseCatalog.shared.warmup)
                    Text("Übungen").caps().foregroundStyle(.secondary)
                    ForEach(Array(exercises.enumerated()), id: \.offset) { index, exercise in
                        row(index, exercise, last: WorkoutDraft.previousSet(exercise.name, index: 0, history: history), isBlocked: blocked.contains(exercise.name))
                    }
                    checklist("Abwärmen", ExerciseCatalog.shared.cooldown)
                }
                .padding()
            }
            .screenBackground()
            .navigationTitle(day.name)
            .toolbarVisibility(.hidden, for: .tabBar)
            .actionBar {
                let running = data.activeWorkout
                Button {
                    if running?.draft.dayID == dayID { state.workout.isPresented = true } else if running != nil { asksToReplace = true } else { start() }
                } label: { Label(running?.draft.dayID == dayID ? "Training fortsetzen" : "Training starten", systemImage: "play.fill").bigLabel() }
                .buttonStyle(.borderedProminent)
                .confirmationDialog("Es läuft bereits ein Training.", isPresented: $asksToReplace, titleVisibility: .visible) {
                    Button("Neu starten", role: .destructive, action: start)
                } message: { Text("Das laufende Training wird verworfen.") }
            }
            .sheet(item: $muscles) { MuscleSheet(name: $0.id).presentationBackground(Color.screen) }
            .problemAlert("Training nicht gestartet", $problem)
        }
    }

    private struct ExerciseName: Identifiable { let id: String }
    private func start() { problem = state.workout.start(dayID: dayID, today: today) }

    private func row(_ index: Int, _ exercise: ExerciseTemplate, last: SetRecord?, isBlocked: Bool) -> some View {
        let catalog = ExerciseCatalog.shared
        return HStack(spacing: 14) {
            Text("\(index + 1)").font(.display(.headline)).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text(catalog.title(exercise.name)).font(.headline)
                Text("\(exercise.sets ?? 3) × \(exercise.reps ?? "offen")").font(.subheadline).foregroundStyle(.secondary)
                if let last { Text("Letztes Mal \(last.text(bodyweight: exercise.bodyweight ?? false))").font(.footnote).foregroundStyle(.secondary) }
                if isBlocked { Label("Gesperrt", systemImage: "nosign").font(.footnote.weight(.semibold)) }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Menu {
                if catalog.muscles[exercise.name] != nil { Button("Muskelgruppen", systemImage: "figure.arms.open") { muscles = ExerciseName(id: exercise.name) } }
                if let url = catalog.videoURL(for: exercise.name) { Button("Technikvideo auf YouTube", systemImage: "play.rectangle") { openURL(url) } }
            } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(.rect) }
            .accessibilityLabel("Mehr zu \(catalog.title(exercise.name))")
        }
        .padding(14).surface(radius: 18)
    }

    private func checklist(_ title: String, _ items: [String]) -> some View {
        Card {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 8) { ForEach(items, id: \.self) { Text($0.swiss).font(.subheadline) } }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
            } label: { Text(title).font(.headline).foregroundStyle(Color.primary) }
        }
    }
}

/// Alle Phasen. Der Wechsel bleibt eine bewusste Entscheidung.
struct PhaseSheet: View {
    let state: AppState
    let today: Day
    @Environment(\.dismiss) private var dismiss
    @State private var candidate: PhaseID?
    @State private var problem: String?

    var body: some View {
        let data = state.store.data, active = data.program(today: today).phase, history = data.workouts
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(TrainingPlan.phases, id: \.id) { phase in
                        Button { if phase.id != active { candidate = phase.id } } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("\(phase.label) · \(phase.weeks) \(phase.weeks == 1 ? "Woche" : "Wochen")").caps().foregroundStyle(.secondary)
                                    Spacer()
                                    if phase.id == active { Chip("Aktiv", symbol: "checkmark", isAccent: true) }
                                }
                                Text(phase.subtitle).font(.display(.title2))
                                Text("\(phase.guidance) Reserve: \(phase.reserve) Wiederholungen.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                                Text("\(history.count { $0.phaseID == phase.id.rawValue }) Trainings absolviert").font(.footnote).foregroundStyle(.secondary)
                            }
                            .padding().frame(maxWidth: .infinity, alignment: .leading)
                            .surface(radius: 24, border: phase.id == active ? AppTab.strength.color : .line)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
            }
            .screenBackground()
            .navigationTitle("Phase wechseln").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schliessen", role: .close) { dismiss() } } }
            .alert("Phase wechseln?", isPresented: Binding(get: { candidate != nil }, set: { if !$0 { candidate = nil } }), presenting: candidate) { phase in
                Button("Wechseln") {
                    problem = state.change { $0.switchPhase(to: phase, today: today) }
                    if problem == nil { dismiss() }
                }
                Button("Abbrechen", role: .cancel) {}
            } message: { phase in
                Text("\(TrainingPlan.phase(phase).subtitle) beginnt heute. Deine Einträge bleiben erhalten.")
            }
            .problemAlert("Nicht gespeichert", $problem)
        }
        .tint(AppTab.strength.color)
    }
}
