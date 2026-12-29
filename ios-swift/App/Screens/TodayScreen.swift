import AlexFitCore
import SwiftUI

struct TodayScreen: View {
    let state: AppState
    let today: Day
    @Binding var tab: AppTab
    @State private var sheet: TodaySheet?
    @State private var selected: Day?
    @State private var problem: String?
    @State private var skipping: Day?
    @State private var showsWeekPlan = false
    @State private var showsPain = false

    private var data: AppData { state.store.data }

    var body: some View {
        let week = data.weekOverview(today: today)
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if let reason = data.pauseReason { PauseCard(reason: reason, sickDays: data.program(today: today).sickDays.count) { change { $0.resumeStreak() } } }
                    HealthQuestions()
                    goals
                    WeekStrip(week: week, today: today, selected: $selected)
                    if let entry = week.first(where: { $0.day == selected ?? today }), entry.day != today || entry.state == .skipped { dayCard(entry) }
                    FocusCard(focus: data.todayFocus(on: today), today: today, isOnHold: Safety.isTrainingOnHold(reports: data.painReports),
                              lowRecovery: data.recovery.last { $0.date == today }?.isLow == true, hint: hint, action: perform,
                              skip: data.consistency(today: today).canSkip(today) && data.activeWorkout == nil ? { skipping = today } : nil)
                    if state.health.isOn(.daily) { HealthDayCard(day: state.health.today) }
                    more
                }
                .padding(.horizontal)
                .padding(.bottom)
            }
            .screenBackground()
            .navigationTitle("Bereit für heute?")
            .navigationSubtitle(today.text(.dateTime.weekday(.wide).day().month(.wide)))
            .toolbar {
                Menu("Mehr", systemImage: "ellipsis") {
                    if data.pauseReason == nil {
                        Button("Krank melden", systemImage: "cross.case") { sheet = .sick }
                        Button("Ferien: Serie pausieren", systemImage: "beach.umbrella") { change { $0.pauseStreak(.holiday, from: today, today: today) } }
                    }
                    Button("Mitteilungen", systemImage: "bell") { sheet = .signals }
                    Button("Apple Health", systemImage: "heart") { sheet = .health }
                    Button("Daten und Sicherung", systemImage: "externaldrive") { sheet = .data }
                }
            }
            .navigationDestination(isPresented: $showsWeekPlan) { WeekPlanScreen(state: state, today: today) }
            .navigationDestination(isPresented: $showsPain) { PainScreen(state: state, today: today) }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .data:
                NavigationStack {
                    DataScreen(center: state.backups)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig", role: .confirm) { self.sheet = nil } } }
                }
            case .signals:
                NavigationStack {
                    SignalsScreen(signals: state.signals)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig", role: .confirm) { self.sheet = nil } } }
                }
            case .health:
                NavigationStack {
                    HealthScreen(state: state)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig", role: .confirm) { self.sheet = nil } } }
                }
                .environment(state.health)
            case .sick: SickSheet(state: state, today: today)
            case .recovery: RecoverySheet(state: state, today: today)
            }
        }
        .problemAlert("Das ging nicht", $problem)
        .alert("Geplantes Training überspringen?", isPresented: Binding(get: { skipping != nil }, set: { if !$0 { skipping = nil } }), presenting: skipping) { day in
            Button("Überspringen") { change { _ = $0.skip(day, today: today) } }
            Button("Abbrechen", role: .cancel) {}
        } message: { day in
            Text("Deine Serie bleibt erhalten. Danach noch \(data.consistency(today: today).remainingSkips(inMonthOf: day) - 1) von \(Consistency.skipsPerMonth) Skips diesen Monat.")
        }
    }

    private func change(_ edit: (inout AppData) throws -> Void) { problem = state.change(edit) }

    // MARK: Serie und Wochenziel

    private var goals: some View {
        let consistency = data.consistency(today: today)
        let goal = Consistency.weeklyGoal(data.meta["weekGoal"]?.integer), done = consistency.sessionsThisWeek, streak = consistency.streak
        return AdaptiveStack {
            Card {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Serie", systemImage: consistency.frozenStreak == nil ? "flame" : "pause.circle").caps().foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(streak)").font(.system(size: 44, weight: .black).width(.condensed)).foregroundStyle(Color.flame)
                        Text(streak == 1 ? "Tag" : "Tage").font(.headline)
                    }
                    Text(consistency.frozenStreak == nil ? "Ruhetage zählen nicht als verpasst." : "Pausiert, der Stand bleibt.").font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .accessibilityElement(children: .combine)
            Card {
                HStack(spacing: 14) {
                    ZStack {
                        Circle().stroke(Color.line, lineWidth: 8)
                        Circle().trim(from: 0, to: Double(min(done, goal)) / Double(goal)).stroke(.tint, style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(.degrees(-90))
                        Text("\(done)/\(goal)").font(.display(.title3)).minimumScaleFactor(0.6).padding(10)
                    }
                    .frame(width: 72, height: 72)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Woche").caps().foregroundStyle(.secondary)
                        Text(done >= goal ? "Ziel erreicht" : "Noch \(goal - done) bis zum Ziel").font(.subheadline.weight(.semibold))
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .accessibilityElement()
            .accessibilityLabel("Wochenziel, \(done) von \(goal) Einheiten")
        }
    }

    // MARK: Gewählter Tag

    private func dayCard(_ entry: WeekDayStatus) -> some View {
        let day = TrainingPlan.phase(data.program(today: today).phase).day(entry.type)
        return Card {
            DayRow(caption: entry.day.text(.dateTime.weekday(.wide).day().month(.wide)), title: entry.title,
                   detail: day.map { $0.isFlexibleCardio ? "Cardio" : "\((data.customPlan(for: $0.id) ?? $0.exercises).count) Übungen · \($0.duration)" } ?? "",
                   color: day.map { Color(hex: $0.color) } ?? AppTab.cardio.color) {
                switch entry.state {
                case .done: Chip("Erledigt", symbol: "checkmark")
                case .skipped: Button("Zurücknehmen") { change { $0.undoSkip(entry.day) } }
                case .missed where data.consistency(today: today).canSkip(entry.day): Button("Überspringen") { skipping = entry.day }
                case .missed: Chip("Nicht erledigt")
                case .planned: Button("Planen") { showsWeekPlan = true }
                case .rest: Chip("Frei")
                }
            }
            .buttonStyle(.bordered)
        }
    }

    // MARK: Weitere Angaben

    private var more: some View {
        let recovery = data.recovery.last { $0.date == today }, program = data.program(today: today), phase = TrainingPlan.phase(program.phase)
        let week = min(phase.weeks, max(1, program.phaseStart.days(to: today) / 7 + 1))
        return Card {
            VStack(spacing: 0) {
                Button { sheet = .recovery } label: {
                    LinkRow(title: recovery.map { "Erholung heute: \($0.score.formatted()) von 5" } ?? "Erholung eintragen",
                            detail: recovery.map { "Schlaf \($0.sleep) · Energie \($0.energy) · Stress \($0.stress)" } ?? "Schlaf, Energie und Stress", symbol: "bed.double")
                }
                Divider()
                Button { showsPain = true } label: { LinkRow(title: "Nacken & Beschwerden", detail: "Melden und Verlauf ansehen", symbol: "cross.case") }
                Divider()
                Button { tab = .strength } label: {
                    LinkRow(title: "\(phase.label) · \(phase.subtitle)",
                            detail: program.suggestedPhase(today: today).map { "Zeit ist um. Als Nächstes: \(TrainingPlan.phase($0).subtitle)" } ?? "Woche \(week) von \(phase.weeks)", symbol: "calendar")
                }
                if let reminder = data.backupReminder(today: today) {
                    Divider()
                    Button { sheet = .data } label: { LinkRow(title: reminder, detail: "Jetzt sichern", symbol: "externaldrive.badge.timemachine", color: .flame) }
                }
            }
            .buttonStyle(.plain)
        }
    }

    /// Letzter Stand der ersten Übung, damit du weisst, womit es losgeht.
    private var hint: String? {
        guard case .ready(let dayID) = data.todayFocus(on: today).state else { return nil }
        let phase = data.program(today: today).phase, history = data.workouts
        guard let first = (data.customPlan(for: dayID) ?? TrainingPlan.phase(phase).day(dayID)?.exercises)?.first,
              let last = WorkoutDraft.previousSet(first.name, index: 0, history: history) else { return nil }
        let definition = ExerciseDefinition(first)
        let advice = Progression.advice(for: definition, history: history, steps: data.dumbbells, isBlocked: data.blockedExercises.contains(first.name),
                                        hasPain: Safety.hasPain(first.name, reports: data.painReports, today: today))
        let next = advice.action == .increase ? advice.suggestedKg.map { " Vorschlag heute: \($0.kg)." } : nil
        return "Letztes Mal \(ExerciseCatalog.shared.title(first.name)): \(last.text(bodyweight: definition.bodyweight)).\(next ?? first.reps.map { " Ziel \($0)." } ?? "")"
    }

    private func perform(_ focus: TodayFocus) {
        switch focus.state {
        case .ready(let dayID): problem = state.workout.start(dayID: dayID, today: today)
        case .workoutRunning: state.workout.isPresented = true
        case .cardioRunning, .cardioPlanned: tab = .cardio
        case .done: tab = .progress
        case .rest: showsWeekPlan = true
        }
    }
}

private enum TodaySheet: String, Identifiable {
    case data, health, signals, sick, recovery
    var id: String { rawValue }
}

private struct PauseCard: View {
    let reason: PauseReason
    let sickDays: Int
    let end: () -> Void
    var body: some View {
        Card {
            AdaptiveStack {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(reason == .sick ? "Genesung aktiv" : "Ferien").font(.display(.title3))
                        Text(reason == .sick ? "Serie eingefroren · Phase +\(sickDays) \(sickDays == 1 ? "Tag" : "Tage")" : "Serie eingefroren").font(.subheadline).foregroundStyle(.secondary)
                    }
                } icon: { Image(systemName: reason == .sick ? "cross.case.fill" : "beach.umbrella.fill").foregroundStyle(Color.flame) }
                Spacer(minLength: 0)
                Button(reason == .sick ? "Wieder fit" : "Beenden", action: end).buttonStyle(.bordered).tint(.flame)
            }
        }
    }
}

private struct FocusCard: View {
    let focus: TodayFocus
    let today: Day
    let isOnHold: Bool
    let lowRecovery: Bool
    let hint: String?
    let action: (TodayFocus) -> Void
    let skip: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var size

    private var button: (title: String, symbol: String) {
        switch focus.state {
        case .ready: ("Training starten", "play.fill")
        case .workoutRunning: ("Training fortsetzen", "play.fill")
        case .cardioRunning(let finished): (finished ? "Zur Auswertung" : "Zur Cardioeinheit", "figure.run")
        case .cardioPlanned: ("Cardio öffnen", "figure.run")
        case .rest: ("Wochenplan ansehen", "calendar")
        case .done: ("Zum Fortschritt", "chart.line.uptrend.xyaxis")
        }
    }
    private var symbol: String {
        switch focus.state {
        case .rest: "moon.zzz"
        case .done: "checkmark.circle.fill"
        default: "figure.run"
        }
    }
    private var isBlocked: Bool { if case .ready = focus.state { isOnHold } else { false } }
    private var strengthDay: PlanDay? { focus.day.flatMap { $0.isFlexibleCardio ? nil : $0 } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Heute · \(today.text(.dateTime.weekday(.wide)))").caps().foregroundStyle(.tint)
                    Text(focus.title.swiss).font(.display(.largeTitle))
                    Text(details).font(.subheadline).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                if let strengthDay, let anatomy = Anatomy.shared {
                    if !size.isAccessibilitySize {
                        BodyFigures(anatomy: anatomy, primary: PlanDay.muscles(of: strengthDay.exercises.map(\.name)), height: 104, showsTitles: false).frame(width: 96)
                    }
                } else {
                    Image(systemName: symbol).font(.largeTitle).foregroundStyle(focus.state == .done ? AnyShapeStyle(Color.done) : AnyShapeStyle(.tint)).accessibilityHidden(true)
                }
            }
            if let strengthDay {
                FlowLayout { ForEach(strengthDay.muscles, id: \.self) { Chip($0.swiss, isAccent: true) } }.accessibilityElement(children: .combine)
            }
            if let hint { note(hint, "trophy", .gold) }
            if lowRecovery { note("Erholung heute niedrig. Prüfe den geplanten Umfang vor dem Start.", "battery.25percent", .flame) }
            if isBlocked { note("Training pausiert: gemeldete neurologische Symptome medizinisch abklären.", "exclamationmark.triangle.fill", .flame) }
            Button { action(focus) } label: { Label(button.title, systemImage: button.symbol).bigLabel() }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.roundedRectangle(radius: 18))
                .disabled(isBlocked)
            if let skip { Button("Heute überspringen", action: skip).font(.subheadline).frame(maxWidth: .infinity, minHeight: 32) }
        }
        .padding()
        .padding(.top, 4)
        .background(Color.card)
        .overlay(alignment: .top) { Rectangle().fill(.tint).frame(height: 5).accessibilityHidden(true) }
        .clipShape(.rect(cornerRadius: 24))
        .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(.tint.opacity(0.45)) }
    }

    private func note(_ text: String, _ symbol: String, _ color: Color) -> some View {
        Label { Text(text).font(.subheadline) } icon: { Image(systemName: symbol).foregroundStyle(color) }
            .frame(maxWidth: .infinity, alignment: .leading).padding(12).background(Color.inset, in: .rect(cornerRadius: 14))
    }

    private var details: String {
        guard case .ready = focus.state, let duration = focus.day?.duration else { return focus.detail }
        return "\(focus.detail) · \(duration)"
    }
}

/// Die Woche zum Antippen. Ein Tag zeigt darunter seine Einheit.
private struct WeekStrip: View {
    let week: [WeekDayStatus]
    let today: Day
    @Binding var selected: Day?

    var body: some View {
        HStack(spacing: 2) {
            ForEach(week) { entry in
                let isSelected = entry.day == (selected ?? today)
                Button { selected = entry.day == today || selected == entry.day ? nil : entry.day } label: {
                    VStack(spacing: 8) {
                        Text(entry.day.text(.dateTime.weekday(.short)).replacing(".", with: "")).caps()
                            .foregroundStyle(entry.day == today ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        mark(entry).frame(width: 32, height: 32)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background { if isSelected { RoundedRectangle(cornerRadius: 14).fill(Color.card).strokeBorder(Color.line) } }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityElement()
                .accessibilityLabel("\(entry.day.text(.dateTime.weekday(.wide))), \(entry.title), \(text(entry.state))")
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    @ViewBuilder private func mark(_ entry: WeekDayStatus) -> some View {
        switch entry.state {
        case .done:
            Circle().fill(Color.done).overlay { Image(systemName: "checkmark").font(.footnote.weight(.heavy)).foregroundStyle(Color.card) }
        case .skipped:
            Circle().fill(Color.inset).overlay { Image(systemName: "forward.fill").font(.caption2).foregroundStyle(.secondary) }
        case .missed:
            Circle().strokeBorder(Color.line, lineWidth: 2).overlay { Image(systemName: "minus").font(.footnote.weight(.bold)).foregroundStyle(.secondary) }
        case .planned where entry.day == today: Circle().strokeBorder(.tint, lineWidth: 3)
        case .planned: Circle().strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
        case .rest:
            Circle().fill(Color.line.opacity(0.7)).overlay { Image(systemName: "moon.fill").font(.caption2).foregroundStyle(.secondary) }
        }
    }
    private func text(_ state: WeekDayStatus.State) -> String {
        switch state {
        case .done: "erledigt"
        case .skipped: "übersprungen"
        case .missed: "nicht erledigt"
        case .planned: "geplant"
        case .rest: "frei"
        }
    }
}
