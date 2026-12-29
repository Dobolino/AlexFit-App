/// Wochenziel, Planserie und Skips.
public struct Consistency: Sendable {
    public static let skipsPerMonth = 2

    public var today: Day
    public var phase: PhaseID
    public var schedule: Schedule
    public var history: [WorkoutRecord]
    public var cardio: [CardioRecord]
    /// Übersprungene Tage. Sie schützen die Serie.
    public var skippedDays: Set<Day>
    /// Eingefrorene Serie bei Krankheit oder Ferien.
    public var frozenStreak: Int?

    public init(
        today: Day, phase: PhaseID, schedule: Schedule = Schedule(), history: [WorkoutRecord] = [],
        cardio: [CardioRecord] = [], skippedDays: Set<Day> = [], frozenStreak: Int? = nil
    ) {
        self.today = today; self.phase = phase; self.schedule = schedule; self.history = history
        self.cardio = cardio; self.skippedDays = skippedDays; self.frozenStreak = frozenStreak
    }

    private var trainedDays: Set<Day> { Set(history.filter(\.isCompleted).map(\.date)).union(cardio.map(\.date)) }

    /// Trainingstage in Folge. Ruhetage und Skips unterbrechen die Serie nicht.
    public var streak: Int {
        let trained = trainedDays
        guard let oldest = trained.min() else { return 0 }
        if let frozenStreak { return frozenStreak }
        func isProtected(_ day: Day) -> Bool {
            skippedDays.contains(day) || schedule.activity(on: day, phase: phase) == PlannedSession.rest
        }
        // Ein heute noch offenes Training zählt nicht als verpasst.
        var day = trained.contains(today) || isProtected(today) ? today : today + -1
        var count = 0
        while day >= oldest {
            if trained.contains(day) { count += 1 } else if !isProtected(day) { break }
            day = day + -1
        }
        return count
    }

    /// Abgeschlossene Einheiten seit Montag, Kraft und Cardio zusammen.
    public var sessionsThisWeek: Int {
        let week = today.monday...today
        return history.count { $0.isCompleted && week.contains($0.date) } + cardio.count { week.contains($0.date) }
    }

    public static func weeklyGoal(_ goal: Int?) -> Int {
        guard let goal, goal != 0 else { return 4 }
        return max(1, min(7, goal))
    }

    public func remainingSkips(inMonthOf day: Day) -> Int {
        max(0, Self.skipsPerMonth - skippedDays.count { $0.monthKey == day.monthKey })
    }

    /// Wie in der Web-App entscheidet der Wochentag im Plan der laufenden Woche, auch für frühere Tage.
    public func canSkip(_ day: Day) -> Bool {
        let sameWeekday = today.monday + (day.weekday + 6) % 7
        let planned = TrainingPlan.phase(phase).day(schedule.activity(on: sameWeekday, phase: phase)) != nil
        return day <= today && planned && !trainedDays.contains(day) && !skippedDays.contains(day)
            && remainingSkips(inMonthOf: day) > 0
    }
}
