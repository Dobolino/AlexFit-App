import Foundation
import Testing
@testable import AlexFitCore

/// Cardio-Protokoll, Messungen, Verlauf und Auswertungen, verglichen mit der echten Web-App. Alle Daten sind erfunden.
@Suite struct ProgressTests {
    struct Case: Decodable { let kind: String, today: Day, input: JSONValue, args: JSONValue, after: JSONValue, message: String?, due: Bool? }
    static let cases: [Case] = {
        let url = Bundle.module.url(forResource: "web-progress", withExtension: "json")!
        return try! JSONDecoder().decode([Case].self, from: Data(contentsOf: url))
    }()
    let zone = TimeZone(identifier: "Europe/Zurich")!

    private func cases(_ kind: String) throws -> [(Int, Case, AppData)] {
        let names = ["af_history": "history", "af_weights": "weights", "af_cardio": "cardio", "af_recovery": "recovery", "af_photos": "photos",
                     "af_templates": "templates", "af_meta": "meta", "af_coach": "coach"]
        let found = try Self.cases.enumerated().filter { $0.element.kind == kind }.map { index, c in
            (index, c, AppData(values: Dictionary(uniqueKeysWithValues: try #require(c.input.object).map { (names[$0.key]!, $0.value) })))
        }
        try #require(!found.isEmpty)
        return found
    }
    private func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)).rounded(rule: .toNearestOrAwayFromZero).locale(Locale(identifier: "de_CH")))
    }
    /// Entfernt Angaben, die nur die Web-App kennt, und leere Notizen.
    private func plain(_ list: JSONValue) -> [JSONValue] {
        (list.array ?? []).map { entry in
            var entry = entry
            for key in ["id", "energySource", "kcalMode", "kcal"] { entry[key] = nil }
            if entry["note"] == "" { entry["note"] = nil }
            if let note = entry["note"]?.string { entry["note"] = .string(note.trimmingCharacters(in: .whitespaces)) }
            return entry
        }
    }

    @Test func addingAndEditingCardioMatchesWebApp() throws {
        var results: [String: Int] = [:]
        for kind in ["add", "edit"] {
            for (i, c, start) in try cases(kind) {
                var data = start
                let a = c.args, old = data[.cardio].first { $0["id"] == a["id"] }
                var entry = old.flatMap(CardioEntry.init(json:)) ?? CardioEntry(type: CardioType(rawValue: a["type"]!.string!)!, date: c.today, minutes: 0)
                entry.date = a["date"]!.day!
                entry.minutes = CardioEntry.minutes(hours: a["h"]!.integer!, minutes: a["m"]!.integer!, seconds: a["s"]!.integer!)
                entry.km = a["dist"]?.number; entry.meters = a["meters"]?.number; entry.heartRate = a["hr"]?.number; entry.note = a["note"]!.string!
                if kind == "add" { entry.intensity = a["intensity"]?.string.flatMap(CardioEntry.Intensity.init) }
                do throws(CardioError) {
                    try data.saveCardio(entry, replacing: old, id: "neu")
                    #expect(c.message?.contains("espeichert") == true, "Fall \(i)")
                    results["ok", default: 0] += 1
                } catch {
                    #expect(data == start)
                    #expect(c.message == error.rawValue || (error == .noTime && c.message?.contains("Zeit") == true), "Fall \(i) \(error)")
                    results[error.rawValue, default: 0] += 1
                }
                #expect(plain(.array(data[.cardio])) == plain(c.after), "Fall \(i), \(kind)")
            }
        }
        #expect(results.count == 3, "\(results)")
    }

    @Test func savedTimerMatchesWebApp() throws {
        for (i, c, start) in try cases("live") {
            var data = start
            let a = c.args, begin = a["start"]!.integer!
            let intervals = a["mode"] == "free" ? nil : CardioSession.Intervals(workSeconds: 45, restSeconds: 15, rounds: 12)
            var session = CardioSession(type: CardioType(rawValue: a["type"]!.string!)!, intervals: intervals, at: begin)
            data.activeCardio = session
            #expect(throws: CardioError.notFinished) { try data.saveCardioSession(intensity: nil, note: "") }
            session.finish(at: begin + a["elapsed"]!.integer!)
            data.activeCardio = session
            let count = data[.cardio].count
            try data.saveCardioSession(intensity: a["intensity"]?.string.flatMap(CardioEntry.Intensity.init), note: a["note"]!.string!, timeZone: zone)
            #expect(data.activeCardio == nil && data[.cardio].count == count + 1, "Fall \(i)")
            // Die Uhrzeiten für Apple Health gibt es nur auf dem iPhone.
            let saved = data[.cardio].filter { $0["source"] == "live-timer" }.map { var entry = $0; entry["ios"] = nil; return entry }
            #expect(plain(.array(saved)) == plain(c.after), "Fall \(i)")
            // Derselbe Timer erzeugt keinen zweiten Eintrag.
            data.activeCardio = session
            try data.saveCardioSession(intensity: nil, note: "")
            #expect(data[.cardio].count == count + 1)
        }
    }

    @Test func measurementsAndCheckInMatchWebApp() throws {
        for (i, c, start) in try cases("weight") {
            var data = start
            do throws(BodyError) {
                try data.saveWeight(WeightEntry(date: c.args["date"]!.day!, kg: c.args["kg"]!.number!, bodyFat: c.args["bf"]?.number), note: c.args["note"]!.string!)
                #expect(plain(.array(data[.weights])) == plain(c.after), "Fall \(i)")
            } catch { #expect(c.message?.contains("gültiges Gewicht") == true && data == start, "Fall \(i)") }
        }
        for (i, c, start) in try cases("waist") {
            var data = start
            try data.saveWaist(WaistEntry(date: c.args["date"]!.day!, cm: c.args["cm"]!.number!))
            #expect(JSONValue.array(data[.measurements]) == c.after, "Fall \(i)")
        }
        var done = 0
        for (i, c, start) in try cases("checkin") {
            var data = start
            #expect(data.isCheckInDue(today: c.today) == c.due, "Fall \(i)")
            do throws(BodyError) { try data.completeCheckIn(today: c.today); done += 1 } catch { #expect(error == .tooFewWeights) }
            #expect(JSONValue.array(data[.checkins]) == c.after, "Fall \(i)")
        }
        #expect(done > 0)
    }

    @Test func trainingLogMatchesWebApp() throws {
        var sets = 0
        for (i, c, data) in try cases("log") {
            let log = data.trainingLog(today: c.today, timeZone: zone), web = c.after.array!
            try #require(log.count == web.count, "Fall \(i)")
            for (n, (entry, w)) in zip(log, web).enumerated() {
                let label: Comment = "Fall \(i), Eintrag \(n)"
                #expect(entry.index == w["sequence"]?.integer && (entry.startedAt != nil) == w["hasTime"]?.bool, label)
                #expect(entry.isCardio == (w["kind"] == "cardio") && entry.status.rawValue == w["status"]?.string && entry.note == w["note"]?.string, label)
                #expect(entry.seconds == w["durationSeconds"]?.number, label)
                guard entry.source == .history else { continue }
                #expect(entry.title == w["title"]?.string && entry.done == w["done"]?.number && entry.planned == w["planned"]?.number && entry.volume == w["volume"]?.number, label)
                for (exercise, e) in zip(entry.exercises, w["exercises"]!.array!) {
                    #expect(exercise.name == e["name"]?.string && exercise.basis.rawValue == e["basisLabel"]?.string && exercise.planned == e["planned"]?.number, label)
                    try #require(exercise.sets.count == e["sets"]?.array?.count, label)
                    for (set, s) in zip(exercise.sets, e["sets"]!.array!) {
                        let weight = set.weight.map { "\(number($0)) kg" }
                        let load = set.isBodyweight ? "Körpergewicht" + ((set.weight ?? 0) > 0 ? " + \(weight!)" : "") : weight ?? "Last nicht hinterlegt"
                        let value = set.amount.map { number($0) + (set.isTime ? " s" : " Wdh") } ?? (set.isTime ? "Zeit fehlt" : "Wiederholungen fehlen")
                        let extra = [set.rpe.map { "RPE \(number($0))" }, set.drops.isEmpty ? nil : "Dropsatz: \(set.drops.map(number).joined(separator: " + ")) Wdh"]
                        #expect(load == s["load"]?.string && value == s["value"]?.string && set.isRecord == s["pr"]?.bool, label)
                        #expect(extra.compactMap { $0 }.joined(separator: " · ") == s["extra"]?.string, label)
                        sets += 1
                    }
                }
            }
        }
        #expect(sets > 20)
    }

    @Test func statisticsMatchWebApp() throws {
        for (i, c, data) in try cases("stats") {
            let mine = Dictionary(uniqueKeysWithValues: data.setsPerMuscle(today: c.today).map { ($0.muscle, $0.sets) })
            let web = c.after["muscles"]!.array!.map { $0.string!.components(separatedBy: ": ") }
            #expect(mine == Dictionary(uniqueKeysWithValues: web.map { ($0[0], Int($0[1].replacing(" Sätze", with: ""))!) }), "Fall \(i)")
            let series = data.exerciseSeries(today: c.today), best = c.after["best"]!.array!
            #expect(series.count == best.count, "Fall \(i)")
            for row in best {
                let name = row.array![0].string!, text = row.array![1].string!
                let one = try #require(series.first { $0.name == name || ExerciseCatalog.shared.displayName($0.name) == name }, "\(name)")
                let unit = switch one.measure { case .weight: "kg pro Hantel"; case .reps: "Wiederholungen"; case .seconds: "Sekunden" }
                let value = one.best == one.best.rounded() ? "\(Int(one.best))" : "\(one.best)"
                #expect(text == "Bestwert: \(value) \(unit)", "Fall \(i) \(name)")
            }
        }
        for (i, c, data) in try cases("month") {
            let totals = data.totals(inMonthOf: c.today.month(adding: -c.args["back"]!.integer!))
            #expect([Double(totals.strength), Double(totals.cardio), totals.minutes] == c.after.array!.map { $0.number! }, "Fall \(i)")
        }
    }

    // MARK: Eigene Regeln

    @Test func calendarShowsWhatHappenedAndWhatIsPlanned() {
        let today = day("2027-02-10")
        var data = AppData(startingOn: day("2027-02-01"))
        data[.history] = [["id": "a", "date": "2027-02-01", "dayId": "d1", "name": "Oberkörper A", "exercises": []]]
        data[.cardio] = [["date": "2027-02-01", "type": "walking", "time": 20], ["date": "2027-02-06", "type": "cycling", "time": 60]]
        data.meta["graceSkipsByMonth"] = ["2027-02": ["2027-02-02"]]
        let month = data.calendarMonth(of: today, today: today)
        #expect(month.count == 28 && month[0].day == day("2027-02-01"))
        #expect(month[0].state == .strength(dayID: "d1") && month[0].hasCardio && month[1].state == .skipped && month[5].state == .cardio)
        #expect(month[2].state == .open && month[9].state == .planned && month[10].state == .open)
        #expect(day("2027-01-31").month(adding: 1) == day("2027-02-01") && day("2027-01-05").month(adding: -1) == day("2026-12-01"))
        #expect(day("2028-02-15").daysInMonth == 29 && day("2026-12-31").month(adding: 14) == day("2028-02-01"))
    }

    @Test func paceAndSpeedNeedADistance() {
        let run = CardioEntry(type: .jogging, date: day("2027-01-04"), minutes: 30, km: 5)
        #expect(run.speed == 10 && run.pace == 360)
        let row = CardioEntry(type: .rowing, date: day("2027-01-04"), minutes: 20, meters: 5000)
        #expect(abs((row.pace ?? 0) - 120) < 1e-9 && abs((row.speed ?? 0) - 15) < 1e-9)
        #expect(CardioEntry(type: .jogging, date: day("2027-01-04"), minutes: 30).pace == nil)
        #expect(CardioStats(.jogging, [run, CardioEntry(type: .jogging, date: day("2027-01-02"), minutes: 10)]).average == 360)
        #expect(CardioStats(.jogging, [run]).entries.count == 1 && CardioStats(.rowing, [run]).average == nil)
    }

    @Test func interruptedSessionKeepsItsLastState() throws {
        var session = CardioSession(type: .rowing, intervals: .init(workSeconds: 60, restSeconds: 30, rounds: 3), at: 1000)
        session.sync(at: 31_000)
        var restored = try JSONDecoder().decode(CardioSession.self, from: JSONEncoder().encode(session))
        #expect(restored.lastSync == 31_000 && restored.startedAt == 1000)
        restored.pauseAtLastSync()
        #expect(restored.status == .paused && restored.elapsedMs == 30_000 && restored.remainingMs == 30_000)
        session.sync(at: 71_000)
        #expect(session.phase == .rest && session.elapsedMs == 70_000)
    }

    @Test func weightsKeepUnknownFieldsAndOneValuePerDay() throws {
        var data = AppData(startingOn: day("2027-01-04"))
        data[.weights] = [["date": "2027-01-04", "kg": 80, "muscle": 40]]
        try data.saveWeight(WeightEntry(date: day("2027-01-04"), kg: 79.5, bodyFat: 20), note: "")
        #expect(data[.weights].count == 1 && data[.weights][0]["muscle"] == 40 && data.weights[0].kg == 79.5)
        #expect(throws: BodyError.bodyFat) { try data.saveWeight(WeightEntry(date: day("2027-01-05"), kg: 80, bodyFat: 70), note: "") }
        try data.setWeightGoal(start: 90, goal: 80)
        #expect(data.weightGoal?.fraction(at: 85) == 0.5 && data.weightGoal?.fraction(at: 95) == 0 && WeightGoal(start: 80, goal: 80).fraction(at: 80) == nil)
        data.deleteWeight(data.weights[0])
        #expect(data[.weights].isEmpty)
        #expect(data.coachReport(today: day("2027-01-05")) { $0 }.contains("Gewichtstrend: noch zu wenig Daten"))
    }
}
