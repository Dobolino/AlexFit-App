/// Ein gespeicherter Satz.
public struct SetRecord: Hashable, Codable, Sendable {
    public var weight: Double?
    public var reps: Int?
    public var seconds: Int?
    public var rpe: Double?
    public var isRecord: Bool?

    enum CodingKeys: String, CodingKey { case weight, reps, seconds, rpe, isRecord = "pr" }

    public init(weight: Double? = nil, reps: Int? = nil, seconds: Int? = nil, rpe: Double? = nil, isRecord: Bool? = nil) {
        self.weight = weight; self.reps = reps; self.seconds = seconds; self.rpe = rpe; self.isRecord = isRecord
    }
}

/// Eine gespeicherte Übung. Fehlende Angaben stammen aus älteren Versionen und werden nicht erfunden.
public struct ExerciseRecord: Hashable, Codable, Sendable {
    public var name: String
    public var plannedSets: Int?
    public var targetReps: String?
    public var unit: MeasureUnit?
    public var bodyweight: Bool?
    public var muscle: String?
    public var weightBasis: WeightBasis?
    public var sets: [SetRecord]

    enum CodingKeys: String, CodingKey {
        case name, plannedSets, targetReps, unit, muscle, weightBasis, sets, bodyweight = "bw"
    }

    public init(
        name: String, plannedSets: Int? = nil, targetReps: String? = nil, unit: MeasureUnit? = nil,
        bodyweight: Bool? = nil, muscle: String? = nil, weightBasis: WeightBasis? = nil, sets: [SetRecord]
    ) {
        self.name = name; self.plannedSets = plannedSets; self.targetReps = targetReps; self.unit = unit
        self.bodyweight = bodyweight; self.muscle = muscle; self.weightBasis = weightBasis; self.sets = sets
    }

    public var hasRecord: Bool { sets.contains { $0.isRecord == true } }
}

public struct WorkoutRecord: Hashable, Codable, Sendable {
    public enum Status: String, Codable, Sendable { case completed, partial }
    public var date: Day
    public var dayID: String?
    public var phaseID: String?
    public var name: String?
    public var status: Status?
    public var minutes: Double?
    public var exercises: [ExerciseRecord]

    enum CodingKeys: String, CodingKey {
        case date, name, status, exercises, dayID = "dayId", phaseID = "phaseId", minutes = "duration"
    }

    public init(
        date: Day, dayID: String? = nil, phaseID: String? = nil, name: String? = nil, status: Status? = nil,
        minutes: Double? = nil, exercises: [ExerciseRecord] = []
    ) {
        self.date = date; self.dayID = dayID; self.phaseID = phaseID; self.name = name
        self.status = status; self.minutes = minutes; self.exercises = exercises
    }

    /// Teiltrainings zählen nicht als absolvierte Einheit.
    public var isCompleted: Bool { status != .partial }
    public func exercise(_ name: String) -> ExerciseRecord? { exercises.first { $0.name == name } }
}

public enum CardioType: String, CaseIterable, Codable, Sendable { case walking, jogging, cycling, rowing, hiit }

public struct CardioRecord: Hashable, Codable, Sendable {
    public var date: Day
    public var type: CardioType
    public var minutes: Double

    enum CodingKeys: String, CodingKey { case date, type, minutes = "time" }
    public init(date: Day, type: CardioType, minutes: Double) { self.date = date; self.type = type; self.minutes = minutes }
}

extension Sequence<WorkoutRecord> {
    /// Nach Datum sortiert. Bei gleichem Datum bleibt die gespeicherte Reihenfolge.
    func sortedByDate() -> [WorkoutRecord] {
        enumerated().sorted { ($0.element.date, $0.offset) < ($1.element.date, $1.offset) }.map(\.element)
    }
}
