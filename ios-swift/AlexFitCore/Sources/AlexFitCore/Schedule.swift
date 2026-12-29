/// Ein Eintrag im Wochenplan.
public struct PlannedSession: Hashable, Codable, Sendable {
    public enum Slot: String, Codable, Sendable {
        case primary
        /// Zusätzliche Bike-Ausfahrt. Sie bleibt beim Verschieben stehen.
        case bike
    }
    public enum Intensity: String, Codable, CaseIterable, Sendable { case easy, moderate, hard }

    public static let rest = "rest"
    public var id: String
    public var date: Day
    public var slot: Slot
    /// `rest`, ein Trainingstag wie `d1` oder eine Cardio-Art.
    public var type: String
    public var minutes: Int
    public var intensity: Intensity?

    public init(id: String? = nil, date: Day, slot: Slot = .primary, type: String, minutes: Int, intensity: Intensity? = nil) {
        self.id = id ?? "\(date.iso)-\(slot.rawValue)"
        self.date = date; self.slot = slot; self.type = type; self.minutes = minutes; self.intensity = intensity
    }

    var isStrength: Bool { TrainingPlan.strengthDayIDs.contains(type) }
    var isProgramDay: Bool { isStrength || type == TrainingPlan.cardioDayID }
}

/// Protokoll einer Verschiebung.
public struct ScheduleChange: Hashable, Codable, Sendable {
    public var date: Day
    public var from: Day
    public var to: Day
    public var count: Int
    public init(date: Day, from: Day, to: Day, count: Int) { self.date = date; self.from = from; self.to = to; self.count = count }
}

public enum MoveError: String, Error, CaseIterable, Sendable {
    case invalidTarget = "Ein zukünftiges Zieldatum nach dem Ausgangstag wählen."
    case noStrengthTraining = "Am Ausgangstag ist kein Krafttraining geplant."
    case duplicateDays = "Doppelte Tageszuordnungen zuerst in der Wochenplanung bereinigen."
    case alreadyDone = "Bereits absolvierte Einheiten werden nicht verschoben."
    case targetOccupied = "Ein Zieldatum ist bereits belegt. Zuerst in der Wochenplanung freigeben."
    case targetTrained = "An einem Zieldatum wurde bereits trainiert. Anderes Datum wählen."
}

public struct Schedule: Hashable, Sendable {
    public private(set) var sessions: [PlannedSession]
    public private(set) var changes: [ScheduleChange]

    public init(sessions: [PlannedSession] = [], changes: [ScheduleChange] = []) {
        self.sessions = sessions; self.changes = changes
    }

    public func primary(on day: Day) -> PlannedSession? { sessions.first { $0.date == day && $0.slot == .primary } }
    public func bike(on day: Day) -> PlannedSession? { sessions.first { $0.date == day && $0.slot == .bike } }

    /// Was an einem Tag ansteht: `rest`, ein Trainingstag oder eine Cardio-Art.
    public func activity(on day: Day, phase: PhaseID) -> String {
        let plan = TrainingPlan.phase(phase)
        var type = plan.dayID(weekday: day.weekday) ?? PlannedSession.rest
        if let planned = primary(on: day)?.type,
           planned == PlannedSession.rest || plan.day(planned) != nil || CardioType(rawValue: planned) != nil {
            type = planned
        }
        return type == PlannedSession.rest && bike(on: day) != nil ? CardioType.cycling.rawValue : type
    }

    /// Trägt für leere Tage einer Woche den Standardplan ein.
    public mutating func fillWeek(of day: Day, phase: PhaseID) {
        let plan = TrainingPlan.phase(phase)
        for date in (0..<7).map({ day.monday + $0 }) where primary(on: date) == nil {
            let type = plan.dayID(weekday: date.weekday)
            sessions.append(PlannedSession(date: date, type: type ?? PlannedSession.rest, minutes: type == nil ? 0 : 60))
        }
    }

    /// Ersetzt eine Woche vollständig durch neue Einträge.
    public mutating func replaceWeek(of day: Day, with new: [PlannedSession]) {
        let week = day.monday...(day.monday + 6)
        sessions = sessions.filter { !week.contains($0.date) } + new.filter { week.contains($0.date) }
    }

    /// Verschiebt eine Einheit oder diese und alle folgenden. Bei einem Fehler ändert sich nichts.
    @discardableResult
    public mutating func move(
        from: Day, to: Day, includingFollowing: Bool, today: Day, phase: PhaseID, history: [WorkoutRecord]
    ) throws(MoveError) -> Int {
        guard from >= today, to > from else { throw .invalidTarget }
        var draft = self
        draft.fillWeek(of: from, phase: phase)
        guard let source = draft.primary(on: from), source.isStrength else { throw .noStrengthTraining }
        let moves = includingFollowing
            ? draft.sessions.filter { $0.slot == .primary && $0.isProgramDay && $0.date >= from }
            : [source]
        let sources = Set(moves.map(\.date))
        guard sources.count == moves.count else { throw .duplicateDays }
        let distance = from.days(to: to)
        for move in moves {
            if history.contains(where: { $0.date == move.date && $0.dayID == move.type }) { throw .alreadyDone }
            let target = move.date + distance
            if let occupied = draft.primary(on: target), occupied.type != PlannedSession.rest, !sources.contains(target) {
                throw .targetOccupied
            }
            if history.contains(where: { $0.date == target }) { throw .targetTrained }
        }
        let targets = Set(moves.map { $0.date + distance })
        draft.sessions.removeAll { $0.slot == .primary && (sources.contains($0.date) || targets.contains($0.date)) }
        draft.sessions += sources.subtracting(targets).sorted().map {
            PlannedSession(date: $0, type: PlannedSession.rest, minutes: 0)
        }
        draft.sessions += moves.map {
            PlannedSession(date: $0.date + distance, type: $0.type, minutes: $0.minutes, intensity: $0.intensity)
        }
        draft.changes.append(ScheduleChange(date: today, from: from, to: to, count: moves.count))
        self = draft
        return moves.count
    }

    /// Beintraining direkt neben einer anstrengenden Bike-Fahrt.
    public func hasLegAndBikeConflict(inWeekOf day: Day) -> Bool {
        let week = day.monday...(day.monday + 6)
        let planned = sessions.filter { week.contains($0.date) }
        let hardRides = planned.filter { $0.type == CardioType.cycling.rawValue && $0.intensity == .hard }
        return planned.contains { legs in
            (legs.type == "d4" || legs.type == "d3") && hardRides.contains { abs(legs.date.days(to: $0.date)) <= 1 }
        }
    }
}
