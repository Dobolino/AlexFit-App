/// Aktive Phase und ihre Laufzeit.
public struct ProgramState: Hashable, Codable, Sendable {
    public var phase: PhaseID
    public var phaseStart: Day
    public var phaseEnd: Day
    /// Beginn des 12-Wochen-Zyklus. Ältere Einheiten geben kein Startgewicht vor.
    public var cycleStart: Day
    /// Krankheitstage, um die die Phase verlängert wurde.
    public var sickDays: Set<Day>

    public init(phase: PhaseID, phaseStart: Day, phaseEnd: Day, cycleStart: Day, sickDays: Set<Day> = []) {
        self.phase = phase; self.phaseStart = phaseStart; self.phaseEnd = phaseEnd
        self.cycleStart = cycleStart; self.sickDays = sickDays
    }

    /// Neustart: Phase 1 beginnt an diesem Tag.
    public init(startingOn day: Day) {
        self.init(phase: .p1, phaseStart: day, phaseEnd: day + TrainingPlan.phase(.p1).weeks * 7, cycleStart: day)
    }

    /// Die nächste Phase, sobald die geplante Zeit um ist. Nur ein Hinweis, kein automatischer Wechsel.
    public func suggestedPhase(today: Day) -> PhaseID? { today >= phaseEnd ? phase.next : nil }

    public mutating func switchPhase(to new: PhaseID, today: Day) {
        guard new != phase else { return }
        phase = new
        phaseStart = today
        phaseEnd = today + TrainingPlan.phase(new).weeks * 7
    }

    /// Verlängert die Phase um jeden Krankheitstag genau einmal.
    public mutating func extendForSickness(from start: Day, through today: Day) {
        guard start <= today else { return }
        for number in start.number...today.number where sickDays.insert(Day(number: number)).inserted {
            phaseEnd = phaseEnd + 1
        }
    }
}
