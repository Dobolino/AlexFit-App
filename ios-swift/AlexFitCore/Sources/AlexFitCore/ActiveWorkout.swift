import Foundation

/// Das laufende Krafttraining mit Uhr. Gespeichert wird es im Format der Web-App.
public struct ActiveWorkout: Hashable, Sendable {
    public var id: String
    /// Beginn im ISO-Format.
    public var startedAt: String
    public var draft: WorkoutDraft
    public var note: String
    /// Bisherige Sekunden, solange die Uhr steht.
    public var elapsedSeconds: Double
    /// Rechnerischer Beginn in Millisekunden, wenn die Uhr läuft.
    public var runningSince: Double?
    /// Ende der Satzpause in Millisekunden.
    public var restEndsAt: Double?
    /// Beginn der Satzpause in Millisekunden, für den Fortschrittsbalken.
    public var restStartedAt: Double?

    public init(id: String, startedAt: String, draft: WorkoutDraft, now: Double) {
        self.id = id; self.startedAt = startedAt; self.draft = draft
        note = ""; elapsedSeconds = 0; runningSince = now
    }

    /// Trainingszeit nach der echten Uhr, auch nach Sperre oder Neustart.
    public func seconds(at now: Double) -> Double {
        runningSince.map { max(0, (now - $0) / 1000) } ?? elapsedSeconds
    }
    public mutating func pause(at now: Double) {
        elapsedSeconds = seconds(at: now)
        runningSince = nil
    }
    public mutating func resume(at now: Double) {
        if runningSince == nil { runningSince = now - elapsedSeconds * 1000 }
    }

    public mutating func startRest(seconds: Int, at now: Double) {
        restStartedAt = now
        restEndsAt = now + Double(seconds) * 1000
    }
    public mutating func extendRest(by seconds: Int) {
        if let end = restEndsAt { restEndsAt = end + Double(seconds) * 1000 }
    }
    public mutating func endRest() { restStartedAt = nil; restEndsAt = nil }

    public init?(json: JSONValue) {
        guard let entries = json["workoutExercises"]?.array, !entries.isEmpty,
              let dayID = json["dayId"]?.string ?? json["customDay"]?["id"]?.string else { return nil }
        let phase = (json["phaseId"] ?? json["customDay"]?["phaseId"])?.string.flatMap(PhaseID.init) ?? .p1
        guard let name = json["customDay"]?["name"]?.string ?? TrainingPlan.phase(phase).day(dayID)?.name else { return nil }
        var exercises: [DraftExercise] = []
        for entry in entries {
            guard let name = entry["name"]?.string, !name.isEmpty, let sets = entry["setData"]?.array else { return nil }
            let template = ExerciseTemplate(
                name: name, muscle: entry["muscle"]?.string, sets: entry["sets"]?.integer, reps: entry["reps"]?.string,
                bodyweight: entry["bw"]?.bool, restSeconds: entry["restTimer"]?.integer,
                unit: entry["unit"]?.string.flatMap(MeasureUnit.init), targetSeconds: entry["targetSeconds"]?.integer,
                weightBasis: entry["weightBasis"]?.string.map(WeightBasis.init(rawValue:)), note: entry["note"]?.string,
                isMain: entry["main"]?.bool, startKg: entry["startKg"]?.number)
            exercises.append(DraftExercise(
                definition: ExerciseDefinition(template), isAdded: entry["_added"]?.bool ?? false,
                sets: sets.map {
                    DraftSet(weight: $0["weight"]?.number.positive, amount: $0["reps"]?.integer.positive,
                             rpe: $0["rpe"]?.number.positive, isDone: $0["done"]?.bool ?? false)
                }))
        }
        id = json["workoutSessionId"]?.string ?? "h\(UUID().uuidString)"
        startedAt = json["workoutStartedAt"]?.string ?? Date.now.ISO8601Format()
        draft = WorkoutDraft(dayID: dayID, name: name, phase: phase, exercises: exercises, prefilledFrom: json["prefilledFrom"]?.day)
        note = json["note"]?.string ?? ""
        elapsedSeconds = json["workoutElapsed"]?.number ?? 0
        runningSince = json["timerRunning"]?.bool == true ? json["timerStartTS"]?.number.positive : nil
        restEndsAt = json["restEndsAt"]?.number
        restStartedAt = json["restStartedAt"]?.number
    }

    /// Schreibt die Einheit so, dass auch die Web-App sie öffnen kann. Unbekannte Felder bleiben.
    public func json(basedOn old: JSONValue?) -> JSONValue {
        var json = old?["workoutSessionId"]?.string == id ? old ?? [:] : [:]
        let previous = json["workoutExercises"]?.array ?? []
        json["workoutSessionId"] = .string(id)
        json["workoutStartedAt"] = .string(startedAt)
        json["dayId"] = .string(draft.dayID)
        json["phaseId"] = .string(draft.phase.rawValue)
        json["prefilledFrom"] = draft.prefilledFrom.map { .string($0.iso) }
        json["note"] = .string(note)
        json["workoutElapsed"] = .number(elapsedSeconds)
        json["timerRunning"] = .bool(runningSince != nil)
        json["timerStartTS"] = .number(runningSince ?? 0)
        json["restEndsAt"] = restEndsAt.map(JSONValue.number)
        json["restStartedAt"] = restStartedAt.map(JSONValue.number)
        if json["workoutMode"] == nil { json["workoutMode"] = "home" }
        if json["customDay"] == nil {
            let day = TrainingPlan.phase(draft.phase).day(draft.dayID)
            json["customDay"] = [
                "id": .string(draft.dayID), "name": .string(draft.name), "phaseId": .string(draft.phase.rawValue),
                "label": .string(day?.label ?? ""), "color": .string(day?.color ?? "#3B82F6"),
                "muscles": .array((day?.muscles ?? []).map(JSONValue.string)), "exercises": [],
            ]
        }
        json["workoutExercises"] = .array(draft.exercises.enumerated().map { index, exercise in
            let d = exercise.definition
            var entry = previous.indices.contains(index) && previous[index]["name"]?.string == d.name ? previous[index] : [:]
            let sets = entry["setData"]?.array ?? []
            entry["name"] = .string(d.name)
            entry["muscle"] = d.muscle.map(JSONValue.string)
            entry["sets"] = d.sets.map { .number(Double($0)) }
            entry["reps"] = d.reps.map(JSONValue.string)
            entry["bw"] = .bool(d.bodyweight)
            entry["restTimer"] = d.restSeconds.map { .number(Double($0)) }
            entry["unit"] = .string(d.unit.rawValue)
            entry["targetSeconds"] = d.targetSeconds.map { .number(Double($0)) }
            entry["weightBasis"] = .string(d.weightBasis.rawValue)
            entry["perSide"] = .bool(d.perSide)
            entry["note"] = d.note.map(JSONValue.string)
            entry["startKg"] = d.startKg.map(JSONValue.number)
            entry["_added"] = .bool(exercise.isAdded)
            entry["setData"] = .array(exercise.sets.enumerated().map { index, set in
                var value = sets.indices.contains(index) ? sets[index] : [:]
                // Die Web-App führt offene Felder als leeren Text und Zahlen als Text.
                value["weight"] = .string(set.weight.map(Self.text) ?? "")
                value["reps"] = .string(set.amount.map(String.init) ?? "")
                value["rpe"] = set.rpe.map(JSONValue.number)
                value["done"] = .bool(set.isDone)
                return value
            })
            return entry
        })
        if json["workoutBaselineSignature"] == nil {
            json["workoutBaselineSignature"] = .string(draft.exercises.map {
                "\($0.definition.name)|\($0.sets.count)|\($0.definition.reps ?? "")|\($0.definition.bodyweight ? 1 : 0)"
            }.joined(separator: ";;"))
        }
        return json
    }

    private static func text(_ value: Double) -> String {
        Int(exactly: value).map(String.init) ?? String(value)
    }
}
