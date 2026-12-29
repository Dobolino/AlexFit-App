import Foundation
import Testing
@testable import AlexFitCore

/// Wochenplan, Beschwerden, Phase, Pause und Vorlagen, verglichen mit der echten Web-App. Alle Daten sind erfunden.
@Suite struct PlanningTests {
    struct Case: Decodable {
        let kind: String, today: Day, input: JSONValue, args: JSONValue, after: JSONValue
        let message: String?, form: JSONValue?, load: String?, streak: Int?, clock: Bool?
    }
    static let cases: [Case] = {
        let url = Bundle.module.url(forResource: "web-planning", withExtension: "json")!
        return try! JSONDecoder().decode([Case].self, from: Data(contentsOf: url))
    }()
    let monday = day("2027-01-04")

    private func data(_ c: Case) throws -> AppData {
        let names = ["af_history": "history", "af_weights": "weights", "af_cardio": "cardio", "af_recovery": "recovery", "af_photos": "photos",
                     "af_templates": "templates", "af_meta": "meta", "af_coach": "coach", "af_active_session": "activeSession"]
        return AppData(values: Dictionary(uniqueKeysWithValues: try #require(c.input.object).map { (names[$0.key]!, $0.value) }))
    }
    private func plans(_ json: JSONValue?) -> [String: JSONValue] {
        Dictionary((json?.array ?? []).map { ($0["id"]?.string ?? "", $0) }) { $1 }
    }
    private func without(_ json: JSONValue, _ keys: String...) -> JSONValue {
        var copy = json
        for key in keys { copy[key] = nil }
        return copy
    }

    @Test func everyChangeMatchesWebApp() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var checked: [String: Int] = [:]
        for (i, c) in Self.cases.enumerated() {
            var data = try data(c)
            let label: Comment = "Fall \(i), \(c.kind)"
            func argDay(_ key: String) throws -> Day { try #require(c.args[key]?.day) }
            switch c.kind {
            case "week":
                func form(_ json: JSONValue?) -> [DayPlan] {
                    (json?.array ?? []).map {
                        DayPlan(day: $0["date"]!.day!, type: $0["type"]!.string!, minutes: $0["minutes"]!.integer!, bikeMinutes: $0["bike"]!.integer!,
                                bikeIntensity: PlannedSession.Intensity(rawValue: $0["level"]!.string!)!)
                    }
                }
                let shown = form(c.form), days = form(c.args["days"])
                #expect(data.weekPlan(of: shown[0].day, today: c.today) == shown, label)
                let load = data.weekLoad(days), text = try #require(c.load)
                #expect(text.hasPrefix("Wochenbelastung\(load.trainingDays) Trainingstage · \(load.rides) Ausfahrten · \(load.minutes) geplante Minuten"), label)
                #expect(text.contains("direkt beieinander") == load.hasLegAndBikeConflict && text.contains("weicht vom Profil") == load.differsFromProfile, label)
                data.saveWeek(days)
            case "move":
                do {
                    let count = try data.moveTraining(from: argDay("from"), to: argDay("to"), includingFollowing: c.args["all"] == true, today: c.today)
                    #expect(c.message == "\(count) Einheiten verschoben", label)
                } catch let error as MoveError { #expect(c.message == error.rawValue, label) }
            case "reserve":
                do {
                    try data.reserve(argDay("date"), for: #require(c.args["type"]?.string), today: c.today)
                    #expect(c.message == nil, label)
                } catch let error as ReserveError { #expect(c.message == error.rawValue, label) }
            case "pain":
                let report = PainReport(
                    date: try argDay("date"), stage: PainReport.Stage(rawValue: c.args["stage"]!.string!), exercise: c.args["exercise"]!.string!,
                    score: c.args["score"]!.number!, neurological: c.args["neurological"] == true, note: c.args["note"]?.string, createdAt: "x")
                data.logPain(report, id: "x", now: 0)
                #expect(report.isRelevant ? c.message == Safety.message(for: report) : c.message == "Beschwerden protokolliert ✓", label)
                if let clock = c.clock { #expect((data.activeWorkout?.runningSince != nil) == clock, label) }
            case "skip":
                #expect(data.skip(try argDay("date"), today: c.today) == (c.message != "Skip nicht verfügbar"), label)
            case "undoSkip": data.undoSkip(try argDay("date"))
            case "phase": data.switchPhase(to: PhaseID(rawValue: c.args["phase"]!.string!)!, today: c.today)
            case "sick": data.pauseStreak(.sick, from: try argDay("date"), today: c.today)
            case "holiday": data.pauseStreak(.holiday, from: c.today, today: c.today)
            case "resume":
                data.extendPhaseForSickness(today: c.today) // wie beim Start der App
                data.resumeStreak()
            case "savePlan": data.saveStandardPlan(data.activeWorkout!.draft, at: now, today: c.today)
            case "saveTemplate": data.saveTemplate(named: "Meine Vorlage", at: now, today: c.today)
            case "schedule": data.scheduleTemplate("t1", for: c.args["day"] == "none" ? nil : c.args["day"]?.string)
            case "delete": data.deleteTemplate("t1")
            case "load":
                try data.startTemplate("t1", at: now, today: c.today)
                let web = try #require(c.after["session"].flatMap(ActiveWorkout.init(json:))), mine = try #require(data.activeWorkout)
                #expect(mine.draft == web.draft, label)
                #expect(data.values["activeSession"]?["customDay"] == c.after["session"]?["customDay"], label)
            case "recovery":
                data.saveRecovery(RecoveryEntry(date: c.today, sleep: c.args["sleep"]!.integer!, energy: c.args["energy"]!.integer!,
                                                stress: c.args["stress"]!.integer!, note: c.args["note"]?.string))
            default: Issue.record("Unbekannt: \(c.kind)")
            }

            for (key, value) in try #require(c.after["meta"]?.object) {
                // Die Web-App friert die Serie immer mit 0 ein, weil sie zuerst «pausiert» setzt und dann rechnet.
                if key == "streakFrozenAt", ["sick", "holiday"].contains(c.kind) {
                    #expect(value == 0 && data.meta[key]?.integer == c.streak, label)
                // Beim Löschen räumt die App auch die Einplanung auf. Beides wirkt gleich.
                } else if key == "templateSchedule", c.kind == "delete" {
                    #expect(data.customPlan(for: "d1") == nil, label)
                } else if key == "templateSchedule", c.kind == "savePlan" {
                    #expect(data.customPlan(for: "d1") != nil && value["d1"] != nil, label) // Neue Kennungen enthalten die Uhrzeit.
                } else if key == "sickDays" {
                    #expect(Set(data.meta[key]?.array ?? []) == Set(value.array ?? []), label)
                } else { #expect(data.meta[key] == value, "Fall \(i), \(c.kind), \(key)") }
            }
            if c.kind == "resume" { #expect(data.pauseReason == nil && data.meta["sickStart"] == nil, label) }
            // Erst das Öffnen des Wochenplans füllt in der Web-App leere Tage. Nicht verlangte Tage bleiben hier leer.
            let mine = plans(data.coach["weekPlans"]), web = plans(c.after["weekPlans"])
            let wasRefused = c.kind == "reserve" && c.message != nil
            for (id, entry) in mine where !wasRefused { #expect(web[id].map { without($0, "extra") } == without(entry, "extra"), "Fall \(i), \(c.kind), \(id)") }
            if ["week", "reserve", "move"].contains(c.kind) && c.message != MoveError.invalidTarget.rawValue {
                let schedule = Schedule(sessions: (c.after["weekPlans"]?.array ?? []).compactMap(PlannedSession.init(json:)))
                for offset in -7...30 {
                    let phase = data.program(today: c.today).phase
                    #expect(data.schedule.activity(on: c.today + offset, phase: phase) == schedule.activity(on: c.today + offset, phase: phase), label)
                }
            }
            #expect(data.coach["scheduleChanges"]?.array ?? [] == c.after["changes"]?.array ?? [], label)
            #expect(data[.painLog].map { without($0, "id", "createdAt") } == (c.after["painLog"]?.array ?? []).map { without($0, "id", "createdAt") }, label)
            #expect(data.coach["blockedExercises"] == c.after["blocked"], label)
            #expect(data[.recovery] == c.after["recovery"]?.array, label)
            let isNew = ["savePlan", "saveTemplate"].contains(c.kind)
            #expect(data[.templates].map { isNew ? without($0, "id") : $0 } == (c.after["templates"]?.array ?? []).map { isNew ? without($0, "id") : $0 }, label)
            checked[c.kind, default: 0] += 1
        }
        #expect(checked.count == 16 && checked.values.allSatisfy { $0 == 8 })
    }

    @Test func sickDaysCountOnceAndOnlyWhileSick() {
        var data = AppData(startingOn: monday)
        let end = data.program(today: monday).phaseEnd
        data.pauseStreak(.sick, from: monday + -1, today: monday)
        data.extendPhaseForSickness(today: monday)
        #expect(data.program(today: monday).phaseEnd == end + 2)
        data.extendPhaseForSickness(today: monday + 3)
        #expect(data.program(today: monday).phaseEnd == end + 5 && data.pauseReason == .sick)
        data.resumeStreak()
        data.extendPhaseForSickness(today: monday + 9)
        #expect(data.program(today: monday).phaseEnd == end + 5)
    }

    @Test func pausingKeepsTheRealStreak() {
        var data = AppData(startingOn: monday)
        data[.cardio] = [["date": "2027-01-04", "type": "walking", "time": 30], ["date": "2027-01-05", "type": "walking", "time": 30]]
        data.pauseStreak(.holiday, from: monday + 1, today: monday + 1)
        #expect(data.consistency(today: monday + 9).streak == 2)
    }

    @Test func editingKeepsUnknownPlanFields() {
        var data = AppData(startingOn: monday)
        let foreign: JSONValue = ["id": "2027-02-01-primary", "date": "2027-02-01", "slot": "primary", "type": "d1", "minutes": 50, "extra": "bleibt"]
        data[.weekPlans] = [foreign, ["id": "unlesbar"]]
        data.saveWeek(data.weekPlan(of: monday, today: monday))
        #expect(data[.weekPlans].contains(foreign) && data[.weekPlans].contains(["id": "unlesbar"]) && data[.weekPlans].count == 9)
    }

    @Test func reserveNeverOverwritesTheStandardPlan() {
        var data = AppData(startingOn: monday)
        #expect(throws: ReserveError.occupied) { try data.reserve(monday, for: "d2", today: monday) }
        #expect(data[.weekPlans].isEmpty)
    }

    @Test func changedWorkoutCanBecomeTheStandard() throws {
        var data = AppData(startingOn: monday)
        try data.startWorkout(dayID: "d1", at: .now, today: monday)
        var workout = data.activeWorkout!
        while workout.draft.exercises.count > 1 { try workout.draft.removeExercise(at: 1) }
        #expect(throws: DraftError.lastExercise) { try workout.draft.removeExercise(at: 0) }
        workout.draft.exercises[0].sets = [DraftSet(weight: 16, amount: 10, isDone: true)]
        data.activeWorkout = workout
        let summary = try data.finishWorkout(at: .now, today: monday), changed = try #require(summary.changedPlan)
        #expect(summary.volumeChange == nil)
        data.saveStandardPlan(changed, at: .now, today: monday)
        #expect(data.customPlan(for: "d1")?.map(\.name) == [changed.exercises[0].definition.name])
        #expect(data.workoutTemplates.first?.scheduledDay == "d1")

        // Unverändert wiederholt: kein Angebot mehr, dafür der Vergleich mit dem letzten Mal.
        try data.startWorkout(dayID: "d1", at: .now, today: monday + 7)
        workout = data.activeWorkout!
        workout.draft.exercises[0].sets = [DraftSet(weight: 20.5, amount: 10, isDone: true)]
        data.activeWorkout = workout
        let second = try data.finishWorkout(at: .now, today: monday + 7)
        #expect(second.changedPlan == nil && second.recordCount == 1)
        #expect(abs(try #require(second.volumeChange) - 0.28125) < 1e-9)
        #expect(second.previousBests[changed.exercises[0].definition.name]?.weight == 16)
        let id = try #require(data.workoutTemplates.first?.id)
        data.deleteTemplate(id)
        #expect(data.customPlan(for: "d1") == nil)
    }

    @Test func holdBlocksTemplates() {
        var data = AppData(startingOn: monday)
        data[.templates] = [["id": "t1", "name": "A", "exercises": [["name": "Goblet Squat"]]]]
        data.logPain(PainReport(date: monday, score: 0, neurological: true, createdAt: "2027-01-04T10:00:00.000Z"), id: "b", now: 0)
        #expect(throws: DraftError.onHold) { try data.startTemplate("t1", at: .now, today: monday) }
    }
}
