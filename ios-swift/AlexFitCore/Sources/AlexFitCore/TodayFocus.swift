/// Was der Bildschirm «Heute» zuoberst zeigt. Reihenfolge und Texte wie in der Web-App.
public struct TodayFocus: Hashable, Sendable {
    public enum State: Hashable, Sendable {
        case workoutRunning
        case cardioRunning(finished: Bool)
        case rest
        case done
        case cardioPlanned
        /// Krafttraining, bereit zum Start.
        case ready(dayID: String)
    }
    public let state: State
    public let title: String
    public let detail: String
    /// Trainingstag, falls einer dahintersteht.
    public let day: PlanDay?
}

/// Ein Tag in der Wochenleiste.
public struct WeekDayStatus: Hashable, Sendable, Identifiable {
    public enum State: Sendable { case done, skipped, missed, planned, rest }
    public let day: Day
    /// `rest`, ein Trainingstag oder eine Cardio-Art.
    public let type: String
    public let title: String
    public let state: State
    public var id: Int { day.number }
}

extension CardioType {
    public var title: String {
        switch self {
        case .walking: "Gehen"
        case .jogging: "Joggen"
        case .cycling: "Radfahren"
        case .rowing: "Rudern"
        case .hiit: "HIIT"
        }
    }
}

extension AppData {
    /// Alles, was die Regeln für ein Training brauchen.
    public func workoutContext(today: Day) -> WorkoutDraft.Context {
        WorkoutDraft.Context(phase: program(today: today).phase, history: workouts, blocked: blockedExercises,
                             isOnHold: Safety.isTrainingOnHold(reports: painReports))
    }

    public func consistency(today: Day) -> Consistency {
        Consistency(
            today: today, phase: program(today: today).phase, schedule: schedule, history: workouts, cardio: cardio,
            skippedDays: skippedDays,
            frozenStreak: meta["streakPaused"]?.bool == true ? meta["streakFrozenAt"]?.integer ?? 0 : nil)
    }

    /// Eigener Standardplan für einen Trainingstag, falls einer hinterlegt ist.
    public func customPlan(for dayID: String) -> [ExerciseTemplate]? {
        guard let id = meta["templateSchedule"]?[dayID]?.string,
              let template = self[.templates].first(where: { $0["id"]?.string == id }) else { return nil }
        return template["exercises"]?.array?.compactMap(ExerciseTemplate.init(json:))
    }

    public func todayFocus(on today: Day) -> TodayFocus {
        let phase = program(today: today).phase, plan = TrainingPlan.phase(phase)
        if let workout = activeWorkout {
            let blocked = blockedExercises
            let sets = workout.draft.exercises.filter { !blocked.contains($0.definition.name) }.flatMap(\.sets)
            return TodayFocus(state: .workoutRunning, title: workout.draft.name,
                              detail: "\(sets.count(where: \.isDone)) von \(sets.count) Sätzen erledigt", day: plan.day(workout.draft.dayID))
        }
        if let cardio = activeCardio {
            let finished = cardio.status == .finished
            return TodayFocus(state: .cardioRunning(finished: finished), title: cardio.type.title,
                              detail: finished ? "Einheit beendet" : "Aktive Cardioeinheit", day: nil)
        }
        let schedule = schedule, planned = schedule.activity(on: today, phase: phase), bike = schedule.bike(on: today)
        let type = if let bike, isDone(planned, on: today), !isDone(bike.type, on: today) { bike.type } else { planned }
        let day = plan.day(type)
        guard let title = day?.name ?? CardioType(rawValue: type)?.title else {
            return TodayFocus(state: .rest, title: "Ruhetag", detail: "Heute ist Erholung eingeplant.", day: nil)
        }
        if isDone(type, on: today) {
            return TodayFocus(state: .done, title: title, detail: "Training heute abgeschlossen", day: day)
        }
        guard let day, !day.isFlexibleCardio else {
            return TodayFocus(state: .cardioPlanned, title: title, detail: "Cardio eingeplant", day: day)
        }
        var detail = "\((customPlan(for: day.id) ?? day.exercises).count) Übungen"
        if let bike, !isDone(bike.type, on: today) { detail += " · zusätzlich Bike" }
        return TodayFocus(state: .ready(dayID: day.id), title: title, detail: detail, day: day)
    }

    private func isDone(_ type: String, on day: Day) -> Bool {
        workouts.contains { $0.date == day && $0.dayID == type && $0.isCompleted }
            || cardio.contains { $0.date == day && ($0.type.rawValue == type || type == TrainingPlan.cardioDayID) }
    }

    /// Montag bis Sonntag der laufenden Woche.
    public func weekOverview(today: Day) -> [WeekDayStatus] {
        let phase = program(today: today).phase, schedule = schedule, skipped = skippedDays
        let trained = Set(workouts.filter(\.isCompleted).map(\.date)).union(cardio.map(\.date))
        return (0..<7).map { offset in
            let day = today.monday + offset, type = schedule.activity(on: day, phase: phase)
            let state: WeekDayStatus.State =
                if trained.contains(day) { .done } else if skipped.contains(day) { .skipped }
                else if type == PlannedSession.rest { .rest } else { day < today ? .missed : .planned }
            return WeekDayStatus(day: day, type: type, phase: phase, state: state)
        }
    }

    /// Hinweis, wenn eine Sicherung fällig ist.
    public func backupReminder(today: Day) -> String? {
        guard let last = meta["lastBackup"]?.day else {
            let kinds: [RecordKind] = [.history, .weights, .cardio, .recovery, .photos]
            return kinds.reduce(0) { $0 + self[$1].count } < 10 ? nil : "Noch keine Sicherung"
        }
        let days = last.days(to: today)
        return days >= 30 ? "Letzte Sicherung vor \(days) Tagen" : nil
    }
}

extension AppData {
    /// Der nächste geplante Tag nach heute, längstens zwei Wochen voraus.
    public func nextTraining(after today: Day) -> WeekDayStatus? {
        let phase = program(today: today).phase, schedule = schedule
        return (1...14).lazy.map { today + $0 }.compactMap { day in
            let type = schedule.activity(on: day, phase: phase)
            return type == PlannedSession.rest ? nil : WeekDayStatus(day: day, type: type, phase: phase, state: .planned)
        }.first
    }
}

extension WeekDayStatus {
    init(day: Day, type: String, phase: PhaseID, state: State) {
        self.init(day: day, type: type, title: TrainingPlan.title(type, in: phase), state: state)
    }
}

extension TrainingPlan {
    /// Anzeigename für `rest`, einen Trainingstag oder eine Cardio-Art.
    public static func title(_ type: String, in phase: PhaseID) -> String {
        Self.phase(phase).day(type)?.name ?? CardioType(rawValue: type)?.title ?? "Ruhetag"
    }
}
