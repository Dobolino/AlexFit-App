import Foundation
import Testing
@testable import AlexFitCore

/// «Heute» und das Beenden eines Trainings, verglichen mit der echten Web-App. Alle Daten sind erfunden.
@Suite struct WorkoutTests {
    struct Case: Decodable {
        struct Home: Decodable { let title: String, detail: String, action: String, week: String, streak: String }
        let today: Day, input: JSONValue, home: Home
        let entry: JSONValue?
    }
    static let cases: [Case] = {
        let url = Bundle.module.url(forResource: "web-workout", withExtension: "json")!
        return try! JSONDecoder().decode([Case].self, from: Data(contentsOf: url))
    }()
    let monday = day("2027-01-04")

    @Test func todayMatchesWebApp() throws {
        var actions: Set<String> = []
        for (i, c) in Self.cases.enumerated() {
            let data = AppData(values: try #require(c.input.object)), focus = data.todayFocus(on: c.today)
            // Die Web-App nennt zusätzlich den Ort und schreibt «Walking» und «Cycling».
            let title = ["Walking": "Gehen", "Radfahren": "Radfahren", "Cycling": "Radfahren"][c.home.title] ?? c.home.title
            #expect(focus.title == title, "Fall \(i)")
            #expect(focus.detail == c.home.detail.replacing("Zuhause · ", with: ""), "Fall \(i)")
            let action = switch focus.state {
            case .workoutRunning: "home-resume"
            case .cardioRunning, .cardioPlanned: "cardio"
            case .rest: "week"
            case .done: "history"
            case .ready: "home-start"
            }
            #expect(action == c.home.action, "Fall \(i)")
            actions.insert(action)
            let consistency = data.consistency(today: c.today)
            #expect("\(consistency.sessionsThisWeek) / \(Consistency.weeklyGoal(data.meta["weekGoal"]?.integer))" == c.home.week, "Fall \(i)")
            #expect("\(consistency.streak) \(consistency.streak == 1 ? "Tag" : "Tage")" == c.home.streak, "Fall \(i)")
        }
        #expect(actions == ["home-resume", "cardio", "week", "history", "home-start"])
    }

    @Test func finishedWorkoutMatchesWebApp() throws {
        var saved = 0, refused = 0
        for (i, c) in Self.cases.enumerated() where c.input["activeSession"] != nil {
            var data = AppData(values: try #require(c.input.object))
            let before = data
            // Gleicher Augenblick wie in der Web-App.
            let ended = c.entry?["endedAt"]?.string ?? "\(c.today.iso)T09:00:00.000Z"
            let now = try Date(ended, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
            guard let entry = c.entry, entry != .null else {
                refused += 1
                #expect(throws: FinishError.self, "Fall \(i)") { try data.finishWorkout(at: now, today: c.today) }
                #expect(data == before)
                continue
            }
            saved += 1
            let summary = try data.finishWorkout(at: now, today: c.today)
            let mine = try #require(data[.history].last)
            for key in Set(entry.object!.keys).union(mine.object!.keys).subtracting(["ios"]).sorted() { #expect(mine[key] == entry[key], "Fall \(i), \(key)") }
            #expect(data.activeWorkout == nil && data[.history].count == before[.history].count + 1)
            #expect(summary.isPartial == (entry["status"] == "partial"))
        }
        #expect(saved > 20 && refused > 0)
    }

    @Test func startsWithPlanAndOwnTemplate() throws {
        var data = AppData(startingOn: monday)
        try data.startWorkout(dayID: "d1", at: .now, today: monday)
        let workout = try #require(data.activeWorkout)
        #expect(workout.draft.exercises.map(\.definition.name) == TrainingPlan.phase(.p1).day("d1")!.exercises.map(\.name))
        #expect(data.todayFocus(on: monday).state == .workoutRunning)

        data[.templates] = [["id": "t1", "name": "Mein Plan", "exercises": [["name": "Goblet Squat", "sets": 4, "reps": "8–12"]]]]
        data.meta["templateSchedule"] = ["d1": "t1"]
        try data.startWorkout(dayID: "d1", at: .now, today: monday)
        #expect(data.activeWorkout?.draft.exercises.map(\.sets.count) == [4])
    }

    @Test func holdPreventsStartAndFinish() throws {
        var data = AppData(startingOn: monday)
        try data.startWorkout(dayID: "d1", at: .now, today: monday)
        var workout = data.activeWorkout!
        workout.draft.exercises[0].sets[0] = DraftSet(weight: 16, amount: 10, isDone: true)
        data.activeWorkout = workout
        data[.painLog] = [["id": "b1", "date": "2027-01-04", "exercise": "", "score": 2, "neurological": true]]
        #expect(throws: FinishError.blockedSets) { try data.finishWorkout(at: .now, today: monday) }
        #expect(throws: DraftError.onHold) { try data.startWorkout(dayID: "d4", at: .now, today: monday) }
        #expect(data.activeWorkout == workout)
    }

    @Test func weekShowsEveryState() {
        let wednesday = monday + 2
        var data = AppData(startingOn: monday)
        data[.cardio] = [["date": "2027-01-04", "type": "walking", "time": 30]]
        data.meta["graceSkipsByMonth"] = ["2027-01": ["2027-01-05"]]
        #expect(data.weekOverview(today: wednesday).map(\.state) == [.done, .skipped, .planned, .rest, .planned, .planned, .rest])
        data.meta["graceSkipsByMonth"] = [:]
        #expect(data.weekOverview(today: wednesday)[1].state == .missed)
    }

    @Test func backupReminder() {
        var data = AppData(startingOn: monday)
        #expect(data.backupReminder(today: monday) == nil)
        data[.weights] = (0..<10).map { _ in ["date": "2027-01-04", "kg": 80] }
        #expect(data.backupReminder(today: monday) == "Noch keine Sicherung")
        data.meta["lastBackup"] = "2026-12-06"
        #expect(data.backupReminder(today: monday) == nil)
        #expect(data.backupReminder(today: monday + 1) == "Letzte Sicherung vor 30 Tagen")
    }
}
