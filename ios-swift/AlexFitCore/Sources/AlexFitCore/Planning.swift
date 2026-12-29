/// Ein Tag im Formular des Wochenplans.
public struct DayPlan: Hashable, Sendable, Identifiable {
    public let day: Day
    /// `rest`, ein Trainingstag oder eine Cardio-Art.
    public var type: String
    public var minutes: Int
    /// Zusätzliche Bike-Ausfahrt, 0 ohne Ausfahrt.
    public var bikeMinutes: Int
    public var bikeIntensity: PlannedSession.Intensity
    public var id: Int { day.number }
    public init(day: Day, type: String, minutes: Int, bikeMinutes: Int = 0, bikeIntensity: PlannedSession.Intensity = .easy) {
        self.day = day; self.type = type; self.minutes = minutes
        self.bikeMinutes = bikeMinutes; self.bikeIntensity = bikeIntensity
    }
}

/// Umfang einer geplanten Woche.
public struct WeekLoad: Hashable, Sendable {
    public let trainingDays: Int
    public let rides: Int
    public let minutes: Int
    /// Beintraining direkt neben einer anstrengenden Bike-Fahrt.
    public let hasLegAndBikeConflict: Bool
    /// Die Zahl der Ausfahrten passt nicht zum Profil.
    public let differsFromProfile: Bool
}

public enum ReserveError: String, Error, Sendable {
    case past = "Ein zukünftiges Datum wählen."
    case occupied = "Dieser Tag ist belegt. Zuerst in der Wochenplanung ändern."
}

public enum PauseReason: String, Sendable { case sick = "krank", holiday = "urlaub" }

extension AppData {
    // MARK: Wochenplan

    /// Die Woche, wie sie das Formular zeigt. Leere Tage folgen dem Standardplan.
    public func weekPlan(of day: Day, today: Day) -> [DayPlan] {
        var schedule = schedule
        schedule.fillWeek(of: day, phase: program(today: today).phase)
        let usual = coach["profile"]?["sessionMinutes"]?.integer.positive ?? 45
        return (0..<7).map { offset in
            let date = day.monday + offset, primary = schedule.primary(on: date), bike = schedule.bike(on: date)
            return DayPlan(day: date, type: primary?.type ?? PlannedSession.rest, minutes: (primary?.minutes).positive ?? usual,
                           bikeMinutes: bike?.minutes ?? 0, bikeIntensity: bike?.intensity ?? .easy)
        }
    }

    /// Ersetzt genau die Wochentage, die das Formular enthält.
    public mutating func saveWeek(_ days: [DayPlan]) {
        guard let first = days.first else { return }
        var schedule = schedule
        schedule.replaceWeek(of: first.day, with: Self.sessions(days))
        store(schedule)
    }

    public func weekLoad(_ days: [DayPlan]) -> WeekLoad {
        let sessions = Self.sessions(days), rides = sessions.count { $0.type == CardioType.cycling.rawValue }
        let wanted = coach["profile"]?["bikePerWeek"]?.integer
        return WeekLoad(
            trainingDays: sessions.count(where: \.isProgramDay), rides: rides, minutes: sessions.reduce(0) { $0 + $1.minutes },
            hasLegAndBikeConflict: days.first.map { Schedule(sessions: sessions).hasLegAndBikeConflict(inWeekOf: $0.day) } ?? false,
            differsFromProfile: wanted.map { $0 != rides } ?? false)
    }

    private static func sessions(_ days: [DayPlan]) -> [PlannedSession] {
        days.flatMap { plan in
            [PlannedSession(date: plan.day, type: plan.type, minutes: plan.type == PlannedSession.rest ? 0 : plan.minutes)]
                + (plan.bikeMinutes > 0 ? [PlannedSession(date: plan.day, slot: .bike, type: CardioType.cycling.rawValue,
                                                          minutes: plan.bikeMinutes, intensity: plan.bikeIntensity)] : [])
        }
    }

    /// Verschiebt eine Einheit oder auch alle folgenden. Liefert die Anzahl.
    @discardableResult
    public mutating func moveTraining(from: Day, to: Day, includingFollowing: Bool, today: Day) throws(MoveError) -> Int {
        var schedule = schedule
        let count = try schedule.move(from: from, to: to, includingFollowing: includingFollowing, today: today,
                                      phase: program(today: today).phase, history: workouts)
        store(schedule)
        let change: JSONValue = ["date": .string(today.iso), "from": .string(from.iso), "to": .string(to.iso), "count": .number(Double(count))]
        coach["scheduleChanges"] = .array((coach["scheduleChanges"]?.array ?? []) + [change])
        return count
    }

    /// Plant an einem freien Tag oder am Cardio-Samstag eine andere Einheit ein.
    public mutating func reserve(_ day: Day, for type: String, today: Day) throws(ReserveError) {
        guard day >= today else { throw .past }
        var schedule = schedule
        let old = schedule.primary(on: day)?.type
        if let old, ![PlannedSession.rest, TrainingPlan.cardioDayID, type].contains(old) { throw .occupied }
        schedule.fillWeek(of: day, phase: program(today: today).phase)
        // Ohne eigenen Eintrag gilt der Standardplan. Auch er darf nicht still überschrieben werden.
        if old == nil, let standard = schedule.primary(on: day)?.type,
           ![PlannedSession.rest, TrainingPlan.cardioDayID, type].contains(standard) { throw .occupied }
        let others = schedule.sessions.filter { $0.date.monday == day.monday && !($0.date == day && $0.slot == .primary) }
        schedule.replaceWeek(of: day, with: others + [PlannedSession(date: day, type: type, minutes: type == PlannedSession.rest ? 0 : 60)])
        store(schedule)
    }

    /// Schreibt den Plan zurück. Unveränderte und unlesbare Einträge bleiben Wort für Wort erhalten.
    private mutating func store(_ schedule: Schedule) {
        var known: [PlannedSession: JSONValue] = [:], unreadable: [JSONValue] = []
        for entry in self[.weekPlans] {
            if let session = PlannedSession(json: entry) { known[session] = entry } else { unreadable.append(entry) }
        }
        self[.weekPlans] = unreadable + schedule.sessions.map { session in
            if let old = known[session] { return old }
            var entry: JSONValue = [
                "id": .string(session.id), "date": .string(session.date.iso), "slot": .string(session.slot.rawValue),
                "type": .string(session.type), "minutes": .number(Double(session.minutes)),
            ]
            entry["intensity"] = session.intensity.map { .string($0.rawValue) }
            return entry
        }
    }

    // MARK: Skips

    public mutating func skip(_ day: Day, today: Day) -> Bool {
        guard consistency(today: today).canSkip(day) else { return false }
        var months = meta["graceSkipsByMonth"]?.object ?? [:]
        months[day.monthKey] = .array((months[day.monthKey]?.array ?? []) + [.string(day.iso)])
        meta["graceSkipsByMonth"] = .object(months)
        return true
    }

    public mutating func undoSkip(_ day: Day) {
        guard var months = meta["graceSkipsByMonth"]?.object, let days = months[day.monthKey]?.array else { return }
        months[day.monthKey] = .array(days.filter { $0.day != day })
        meta["graceSkipsByMonth"] = .object(months)
    }

    // MARK: Krankheit und Ferien

    public var pauseReason: PauseReason? {
        meta["streakPaused"]?.bool == true ? meta["streakPauseReason"]?.string.flatMap(PauseReason.init) ?? .holiday : nil
    }

    /// Friert die Serie ein. Bei Krankheit verlängert sich die Phase um jeden Tag seit `start`.
    /// Die Web-App friert durch einen Fehler immer 0 ein, hier bleibt der echte Stand.
    public mutating func pauseStreak(_ reason: PauseReason, from start: Day, today: Day) {
        let streak = consistency(today: today).streak
        meta["streakPaused"] = true
        meta["streakFrozenAt"] = .number(Double(streak))
        meta["streakPauseReason"] = .string(reason.rawValue)
        if reason == .sick {
            meta["sickStart"] = .string(min(start, today).iso)
            extendPhaseForSickness(today: today)
        }
    }

    public mutating func resumeStreak() {
        meta["streakPaused"] = false
        for key in ["streakFrozenAt", "streakPauseReason", "sickStart"] { meta[key] = nil }
    }

    /// Läuft beim Start und bei jedem Tageswechsel. Jeder Krankheitstag zählt genau einmal.
    public mutating func extendPhaseForSickness(today: Day) {
        guard pauseReason == .sick else { return }
        var program = program(today: today)
        let before = program.sickDays
        program.extendForSickness(from: meta["sickStart"]?.day ?? today, through: today)
        guard program.sickDays != before else { return }
        meta["programEnd"] = .string(program.phaseEnd.iso)
        meta["sickDays"] = .array(program.sickDays.sorted().map { .string($0.iso) })
    }

    // MARK: Phase

    public mutating func switchPhase(to phase: PhaseID, today: Day) {
        var program = program(today: today)
        guard program.phase != phase else { return }
        program.switchPhase(to: phase, today: today)
        meta["activePhase"] = .string(phase.rawValue)
        meta["programStart"] = .string(program.phaseStart.iso)
        meta["programEnd"] = .string(program.phaseEnd.iso)
    }

    // MARK: Beschwerden, Sperren, Hanteln, Erholung

    /// Speichert eine Meldung, sperrt die betroffene Übung und hält die Trainingsuhr an.
    public mutating func logPain(_ report: PainReport, id: String, now: Double) {
        self[.painLog].append([
            "id": .string(id), "date": .string(report.date.iso), "stage": .string((report.stage ?? .before).rawValue),
            "exercise": .string(report.exercise), "score": .number(report.score), "neurological": .bool(report.neurological),
            "note": .string(report.note ?? ""), "createdAt": .string(report.createdAt ?? ""),
        ])
        guard report.isRelevant else { return }
        if !report.exercise.isEmpty { setBlocked(report.exercise, true) }
        if var workout = activeWorkout, workout.runningSince != nil {
            workout.pause(at: now)
            workout.endRest()
            activeWorkout = workout
        }
    }

    public mutating func setBlocked(_ exercise: String, _ isBlocked: Bool) {
        let old = coach["blockedExercises"]?.array ?? []
        guard old.contains(.string(exercise)) != isBlocked else { return }
        coach["blockedExercises"] = .array(isBlocked ? old + [.string(exercise)] : old.filter { $0 != .string(exercise) })
    }

    public mutating func setDumbbells(_ steps: DumbbellSteps) {
        var profile = coach["profile"] ?? [:]
        profile["dumbbellWeights"] = .array(steps.weights.map(JSONValue.number))
        coach["profile"] = profile
    }

    /// Ein Eintrag pro Tag, ein neuer ersetzt den alten.
    public mutating func saveRecovery(_ entry: RecoveryEntry) {
        let json: JSONValue = [
            "date": .string(entry.date.iso), "sleep": .number(Double(entry.sleep)), "energy": .number(Double(entry.energy)),
            "stress": .number(Double(entry.stress)), "note": .string(entry.note ?? ""),
        ]
        let others = self[.recovery].filter { $0["date"]?.day != entry.date }
        let index = others.firstIndex { ($0["date"]?.string ?? "") > entry.date.iso } ?? others.endIndex
        self[.recovery] = others[..<index] + [json] + others[index...]
    }
}
