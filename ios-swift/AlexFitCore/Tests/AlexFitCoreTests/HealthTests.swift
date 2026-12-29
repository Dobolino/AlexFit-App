import Foundation
import Testing
@testable import AlexFitCore

/// Was in Apple Health kommt und was nicht. Alle Daten sind erfunden.
@Suite struct HealthTests {
    let zone = TimeZone(identifier: "Europe/Zurich")!
    let today = day("2026-03-02")
    /// 2. März 2026, 08:00 in Zürich.
    let morning = Date(timeIntervalSince1970: 1_772_434_800)
    var ms: Int { Int(morning.timeIntervalSince1970 * 1000) }

    private func timed(_ type: CardioType = .cycling, _ steps: (inout CardioSession, Int) -> Void) throws -> AppData {
        var data = AppData(startingOn: today), session = CardioSession(type: type, at: ms)
        steps(&session, ms)
        data.activeCardio = session
        try data.saveCardioSession(km: type == .rowing ? nil : 10, meters: type == .rowing ? 2000 : nil, intensity: nil, note: "", timeZone: zone)
        return data
    }

    @Test func cardioKeepsRealTimesAndPauses() throws {
        let data = try timed { session, t in
            session.pause(at: t + 600_000); session.resume(at: t + 900_000)
            session.pause(at: t + 1_200_000); session.finish(at: t + 5_000_000)
        }
        let item = try #require(data.healthItems(timeZone: zone).first)
        // Die Pause am Schluss gehört nicht zum Training.
        #expect(item.start == morning && item.end == morning + 1200 && item.pauses == [DateInterval(start: morning + 600, end: morning + 900)])
        #expect(item.activeParts == [DateInterval(start: morning, end: morning + 600), DateInterval(start: morning + 900, end: morning + 1200)])
        #expect(item.content == .cardio(.cycling, meters: 10_000) && item.isWorkout && data.cardioEntries[0].minutes == 15)
        let rowing = try timed(.rowing) { $0.finish(at: $1 + 480_000) }
        #expect(rowing.healthItems(timeZone: zone).first?.content == .cardio(.rowing, meters: 2000))
    }

    @Test func intervalsEndWithTheLastPhase() throws {
        var session = CardioSession(type: .hiit, intervals: .init(workSeconds: 30, restSeconds: 10, rounds: 3), at: ms)
        session.pause(at: ms + 20_000); session.skip(at: ms + 25_000); session.resume(at: ms + 40_000)
        session.sync(at: ms + 900_000)
        #expect(session.status == .finished && session.endedAt == ms + 40_000 + 10_000 + 30_000 + 10_000 + 30_000)
        #expect(session.pauses == [[ms + 20_000, ms + 40_000]] && session.elapsedMs == 100_000)
    }

    @Test func editsKeepTheEntryUntilTimesNoLongerFit() throws {
        var data = try timed { $0.finish(at: $1 + 1_800_000) }
        let before = try #require(data.healthItems(timeZone: zone).first)
        func edit(_ change: (inout CardioEntry) -> Void) throws {
            let raw = data[.cardio][0]
            var entry = data.cardioEntries[0]
            change(&entry)
            try data.saveCardio(entry, replacing: raw, id: "x")
        }
        try edit { $0.note = "Regen" }
        #expect(data.healthItems(timeZone: zone).first?.fingerprint == before.fingerprint)
        try edit { $0.km = 12 }
        let after = try #require(data.healthItems(timeZone: zone).first)
        #expect(after.id == before.id && after.fingerprint != before.fingerprint)
        try edit { $0.minutes = 45 }
        #expect(data.healthItems(timeZone: zone).isEmpty && HealthItem.workout(data[.cardio][0], from: .cardio, timeZone: zone) == .failure(.changed))
        try edit { $0.minutes = 30; $0.date = $0.date + -1 }
        #expect(HealthItem.workout(data[.cardio][0], from: .cardio, timeZone: zone) == .failure(.changed))
    }

    @Test func manualCardioHasNoTime() throws {
        var data = AppData(startingOn: today)
        try data.saveCardio(CardioEntry(type: .jogging, date: today, minutes: 30, km: 5), id: "a")
        #expect(data.healthItems(timeZone: zone).isEmpty && HealthItem.workout(data[.cardio][0], from: .cardio) == .failure(.noTime))
    }

    @Test func strengthWorkoutsNeedBeginEndAndPauses() throws {
        var data = AppData(startingOn: today)
        try data.startWorkout(dayID: "d1", at: morning, today: today)
        let start = morning.timeIntervalSince1970 * 1000
        data.activeWorkout?.pause(at: start + 600_000)
        // Auch nach dem Speichern und Laden ist der Beginn der Pause bekannt.
        #expect(data.activeWorkout?.pausedAt == start + 600_000)
        data.activeWorkout?.resume(at: start + 700_000)
        data.activeWorkout?.draft.exercises[0].sets[0] = DraftSet(weight: 10, amount: 10, rpe: 7, isDone: true)
        let context = data.workoutContext(today: today)
        #expect(context.blocked.isEmpty == false)
        try data.finishWorkout(at: morning + 1800, today: today)
        let item = try HealthItem.workout(data[.history][0], from: .history, timeZone: zone).get()
        #expect(item.start == morning && item.end == morning + 1800 && item.pauses == [DateInterval(start: morning + 600, end: morning + 700)])
        #expect(item.content == .strength(name: data[.history][0]["name"]!.string!))
        #expect(data[.history][0]["durationSeconds"]?.number == 1700)

        // Einheiten der Web-App: Beginn und Ende genügen nur, wenn keine Pause fehlt.
        var old: JSONValue = ["id": "h1", "date": "2026-03-02", "name": "Test", "startedAt": "2026-03-02T07:00:00.000Z", "endedAt": "2026-03-02T07:30:00.000Z", "durationSeconds": 1800]
        #expect(try HealthItem.workout(old, from: .history).get().end == morning + 1800)
        old["durationSeconds"] = 1500
        #expect(HealthItem.workout(old, from: .history) == .failure(.unknownPauses))
        old["startedAt"] = nil
        #expect(HealthItem.workout(old, from: .history) == .failure(.noTime))
    }

    @Test func damagedTimesAreIgnored() {
        let good: JSONValue = ["start": 1000, "end": 9000, "pauses": [[2000, 3000]]]
        #expect(ClockTimes(json: good)?.activeSeconds == 7)
        for pauses: JSONValue in [[[3000, 2000]], [[500, 2000]], [[8000, 9500]], [[2000, 4000], [3000, 5000]], [[2000]]] {
            #expect(ClockTimes(json: ["start": 1000, "end": 9000, "pauses": pauses]) == nil)
        }
        #expect(ClockTimes(json: ["start": 9000, "end": 1000]) == nil)
    }

    @Test func weightOnlyWithTheTimeItWasEntered() throws {
        var data = AppData(startingOn: today)
        try data.saveWeight(WeightEntry(date: today, kg: 80, bodyFat: 20), note: "", at: morning, timeZone: zone)
        try data.saveWeight(WeightEntry(date: today + -1, kg: 80.5), note: "", at: morning, timeZone: zone)
        #expect(data.healthItems(timeZone: zone).map(\.id) == ["weight-2026-03-02", "bodyfat-2026-03-02"])
        // Eine spätere Korrektur behält die Uhrzeit der Messung.
        try data.saveWeight(WeightEntry(date: today, kg: 79.8), note: "", at: morning + 3600, timeZone: zone)
        let items = data.healthItems(timeZone: zone)
        #expect(items.count == 1 && items[0].start == morning && items[0].content == .weight(kg: 79.8))
    }

    @Test func foreignWeightsNeverReplaceOwnOnes() throws {
        var data = AppData(startingOn: today)
        try data.saveWeight(WeightEntry(date: today, kg: 80), note: "", at: morning, timeZone: zone)
        let found = [
            ForeignWeight(date: morning, kg: 81, bodyFat: nil, source: "Waage"), ForeignWeight(date: morning + -86_400, kg: 80.123, bodyFat: 21.04, source: "Waage"),
            ForeignWeight(date: morning + -80_000, kg: 80.4, bodyFat: nil, source: "Waage"), ForeignWeight(date: morning + -200_000, kg: 8, bodyFat: nil, source: "Waage"),
        ]
        let new = data.newWeights(found, timeZone: zone)
        #expect(new.map(\.kg) == [80.4])
        for weight in found { try data.adopt(weight, timeZone: zone) }
        #expect(data.weights.map(\.kg) == [80.12, 80] && data.weights[0].bodyFat == 21 && data[.weights][0].healthSource == "Waage")
        // Übernommene Werte gehen nicht zurück an Apple Health.
        #expect(HealthItem.body(data[.weights][0], timeZone: zone) == .failure(.fromHealth) && data.healthItems(timeZone: zone).count == 1)
        #expect(data.newWeights(found, timeZone: zone).isEmpty)
    }

    @Test func foreignWorkoutsAreAdoptedOnce() throws {
        var data = AppData(startingOn: today)
        let ride = ForeignWorkout(id: "A", type: .cycling, start: morning, seconds: 3601, meters: 20_004, heartRate: 131.6, source: "Uhr")
        let row = ForeignWorkout(id: "B", type: .rowing, start: morning + 9000, seconds: 600, meters: 2100.4, heartRate: nil, source: "Uhr")
        #expect(data.newWorkouts([ride, row], timeZone: zone).map(\.isKnown) == [false, false])
        data.adopt(ride, timeZone: zone); data.adopt(ride, timeZone: zone); data.adopt(row, timeZone: zone)
        #expect(data.cardioEntries.count == 2 && data.cardioEntries[0].km == 20 && data.cardioEntries[0].meters == nil && data.cardioEntries[0].heartRate == 132)
        #expect(data.cardioEntries[1].meters == 2100 && data.cardioEntries[1].km == nil && data.cardioEntries[1].heartRate == nil)
        #expect(data.newWorkouts([ride], timeZone: zone).isEmpty && data.healthItems(timeZone: zone).isEmpty)
        let second = ForeignWorkout(id: "C", type: .cycling, start: morning + 7200, seconds: 900, meters: nil, heartRate: nil, source: "Uhr")
        #expect(data.newWorkouts([second], timeZone: zone).first?.isKnown == true)
    }
}
