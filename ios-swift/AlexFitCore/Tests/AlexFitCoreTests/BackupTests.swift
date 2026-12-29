import Foundation
import Testing
@testable import AlexFitCore

/// Import und Export, verglichen mit der echten Web-App. Alle Daten sind erfunden.
@Suite struct BackupTests {
    struct Fixture: Decodable {
        struct Case: Decodable { let mode: String, current: JSONValue, incoming: JSONValue, after: JSONValue }
        struct Check: Decodable { let payload: JSONValue, valid: Bool }
        let today: Day, cases: [Case], validation: [Check]
        static let shared: Fixture = {
            let url = Bundle.module.url(forResource: "web-import", withExtension: "json")!
            return try! JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
        }()
    }
    let web = Fixture.shared
    let monday = day("2027-01-04")

    @Test func acceptsAndRejectsTheSameFiles() {
        for check in web.validation {
            let problems = Backup.problems(in: check.payload)
            #expect(problems.isEmpty == check.valid, "\(check.payload): \(problems)")
        }
    }

    @Test func importMatchesWebApp() throws {
        for (i, c) in web.cases.enumerated() {
            let mode: ImportMode = c.mode == "merge" ? .merge : .replace
            let current = AppData(values: try #require(c.current.object))
            let plan = ImportPlan(try Backup(payload: c.incoming), into: current, mode: mode, today: web.today)
            var mine = plan.result.values, after = try #require(c.after.object)
            let known = Set((current.values["history"]?.array ?? []).compactMap { $0["id"]?.string } + (c.incoming["data"]?["history"]?.array ?? []).compactMap { $0["id"]?.string })
            // Zufällige Kennungen neutral vergleichen.
            mine["history"] = .array((mine["history"]?.array ?? []).map { entry in
                guard mode == .merge, let id = entry["id"]?.string, !known.contains(id) else { return entry }
                var entry = entry
                entry["id"] = "NEU"
                return entry
            })
            // Die Web-App schreibt die laufende Einheit beim Öffnen um. Hier zählt, welche es ist.
            #expect(plan.result.activeWorkout?.id == after["activeSession"]?["workoutSessionId"]?.string, "Fall \(i)")
            mine["activeSession"] = nil
            after["activeSession"] = nil
            // Bewusste Abweichung: Die Web-App übersetzt alte deutsche Übungsnamen nur beim Ersetzen.
            if mode == .merge { after["history"] = .array((after["history"]?.array ?? []).map(AppDataMigration.translatingNames)) }
            if mode == .merge, let coach = mine["coach"]?.object {
                // Bewusste Abweichung: unbekannte Felder der Datei gehen nicht verloren.
                let extra = Set(coach.keys).subtracting(after["coach"]?.object?.keys.map { $0 } ?? [])
                for key in extra {
                    #expect(coach[key] == c.incoming["data"]?["coach"]?[key], "Fall \(i), \(key)")
                    mine["coach"]?[key] = nil
                }
            }
            #expect(Set(mine.keys) == Set(after.keys), "Fall \(i)")
            for key in after.keys.sorted() { #expect(mine[key] == after[key], "Fall \(i) \(c.mode), \(key)") }
        }
    }

    @Test func previewCountsMatchTheResult() throws {
        for (i, c) in web.cases.enumerated() where c.mode == "merge" {
            let current = AppData(values: try #require(c.current.object)), backup = try Backup(payload: c.incoming)
            let plan = ImportPlan(backup, into: current, mode: .merge, today: web.today)
            for row in plan.rows { #expect(row.new + row.existing + row.unreadable == row.inFile, "Fall \(i), \(row)") }
            for kind in RecordKind.allCases {
                let new = plan.rows.first { $0.title == kind.title }?.new ?? 0
                #expect(plan.result[kind].count == current[kind].count + new, "Fall \(i), \(kind)")
            }
            let again = ImportPlan(backup, into: plan.result, mode: .merge, today: web.today)
            #expect(again.newCount == 0, "Fall \(i): zweimal importieren darf nichts verdoppeln")
            #expect(again.result == plan.result, "Fall \(i)")
        }
    }

    @Test func exportAndImportLoseNothing() throws {
        for c in web.cases {
            var data = AppData(values: try #require(c.after.object))
            if data.activeWorkout == nil { data.values["activeSession"] = nil }
            data.values["zukunft"] = ["neu": [1, 2.5, "ä/ö", .null, true]]
            data.activeCardio = CardioSession(type: .rowing, intervals: .init(workSeconds: 30, restSeconds: 10, rounds: 3), at: 5000)
            let backup = try Backup(file: Backup.file(for: data, exportedAt: Date(timeIntervalSince1970: 0)))
            #expect(backup.exportedAt == "1970-01-01T00:00:00.000Z" && backup.data == data)
            let restored = ImportPlan(backup, into: AppData(startingOn: monday), mode: .replace, today: monday).result
            #expect(restored == data)
            #expect(restored.activeCardio?.type == .rowing)
        }
    }

    @Test func readsTextNumbersAndKeepsMissingValuesMissing() throws {
        var data = AppData(startingOn: monday)
        #expect(data.isEmpty)
        #expect(data.program(today: monday) == ProgramState(startingOn: monday))
        #expect(data.blockedExercises == Safety.defaultBlocked && data.dumbbells == .standard)
        data[.weights] = [["date": "2027-01-01", "kg": "80.5"], ["date": "2027-01-02", "kg": 80, "bf": 18.5], ["date": "x", "kg": 80]]
        data[.history] = [["date": "2027-01-01", "exercises": [["name": "Goblet Squat", "sets": [["weight": "16", "reps": "10"], ["reps": .null]]]]]]
        #expect(!data.isEmpty)
        #expect(data.weights == [WeightEntry(date: day("2027-01-01"), kg: 80.5), WeightEntry(date: day("2027-01-02"), kg: 80, bodyFat: 18.5)])
        #expect(data.workouts.first?.exercises.first?.sets == [SetRecord(weight: 16, reps: 10), SetRecord()])
    }

    @Test func oldExerciseNamesAreTranslated() throws {
        let old: JSONValue = ["data": ["history": [["date": "2026-12-01", "name": "A", "exercises": [["name": "Seitheben", "sets": []]]]]]]
        let backup = try Backup(payload: old)
        for mode in ImportMode.allCases {
            var start = AppData(startingOn: monday)
            if mode == .replace { start.meta["namesMigrated"] = false }
            let plan = ImportPlan(backup, into: start, mode: mode, today: monday)
            #expect(plan.result.workouts.first?.exercises.first?.name == "Lateral Raises")
            #expect(plan.missing.contains("Einstellungen") && plan.missing.contains("Gewicht"))
        }
    }

    @Test func activeWorkoutRoundTrip() throws {
        let context = WorkoutDraft.Context(phase: .p2)
        var draft = try WorkoutDraft(day: #require(TrainingPlan.phase(.p2).day("d3")), cycleStart: monday, today: monday, context: context)
        draft.exercises[0].sets[0] = DraftSet(weight: 22.5, amount: 10, rpe: 8)
        try draft.toggleSet(SetPosition(exercise: 0, set: 0), context: context)
        var workout = ActiveWorkout(id: "h1", startedAt: "2027-01-04T08:00:00.000Z", draft: draft, now: 1_000_000)
        workout.note = "gut"
        workout.restEndsAt = 1_120_000
        #expect(workout.seconds(at: 1_090_000) == 90)

        var data = AppData(startingOn: monday)
        data.activeWorkout = workout
        #expect(data.activeWorkout == workout)
        data.values["activeSession"]?["fremdesFeld"] = "bleibt"
        workout.pause(at: 1_060_000)
        data.activeWorkout = workout
        #expect(data.activeWorkout?.seconds(at: 9_000_000) == 60)
        #expect(data.values["activeSession"]?["fremdesFeld"] == "bleibt")
        workout.resume(at: 9_000_000)
        #expect(workout.seconds(at: 9_010_000) == 70)

        data[.history] = [["id": "h1", "date": "2027-01-04", "exercises": []]]
        #expect(data.activeWorkout == nil, "Bereits gespeichert, nicht nochmals öffnen")
        data.activeWorkout = nil
        #expect(data.values["activeSession"] == nil)
    }
}
