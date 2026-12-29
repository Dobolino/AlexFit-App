import Foundation

/// Eine eigene Trainingsvorlage.
public struct WorkoutTemplate: Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    /// Name des Trainings, das daraus entsteht.
    public let dayName: String?
    public let created: Day?
    public let exercises: [ExerciseTemplate]
    /// Trainingstag, für den die Vorlage den Standardplan ersetzt.
    public let scheduledDay: String?
}

extension ExerciseTemplate {
    init?(json entry: JSONValue) {
        guard let name = entry["name"]?.string, !name.isEmpty else { return nil }
        self.init(
            name: name, muscle: entry["muscle"]?.string, sets: entry["sets"]?.integer, reps: entry["reps"]?.string,
            bodyweight: entry["bw"]?.bool, restSeconds: entry["restTimer"]?.integer,
            unit: entry["unit"]?.string.flatMap(MeasureUnit.init), targetSeconds: entry["targetSeconds"]?.integer,
            weightBasis: entry["weightBasis"]?.string.map(WeightBasis.init(rawValue:)), note: entry["note"]?.string,
            isMain: entry["main"]?.bool, startKg: entry["startKg"]?.number)
    }
}

extension WorkoutDraft {
    /// Übungen, Satzzahl und Ziel. Daran erkennt die App, ob der Plan verändert wurde.
    var signature: String {
        exercises.map {
            "\($0.definition.name)|\($0.sets.count)|\($0.definition.reps ?? "")|\($0.definition.bodyweight ? 1 : 0)"
        }.joined(separator: ";;")
    }

    /// Der Aufbau ohne Gewichte und Wiederholungen, im Format der Web-App.
    var templateJSON: [JSONValue] {
        exercises.map { exercise in
            let d = exercise.definition
            var entry: JSONValue = [
                "name": .string(d.name), "sets": .number(Double(exercise.sets.count)), "bw": .bool(d.bodyweight), "_added": .bool(exercise.isAdded),
            ]
            entry["muscle"] = d.muscle.map(JSONValue.string)
            entry["reps"] = d.reps.map(JSONValue.string)
            entry["note"] = d.note.map(JSONValue.string)
            entry["restTimer"] = d.restSeconds.map { .number(Double($0)) }
            entry["weightBasis"] = .string(d.weightBasis.rawValue)
            return entry
        }
    }

    /// Entfernt eine Übung. Eine Einheit ohne Übungen gibt es nicht.
    public mutating func removeExercise(at index: Int) throws(DraftError) {
        guard exercises.indices.contains(index) else { throw .unknown }
        guard exercises.count > 1 else { throw .lastExercise }
        exercises.remove(at: index)
    }
}

extension AppData {
    static let templateDayID = "custom"

    public var workoutTemplates: [WorkoutTemplate] {
        let days = meta["templateSchedule"]?.object ?? [:]
        return self[.templates].compactMap { json in
            guard let id = json["id"]?.string else { return nil }
            return WorkoutTemplate(
                id: id, name: json["name"]?.string ?? "Vorlage", dayName: json["dayName"]?.string, created: json["createdAt"]?.day,
                exercises: (json["exercises"]?.array ?? []).compactMap(ExerciseTemplate.init(json:)),
                scheduledDay: days.first { $0.value.string == id }?.key)
        }
    }

    private static func templateID(_ now: Date) -> String { "t\(Int((now.timeIntervalSince1970 * 1000).rounded(.down)))" }

    /// Sichert den Aufbau des laufenden Trainings als neue Vorlage.
    public mutating func saveTemplate(named name: String, at now: Date, today: Day) {
        guard let draft = activeWorkout?.draft else { return }
        self[.templates].append([
            "id": .string(Self.templateID(now)), "name": .string(name), "createdAt": .string(today.iso),
            "dayName": .string(draft.name), "exercises": .array(draft.templateJSON),
        ])
    }

    /// Macht den Aufbau eines beendeten Trainings zum Standard für seinen Trainingstag.
    public mutating func saveStandardPlan(_ draft: WorkoutDraft, at now: Date, today: Day) {
        var id = meta["templateSchedule"]?[draft.dayID]?.string ?? ""
        if let index = self[.templates].firstIndex(where: { $0["id"]?.string == id }) {
            self[.templates][index]["exercises"] = .array(draft.templateJSON)
            self[.templates][index]["updatedAt"] = .string(today.iso)
            self[.templates][index]["dayId"] = .string(draft.dayID)
        } else {
            id = Self.templateID(now)
            self[.templates].append([
                "id": .string(id), "name": .string("\(draft.name) (Mein Plan)"), "createdAt": .string(today.iso),
                "dayName": .string(draft.name), "dayId": .string(draft.dayID), "exercises": .array(draft.templateJSON),
            ])
        }
        scheduleTemplate(id, for: draft.dayID)
    }

    /// Eine Vorlage gilt für höchstens einen Trainingstag. Ohne Tag gilt dort wieder der Plan der Phase.
    public mutating func scheduleTemplate(_ id: String, for dayID: String?) {
        var days = (meta["templateSchedule"]?.object ?? [:]).filter { $0.value.string != id }
        if let dayID { days[dayID] = .string(id) }
        meta["templateSchedule"] = .object(days)
    }

    public mutating func deleteTemplate(_ id: String) {
        self[.templates].removeAll { $0["id"]?.string == id }
        scheduleTemplate(id, for: nil)
    }

    /// Startet eine Vorlage als freies Training. Es zählt nicht als Trainingstag des Plans.
    public mutating func startTemplate(_ id: String, at now: Date, today: Day) throws(DraftError) {
        let context = workoutContext(today: today)
        if context.isOnHold { throw .onHold }
        guard let template = workoutTemplates.first(where: { $0.id == id }), !template.exercises.isEmpty else { throw .unknown }
        let name = template.dayName ?? template.name
        let draft = WorkoutDraft(
            dayID: Self.templateDayID, name: name, phase: context.phase,
            exercises: template.exercises.map { exercise in
                DraftExercise(
                    definition: ExerciseDefinition(exercise),
                    sets: (0..<(exercise.sets.positive ?? 3)).map { WorkoutDraft.freshSet(exercise.name, index: $0, context: context) })
            })
        begin(draft, at: now)
        values["activeSession"]?["customDay"] = [
            "id": .string(Self.templateDayID), "name": .string(name), "color": "#2563EB", "tag": "C", "muscles": [],
            "phaseId": .string(context.phase.rawValue), "templateId": .string(id),
        ]
    }

    mutating func begin(_ draft: WorkoutDraft, at now: Date) {
        let milliseconds = (now.timeIntervalSince1970 * 1000).rounded(.down)
        values["activeSession"] = nil
        activeWorkout = ActiveWorkout(id: "h\(UUID().uuidString.lowercased())", startedAt: Self.timestamp(now), draft: draft, now: milliseconds)
    }
}
