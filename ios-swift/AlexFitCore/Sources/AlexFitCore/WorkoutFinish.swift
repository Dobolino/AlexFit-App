import Foundation

public enum FinishError: String, Error, Sendable {
    case notRunning = "Es läuft kein Training."
    case nothingDone = "Du hast noch keinen Satz abgeschlossen."
    case invalidSets = "Abgehakte Sätze enthalten unvollständige Werte. Bitte zuerst korrigieren oder wieder öffnen."
    case blockedSets = "Abgehakte gesperrte Übungen zuerst prüfen."
}

/// Ein eben gespeichertes Training für die Zusammenfassung.
public struct WorkoutSummary: Hashable, Sendable {
    public let name: String
    public let isPartial: Bool
    public let seconds: Int
    public let done: Int
    public let total: Int
    /// Eingegebene Last × Wiederholungen
    public let volume: Double
    public let exercises: [ExerciseRecord]
    public var recordCount: Int { exercises.count { $0.unit != .seconds && $0.hasRecord } }
}

extension AppData {
    /// Startet einen Trainingstag. Ein eigener Standardplan geht vor.
    public mutating func startWorkout(dayID: String, at now: Date, today: Day) throws(DraftError) {
        let program = program(today: today), context = workoutContext(today: today)
        guard let day = TrainingPlan.phase(program.phase).day(dayID) else { throw .unknown }
        let draft = try WorkoutDraft(day: day, exercises: customPlan(for: dayID), cycleStart: program.cycleStart, today: today, context: context)
        let milliseconds = (now.timeIntervalSince1970 * 1000).rounded(.down)
        values["activeSession"] = nil
        activeWorkout = ActiveWorkout(id: "h\(UUID().uuidString.lowercased())", startedAt: Self.timestamp(now), draft: draft, now: milliseconds)
    }

    /// Speichert das laufende Training im Verlauf, im Format der Web-App, und beendet es.
    @discardableResult
    public mutating func finishWorkout(at now: Date, today: Day) throws(FinishError) -> WorkoutSummary {
        guard let workout = activeWorkout else { throw .notRunning }
        let context = workoutContext(today: today), draft = workout.draft, count = draft.completion
        if context.isOnHold || draft.exercises.contains(where: { context.blocked.contains($0.definition.name) && $0.sets.contains(where: \.isDone) }) {
            throw .blockedSets
        }
        if count.invalid > 0 { throw .invalidSets }
        if count.done == 0 { throw .nothingDone }

        let session = values["activeSession"], records = draft.records(context: context)
        let seconds = Int(workout.seconds(at: now.timeIntervalSince1970 * 1000))
        let volume = Performance.volume(records), note = workout.note.trimmingCharacters(in: .whitespacesAndNewlines)
        var entry: JSONValue = [
            "id": .string(workout.id), "sessionId": .string(workout.id), "status": count.isComplete ? "completed" : "partial",
            "prVersion": 1, "mode": session?["workoutMode"] ?? "home",
            "color": session?["customDay"]?["color"] ?? "#3B82F6",
            "energyType": draft.dayID == TrainingPlan.cardioDayID ? "rowing" : "strength",
            "dayId": .string(draft.dayID), "phaseId": .string(draft.phase.rawValue), "name": .string(draft.name),
            "date": .string(today.iso), "startedAt": .string(workout.startedAt), "endedAt": .string(Self.timestamp(now)),
            "durationSeconds": .number(Double(seconds)), "duration": .number((Double(seconds) / 60 + 0.5).rounded(.down)),
            "sets": .number(Double(count.done)), "totalSets": .number(Double(count.total)),
            "weightedVolume": .number(volume), "volumeBasis": "entered-load",
            "exercises": .array(records.map(\.webJSON)),
        ]
        if !note.isEmpty { entry["note"] = .string(note) }
        self[.history].append(entry)
        values["activeSession"] = nil
        return WorkoutSummary(name: draft.name, isPartial: !count.isComplete, seconds: seconds, done: count.done,
                              total: count.total, volume: volume, exercises: records)
    }

    static func timestamp(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }
}

extension ExerciseRecord {
    /// Der Eintrag, wie ihn die Web-App im Verlauf ablegt.
    var webJSON: JSONValue {
        let bodyweight = bodyweight ?? false
        var json: JSONValue = [
            "name": .string(name), "bw": .bool(bodyweight), "unit": .string((unit ?? .reps).rawValue), "isPR": .bool(hasRecord),
            "sets": .array(sets.map { set in
                var value: JSONValue = [
                    "weight": .number(set.weight ?? 0), "reps": .number(Double(set.reps ?? 0)), "pr": .bool(set.isRecord ?? false),
                ]
                if set.isRecord == true { value["prType"] = bodyweight ? "repetitions" : "estimated-strength" }
                if let seconds = set.seconds { value["seconds"] = .number(Double(seconds)) }
                if let rpe = set.rpe { value["rpe"] = .number(rpe) }
                return value
            }),
        ]
        json["plannedSets"] = plannedSets.map { .number(Double($0)) }
        json["targetReps"] = targetReps.map(JSONValue.string)
        json["muscle"] = muscle.map(JSONValue.string)
        json["weightBasis"] = weightBasis.map { .string($0.rawValue) }
        return json
    }
}
