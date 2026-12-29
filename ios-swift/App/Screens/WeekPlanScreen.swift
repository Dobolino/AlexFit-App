import AlexFitCore
import SwiftUI

/// Eine Woche planen. Jede Änderung wird sofort gespeichert.
struct WeekPlanScreen: View {
    let state: AppState
    let today: Day
    @State private var offset = 0
    @State private var sheet: PlanSheet?
    @State private var problem: String?

    private var data: AppData { state.store.data }
    private var monday: Day { today.monday + offset * 7 }

    var body: some View {
        let days = data.weekPlan(of: monday, today: today), load = data.weekLoad(days), phase = data.program(today: today).phase
        ScrollView {
            VStack(spacing: 12) {
                HStack {
                    Button("Vorwoche", systemImage: "chevron.left") { offset -= 1 }
                    Spacer()
                    VStack(spacing: 2) {
                        Text(offset == 0 ? "Diese Woche" : offset == 1 ? "Nächste Woche" : offset == -1 ? "Letzte Woche" : "Woche").font(.display(.title3))
                        Text("\(monday.text(.dateTime.day().month(.abbreviated))) – \((monday + 6).text(.dateTime.day().month(.abbreviated)))").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    Spacer()
                    Button("Folgewoche", systemImage: "chevron.right") { offset += 1 }
                }
                .labelStyle(.iconOnly).buttonStyle(.bordered).buttonBorderShape(.circle).controlSize(.large)
                ForEach(days) { plan in
                    Button { sheet = .day(plan) } label: { Card { row(plan, phase) } }.buttonStyle(.plain)
                }
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Wochenbelastung").caps().foregroundStyle(.secondary)
                        Text("\(load.trainingDays) \(load.trainingDays == 1 ? "Trainingstag" : "Trainingstage") · \(load.rides) \(load.rides == 1 ? "Ausfahrt" : "Ausfahrten") · \(load.minutes) geplante Minuten").font(.subheadline.weight(.semibold))
                        if load.hasLegAndBikeConflict {
                            Label("Beine und eine anstrengende Bike-Fahrt liegen direkt beieinander. Erholung prüfen oder eine Einheit verschieben.", systemImage: "exclamationmark.triangle").font(.subheadline)
                        }
                        if load.differsFromProfile {
                            Label("Der geplante Bike-Umfang weicht vom Profil ab.", systemImage: "bicycle").font(.subheadline)
                        }
                    }
                }
                Text("Verschieben verändert keine bereits gespeicherten Trainings. Erholung zählt als geplanter Tag.").font(.footnote).foregroundStyle(.secondary)
            }
            .padding()
        }
        .screenBackground()
        .navigationTitle("Wochenplan")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu("Mehr", systemImage: "ellipsis") {
                Button("Training verschieben", systemImage: "arrow.right.to.line") { sheet = .move }
                Button("Samstag als Reserve", systemImage: "calendar.badge.plus") { sheet = .reserve }
                if offset != 0 { Button("Zu dieser Woche", systemImage: "calendar") { offset = 0 } }
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .day(let plan):
                DayPlanSheet(plan: plan, phase: phase) { edited in
                    state.change { data in data.saveWeek(data.weekPlan(of: edited.day, today: today).map { $0.day == edited.day ? edited : $0 }) }
                }
            case .move: MoveSheet(state: state, today: today) { offset = today.monday.days(to: $0.monday) / 7 }
            case .reserve: ReserveSheet(state: state, today: today) { offset = today.monday.days(to: $0.monday) / 7 }
            }
        }
        .problemAlert("Nicht gespeichert", $problem)
    }

    private func row(_ plan: DayPlan, _ phase: PhaseID) -> some View {
        let day = TrainingPlan.phase(phase).day(plan.type), isRest = plan.type == PlannedSession.rest
        let bike = plan.bikeMinutes > 0 ? "zusätzlich Bike \(plan.bikeMinutes) Min., \(plan.bikeIntensity.title.lowercased())" : nil
        return DayRow(caption: plan.day.text(.dateTime.weekday(.wide).day().month(.abbreviated)), title: PlannedSession.title(plan.type, in: phase),
                      detail: [isRest ? nil : "\(plan.minutes) Min.", bike].compactMap { $0 }.joined(separator: " · "),
                      color: isRest ? .line : day.map { Color(hex: $0.color) } ?? AppTab.cardio.color) {
            if plan.day == today { Chip("Heute", isAccent: true) }
            Image(systemName: "pencil").foregroundStyle(.tertiary).accessibilityHidden(true)
        }
        .accessibilityHint("Ändern")
    }
}

private enum PlanSheet: Identifiable, Hashable {
    case day(DayPlan), move, reserve
    var id: Self { self }
}

extension PlannedSession {
    static func title(_ type: String, in phase: PhaseID) -> String { type == rest ? "Erholung" : TrainingPlan.title(type, in: phase) }
}
extension PlannedSession.Intensity {
    var title: String {
        switch self {
        case .easy: "Locker"
        case .moderate: "Mittel"
        case .hard: "Anstrengend"
        }
    }
}

private struct DayPlanSheet: View {
    @State var plan: DayPlan
    let phase: PhaseID
    /// Speichert und liefert den Grund, falls es nicht ging.
    let save: (DayPlan) -> String?
    @Environment(\.dismiss) private var dismiss
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            ThemedForm {
                Section {
                    Picker("Training", selection: $plan.type) {
                        ForEach([PlannedSession.rest] + TrainingPlan.phase(phase).days.map(\.id) + ["cycling", "walking", "jogging", "rowing"], id: \.self) {
                            Text(PlannedSession.title($0, in: phase)).tag($0)
                        }
                        // Ein unbekannter Eintrag bleibt wählbar, statt still ersetzt zu werden.
                        if plan.type == CardioType.hiit.rawValue { Text("HIIT").tag(plan.type) }
                    }
                    if plan.type != PlannedSession.rest {
                        Stepper("\(plan.minutes) Minuten", value: $plan.minutes, in: 5...360, step: 5)
                    }
                }
                Section("Zusätzliche Bike-Ausfahrt") {
                    Stepper(plan.bikeMinutes == 0 ? "Keine" : "\(plan.bikeMinutes) Minuten", value: $plan.bikeMinutes, in: 0...720, step: 15)
                    if plan.bikeMinutes > 0 {
                        Picker("Intensität", selection: $plan.bikeIntensity) {
                            ForEach(PlannedSession.Intensity.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                }
            }
            .screenBackground()
            .navigationTitle(plan.day.short).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern", role: .confirm) {
                        problem = save(plan)
                        if problem == nil { dismiss() }
                    }
                }
            }
            .problemAlert("Nicht gespeichert", $problem)
        }
        .presentationDetents([.medium, .large])
    }
}

private struct MoveSheet: View {
    let state: AppState
    let today: Day
    let moved: (Day) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var from = Date.now
    @State private var to = Date.now.addingTimeInterval(86400)
    @State private var includesFollowing = true
    @State private var problem: String?

    var body: some View {
        let data = state.store.data, phase = data.program(today: today).phase
        NavigationStack {
            ThemedForm {
                Section {
                    DatePicker("Von", selection: $from, in: today.noon..., displayedComponents: .date)
                    LabeledContent("Geplant", value: PlannedSession.title(data.schedule.activity(on: Day(from), phase: phase), in: phase))
                    DatePicker("Auf", selection: $to, in: (Day(from) + 1).noon..., displayedComponents: .date)
                }
                Section {
                    Picker("Umfang", selection: $includesFollowing) {
                        Text("Nur diese Einheit").tag(false)
                        Text("Diese und folgende Einheiten").tag(true)
                    }
                    .pickerStyle(.inline).labelsHidden()
                } footer: {
                    Text("Nur zukünftige, noch nicht absolvierte Einheiten. Zusätzliche Bike-Einträge bleiben stehen, belegte Tage werden nicht überschrieben. «Folgende» umfasst bereits geplante Krafttrainings und den Cardiotag.")
                }
            }
            .screenBackground()
            .onChange(of: from) { if Day(to) <= Day(from) { to = (Day(from) + 1).noon } }
            .navigationTitle("Training verschieben").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern", role: .confirm) {
                        problem = state.change { try $0.moveTraining(from: Day(from), to: Day(to), includingFollowing: includesFollowing, today: today) }
                        if problem == nil { moved(Day(to)); dismiss() }
                    }
                }
            }
            .problemAlert("Nicht verschoben", $problem)
        }
    }
}

private struct ReserveSheet: View {
    let state: AppState
    let today: Day
    let saved: (Day) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    @State private var type = TrainingPlan.cardioDayID
    @State private var problem: String?

    init(state: AppState, today: Day, saved: @escaping (Day) -> Void) {
        self.state = state; self.today = today; self.saved = saved
        let saturday = today.monday + 5
        _date = State(initialValue: (saturday < today ? saturday + 7 : saturday).noon)
    }

    var body: some View {
        let phase = state.store.data.program(today: today).phase
        NavigationStack {
            ThemedForm {
                Section {
                    DatePicker("Datum", selection: $date, in: today.noon..., displayedComponents: .date)
                    Picker("Einheit", selection: $type) {
                        ForEach([PlannedSession.rest] + TrainingPlan.phase(phase).days.map(\.id), id: \.self) { Text(PlannedSession.title($0, in: phase)).tag($0) }
                    }
                } footer: {
                    Text("Samstag ist kein Pflicht-Zusatztag. Wähle ein noch nicht erledigtes Training zum Nachholen oder plane bewusst Cardio oder Erholung. Bei vier absolvierten Krafttagen ist keine weitere volle Krafteinheit nötig.")
                }
            }
            .screenBackground()
            .navigationTitle("Flexible Reserve").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Einplanen", role: .confirm) {
                        problem = state.change { try $0.reserve(Day(date), for: type, today: today) }
                        if problem == nil { saved(Day(date)); dismiss() }
                    }
                }
            }
            .problemAlert("Nicht eingeplant", $problem)
        }
        .presentationDetents([.medium, .large])
    }
}
