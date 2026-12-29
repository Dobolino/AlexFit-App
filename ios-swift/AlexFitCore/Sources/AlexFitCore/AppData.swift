import Foundation

/// Listen mit einzelnen Einträgen in der Sicherung.
public enum RecordKind: String, CaseIterable, Codable, Sendable {
    case history, weights, cardio, recovery, photos, templates
}

/// Listen im Bereich `coach`, die beim Hinzufügen zusammengeführt werden.
public enum CoachList: String, CaseIterable, Sendable {
    case painLog, measurements, weekPlans, checkins, dailyNutrition, recipes, cookingPlans
}

/// Der ganze Datenbestand, aufgebaut wie `data` in der Sicherung der Web-App.
/// Jeder Eintrag bleibt vollständig erhalten, auch mit unbekannten Feldern.
public struct AppData: Hashable, Sendable {
    /// Eigener Bereich für Angaben, die es nur auf dem iPhone gibt.
    static let iPhoneKey = "ios"
    public var values: [String: JSONValue]

    public init(values: [String: JSONValue]) { self.values = values }

    /// Neuer, leerer Bestand. Phase 1 beginnt heute.
    public init(startingOn today: Day) {
        let program = ProgramState(startingOn: today)
        values = [
            "meta": [
                "v": 4, "activePhase": "p1", "programStart": .string(today.iso), "programEnd": .string(program.phaseEnd.iso),
                "cycleStart": .string(today.iso), "cycleWeeks": .number(Double(TrainingPlan.cycleWeeks)), "weekGoal": 5,
                "defaultRestTime": .number(Double(TrainingPlan.defaultRestSeconds)), "streakPaused": false, "streakFrozenAt": 0,
                "gymMode": false, "gymSetup": [], "goalKg": .null, "startKg": .null, "graceSkipsByMonth": [:],
                "templateSchedule": [:], "namesMigrated": true, "coachMigration": true,
                "trainingPlanVersion": .string(TrainingPlan.version),
            ],
            "coach": .object(Self.coachDefaults.merging(["weightStagesVersion": .string(Self.stagesVersion), "planV2Unblocked": true]) { $1 }),
        ]
        for kind in RecordKind.allCases { values[kind.rawValue] = [] }
    }

    public subscript(kind: RecordKind) -> [JSONValue] {
        get { values[kind.rawValue]?.array ?? [] }
        set { values[kind.rawValue] = .array(newValue) }
    }
    public subscript(list: CoachList) -> [JSONValue] {
        get { coach[list.rawValue]?.array ?? [] }
        set { coach[list.rawValue] = .array(newValue) }
    }
    public var meta: JSONValue {
        get { values["meta"] ?? [:] }
        set { values["meta"] = newValue }
    }
    public var coach: JSONValue {
        get { values["coach"] ?? [:] }
        set { values["coach"] = newValue }
    }

    /// Ob es schon eigene Einträge gibt.
    public var isEmpty: Bool {
        RecordKind.allCases.allSatisfy { self[$0].isEmpty } && CoachList.allCases.allSatisfy { self[$0].isEmpty }
            && activeWorkout == nil && activeCardio == nil
    }

    // MARK: Lesbare Einträge für die Rechenregeln

    public var workouts: [WorkoutRecord] { self[.history].compactMap(WorkoutRecord.init(json:)) }
    public var cardio: [CardioRecord] { self[.cardio].compactMap(CardioRecord.init(json:)) }
    public var weights: [WeightEntry] { self[.weights].compactMap(WeightEntry.init(json:)) }
    public var recovery: [RecoveryEntry] { self[.recovery].compactMap(RecoveryEntry.init(json:)) }
    public var painReports: [PainReport] { self[.painLog].compactMap(PainReport.init(json:)) }
    public var checkInDays: [Day] { self[.checkins].compactMap { $0["date"]?.day } }
    public var blockedExercises: Set<String> { Set((coach["blockedExercises"]?.array ?? []).compactMap(\.string)) }
    public var dumbbells: DumbbellSteps {
        DumbbellSteps((coach["profile"]?["dumbbellWeights"]?.array ?? []).compactMap(\.number))
    }
    public var schedule: Schedule {
        Schedule(sessions: self[.weekPlans].compactMap(PlannedSession.init(json:)),
                 changes: (coach["scheduleChanges"]?.array ?? []).compactMap { try? $0.decoded(as: ScheduleChange.self) })
    }
    public var skippedDays: Set<Day> {
        Set((meta["graceSkipsByMonth"]?.object ?? [:]).values.flatMap { $0.array ?? [] }.compactMap(\.day))
    }
    public func program(today: Day) -> ProgramState {
        let start = meta["programStart"]?.day ?? today
        let phase = meta["activePhase"]?.string.flatMap(PhaseID.init) ?? .p1
        return ProgramState(
            phase: phase, phaseStart: start, phaseEnd: meta["programEnd"]?.day ?? start + TrainingPlan.phase(phase).weeks * 7,
            cycleStart: meta["cycleStart"]?.day ?? start, sickDays: Set((meta["sickDays"]?.array ?? []).compactMap(\.day)))
    }

    // MARK: Laufende Einheiten

    /// Das laufende Krafttraining. Eine bereits gespeicherte Einheit wird nicht nochmals geöffnet.
    public var activeWorkout: ActiveWorkout? {
        get {
            guard let session = values["activeSession"], let workout = ActiveWorkout(json: session),
                  !self[.history].contains(where: { $0["id"]?.string == workout.id || $0["sessionId"]?.string == workout.id })
            else { return nil }
            return workout
        }
        set { values["activeSession"] = newValue?.json(basedOn: values["activeSession"]) }
    }
    public var activeCardio: CardioSession? {
        get { try? values[Self.iPhoneKey]?["cardioSession"]?.decoded(as: CardioSession.self) }
        set {
            var area = values[Self.iPhoneKey]?.object ?? [:]
            area["cardioSession"] = newValue.flatMap { try? JSONValue($0) }
            values[Self.iPhoneKey] = area.isEmpty ? nil : .object(area)
        }
    }
}

// MARK: Nachsichtiges Lesen: Zahlen dürfen als Text vorliegen, unlesbare Einträge fallen weg.

extension WorkoutRecord {
    public init?(json: JSONValue) {
        guard let date = json["date"]?.day else { return nil }
        self.init(
            date: date, dayID: json["dayId"]?.string, phaseID: json["phaseId"]?.string, name: json["name"]?.string,
            status: json["status"]?.string.flatMap(Status.init), minutes: json["duration"]?.number,
            exercises: (json["exercises"]?.array ?? []).compactMap(ExerciseRecord.init(json:)))
    }
}

extension ExerciseRecord {
    init?(json: JSONValue) {
        guard let name = json["name"]?.string else { return nil }
        self.init(
            name: name, plannedSets: json["plannedSets"]?.integer, targetReps: json["targetReps"]?.string,
            unit: json["unit"]?.string.flatMap(MeasureUnit.init), bodyweight: json["bw"]?.bool, muscle: json["muscle"]?.string,
            weightBasis: json["weightBasis"]?.string.map(WeightBasis.init(rawValue:)),
            sets: (json["sets"]?.array ?? []).map { set in
                SetRecord(weight: set["weight"]?.number, reps: set["reps"]?.integer, seconds: set["seconds"]?.integer,
                          rpe: set["rpe"]?.number, isRecord: set["pr"]?.bool)
            })
    }
}

extension CardioRecord {
    init?(json: JSONValue) {
        guard let date = json["date"]?.day, let type = json["type"]?.string.flatMap(CardioType.init),
              let minutes = json["time"]?.number, minutes > 0 else { return nil }
        self.init(date: date, type: type, minutes: minutes)
    }
}

extension WeightEntry {
    init?(json: JSONValue) {
        guard let date = json["date"]?.day, let kg = json["kg"]?.number, Self.validKg.contains(kg) else { return nil }
        self.init(date: date, kg: kg, bodyFat: json["bf"]?.number)
    }
}

extension RecoveryEntry {
    init?(json: JSONValue) {
        guard let date = json["date"]?.day, let sleep = json["sleep"]?.integer, let energy = json["energy"]?.integer,
              let stress = json["stress"]?.integer else { return nil }
        self.init(date: date, sleep: sleep, energy: energy, stress: stress, note: json["note"]?.string)
    }
}

extension PainReport {
    init?(json: JSONValue) {
        guard let date = json["date"]?.day else { return nil }
        self.init(date: date, stage: json["stage"]?.string.flatMap(Stage.init), exercise: json["exercise"]?.string ?? "",
                  score: json["score"]?.number ?? 0, neurological: json["neurological"]?.bool ?? false,
                  note: json["note"]?.string, createdAt: json["createdAt"]?.string)
    }
}

extension PlannedSession {
    init?(json: JSONValue) {
        guard let date = json["date"]?.day, let slot = json["slot"]?.string.flatMap(Slot.init),
              let type = json["type"]?.string else { return nil }
        self.init(id: json["id"]?.string, date: date, slot: slot, type: type,
                  minutes: json["minutes"]?.number.flatMap { Int(exactly: $0.rounded()) } ?? 0,
                  intensity: json["intensity"]?.string.flatMap(Intensity.init))
    }
}
