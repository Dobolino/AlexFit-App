import AlexFitCore
import Foundation
import HealthKit
import Testing
@testable import AlexFit

/// Ersatz für Mitteilungen, Wecker und Live-Aktivität. Merkt sich den letzten Stand.
@MainActor
final class FakeSignals: SignalGateway {
    var notifies: Bool?, notifyAnswer = true, alarms: Bool?, alarmAnswer = true, alarmWorks = true
    var questions: [String] = []
    var notes: [SignalGroup: [SignalNote]] = [:]
    var alarm: SignalNote?
    var activity: TrainingActivity?, state: TrainingActivity.ContentState?, mayStart = false, shows = 0
    var awake: HKWorkoutActivityType?

    func mayNotify() async -> Bool? { notifies }
    func askToNotify() async -> Bool { questions.append("notify"); notifies = notifyAnswer; return notifyAnswer }
    func replace(_ group: SignalGroup, with notes: [SignalNote]) async { self.notes[group] = notes }
    func clearShown(_ group: SignalGroup) {}
    var mayAlarm: Bool? { alarms }
    func askToAlarm() async -> Bool { questions.append("alarm"); alarms = alarmAnswer; return alarmAnswer }
    func setAlarm(_ note: SignalNote?) async -> Bool { alarm = alarmWorks ? note : nil; return alarm != nil }
    func show(_ activity: TrainingActivity?, _ state: TrainingActivity.ContentState?, mayStart: Bool) async {
        self.activity = activity; self.state = state; self.mayStart = mayStart; shows += 1
    }
    func keepAwake(_ type: HKWorkoutActivityType?) -> Bool { awake = type; return type != nil }
}

/// Mitteilungen, Live-Aktivität, Widget und Kurzbefehle. Alle Daten sind erfunden.
@MainActor
@Suite final class SignalTests {
    let directory = FileManager.default.temporaryDirectory.appending(path: "AlexFitSignals-\(UUID().uuidString)")
    let suite = "AlexFitTests-\(UUID().uuidString)"
    private let fake = FakeSignals(), health = FakeHealth()
    let today = Day(.now)
    let first = SetPosition(exercise: 0, set: 0)

    deinit {
        try? FileManager.default.removeItem(at: directory)
        UserDefaults().removePersistentDomain(forName: suite)
    }

    private func makeState() throws -> AppState {
        try AppState(storeURL: directory.appending(path: "Test.store"), gateway: health, signals: fake, defaults: UserDefaults(suiteName: suite)!, saveWidget: { _ in })
    }
    /// Training mit einem erledigten Satz, also in der Pause.
    private func resting(_ state: AppState) throws {
        #expect(state.workout.start(dayID: "d1", today: today) == nil)
        state.workout.updateSet(first) { $0.weight = 16; $0.amount = 10 }
        state.workout.toggleSet(first)
        #expect(state.workout.rest != nil)
    }

    @Test func nothingIsAskedOrSentWithoutBeingTurnedOn() async throws {
        let state = try makeState()
        try resting(state)
        state.signals.setActive(false)
        await state.signals.settlePlan()
        #expect(fake.questions.isEmpty && fake.alarm == nil && fake.awake == nil)
        #expect(fake.notes.values.allSatisfy { $0.isEmpty })
    }

    @Test func alarmComesOnlyWhileTheAppIsHidden() async throws {
        let state = try makeState()
        await state.signals.setRest(.alarm)
        #expect(fake.questions == ["alarm"] && state.signals.settings.rest == .alarm)
        try resting(state)
        await state.signals.settle()
        #expect(fake.alarm == nil)

        state.signals.setActive(false)
        await state.signals.settle()
        let end = try #require(state.workout.rest?.upperBound)
        #expect(fake.alarm?.at == end && fake.alarm?.body.contains("Satz 2 von") == true && fake.notes[.rest] == [])
        // Verlängern auf dem Sperrbildschirm verschiebt den Wecker, Weiter löscht ihn.
        await state.signals.perform(.extendRest)
        #expect(fake.alarm?.at == end.addingTimeInterval(30))
        await state.signals.perform(.skipRest)
        #expect(fake.alarm == nil && state.workout.rest == nil)
        state.signals.setActive(true)
        await state.signals.settle()
        #expect(fake.alarm == nil)
    }

    @Test func ringingAlarmSurvivesTheCleanup() async throws {
        let state = try makeState()
        await state.signals.setRest(.alarm)
        try resting(state)
        try state.store.update { data in
            var workout = data.activeWorkout!
            workout.startRest(seconds: 1, at: Date.now.timeIntervalSince1970 * 1000)
            data.activeWorkout = workout
        }
        state.signals.setActive(false)
        await state.signals.settle()
        #expect(fake.alarm != nil)
        await state.workout.waitForRestEnd()
        await state.signals.settle()
        #expect(state.workout.workout?.restEndsAt == nil && fake.alarm != nil)
        // Beim Öffnen von AlexFit verstummt er.
        state.signals.setActive(true)
        await state.signals.settle()
        #expect(fake.alarm == nil)
    }

    @Test func missingPermissionsFallBack() async throws {
        fake.alarmAnswer = false
        let state = try makeState()
        await state.signals.setRest(.alarm)
        #expect(fake.questions == ["alarm", "notify"] && state.signals.settings.rest == .notification && state.signals.message != nil)
        try resting(state)
        state.signals.setActive(false)
        await state.signals.settle()
        #expect(fake.alarm == nil && fake.notes[.rest]?.count == 1)

        // Erlaubt, aber iOS nimmt den Wecker nicht an.
        fake.alarms = true; fake.alarmWorks = false
        await state.signals.setRest(.alarm)
        await state.signals.settle()
        #expect(fake.alarm == nil && fake.notes[.rest]?.count == 1)

        fake.notifies = false
        await state.signals.setIntervals(true)
        await state.signals.setReminder(1, isOn: true)
        #expect(!state.signals.settings.intervals && state.signals.settings.reminders.isEmpty && state.signals.notificationsDenied)
        #expect(fake.questions == ["alarm", "notify"])
    }

    @Test func intervalsArePlannedAndRemoved() async throws {
        let state = try makeState()
        await state.signals.setIntervals(true)
        state.cardio.start(.rowing, intervals: .init(workSeconds: 60, restSeconds: 30, rounds: 3))
        await state.signals.settle()
        let notes = try #require(fake.notes[.interval]), start = Date(milliseconds: Double(state.cardio.session!.startedAt))
        #expect(notes.map(\.title) == ["Erholung", "Belastung", "Erholung", "Belastung", "Geschafft"])
        #expect(notes.map { $0.at.timeIntervalSince(start) } == [60, 90, 150, 180, 240])
        state.cardio.pause()
        await state.signals.settle()
        #expect(fake.notes[.interval] == [])
        state.cardio.resume()
        await state.signals.settle()
        #expect(fake.notes[.interval]?.count == 5)
        state.cardio.discard()
        await state.signals.settle()
        #expect(fake.notes[.interval] == [] && fake.activity == nil)
    }

    @Test func longIntervalPlansKeepTheEnd() {
        let session = CardioSession(type: .hiit, intervals: .init(workSeconds: 20, restSeconds: 10, rounds: 100), at: 0)
        let notes = SignalFaces.notes(session)
        #expect(notes.count == 42 && notes.last?.title == "Geschafft" && notes.last?.at == Date(milliseconds: 2_990_000))
    }

    @Test func sessionKeepsIntervalsAwake() async throws {
        let state = try makeState()
        health.allowed = false
        await state.signals.setStaysAwake(true)
        #expect(!state.signals.settings.staysAwake && state.signals.message != nil)
        health.allowed = true
        await state.signals.setStaysAwake(true)
        // Das automatische Sichern schaltet sich dadurch nicht ein.
        #expect(state.signals.settings.staysAwake && !state.health.isOn(.workouts))
        state.cardio.start(.cycling, intervals: nil)
        #expect(fake.awake == nil)
        state.cardio.discard()
        state.cardio.start(.cycling, intervals: .init(workSeconds: 60, restSeconds: 30, rounds: 3))
        #expect(fake.awake == .cycling)
        // In der Pause bleibt die Sitzung bestehen, am Ende nicht.
        state.cardio.pause()
        #expect(fake.awake == .cycling)
        state.cardio.discard()
        #expect(fake.awake == nil)
    }

    // MARK: Live-Aktivität

    @Test func activityFollowsTheWorkout() async throws {
        let state = try makeState()
        #expect(state.workout.start(dayID: "d1", today: today) == nil)
        state.workout.updateSet(first) { $0.weight = nil; $0.amount = nil }
        await state.signals.settle()
        // Ohne Werte gibt es nichts zu erledigen.
        #expect(fake.activity?.kind == .strength && fake.state?.now.actions == [] && fake.mayStart)
        state.workout.updateSet(first) { $0.weight = 16; $0.amount = 10 }
        await state.signals.settle()
        #expect(fake.state?.now.actions == [.completeSet] && fake.state?.now.detail == "16 kg × 10" && fake.state?.later == nil)

        await state.signals.perform(.completeSet)
        let rest = try #require(state.workout.rest)
        #expect(fake.state?.now.clock == .down(rest) && fake.state?.changesAt == rest.upperBound && fake.state?.later?.label == "Pause vorbei")
        // Ein zweiter Druck während der Pause ändert nichts.
        await state.signals.perform(.completeSet)
        #expect(state.workout.workout?.draft.exercises[0].sets.map(\.isDone).filter(\.self).count == 1)

        state.signals.setShowsActivity(false)
        await state.signals.settle()
        #expect(fake.activity == nil && state.workout.workout != nil)
    }

    @Test func activityShowsTheEndOfAllIntervalsWhenLocked() throws {
        var session = CardioSession(type: .rowing, intervals: .init(workSeconds: 60, restSeconds: 30, rounds: 2), at: 0)
        let state = SignalFaces.state(session)
        #expect(state.now.clock == .down(Date(milliseconds: 0)...Date(milliseconds: 60_000)) && state.changesAt == Date(milliseconds: 60_000))
        #expect(state.later?.clock == .down(Date(milliseconds: 60_000)...Date(milliseconds: 150_000)))
        session.sync(at: 100_000)
        #expect(SignalFaces.state(session).now.detail == "Intervall 2 von 2" && SignalFaces.state(session).later?.label == "Geschafft")
        session.pause(at: 110_000)
        #expect(SignalFaces.state(session).now.actions == [.resumeCardio] && SignalFaces.state(session).changesAt == nil)
    }

    @Test func restartLeavesEverythingUntilAnswered() async throws {
        let start = CardioModel.milliseconds() - 30_000
        do {
            let store = try DataStore(url: directory.appending(path: "Test.store"), today: today)
            try store.update { $0.activeCardio = CardioSession(type: .rowing, intervals: .init(workSeconds: 60, restSeconds: 30, rounds: 3), at: start) }
        }
        let state = try makeState()
        await state.signals.setIntervals(true)
        await state.signals.settle()
        #expect(state.cardio.asksToContinue && fake.notes[.interval] == nil && fake.shows == 0)
        // «Pause» auf dem Sperrbildschirm zählt die Zeit bis jetzt.
        await state.signals.perform(.pauseCardio)
        #expect(state.cardio.session?.status == .paused && (state.cardio.session?.elapsedMs ?? 0) >= 30_000 && fake.notes[.interval] == [])
    }

    // MARK: Erinnerungen und Widget

    @Test func remindersFollowThePlan() async throws {
        let state = try makeState()
        for weekday in 0..<7 { await state.signals.setReminder(weekday, isOn: true) }
        for weekday in 0..<7 { state.signals.setTime(7 * 60 + 15, on: weekday) }
        await state.signals.settlePlan()
        let notes = try #require(fake.notes[.reminder])
        let planned = state.store.data.outlook(from: today + 1, days: 20).filter { $0.state == .planned }
        #expect(!planned.isEmpty && notes.filter { Day($0.at) > today }.map { Day($0.at) } == planned.map(\.day))
        #expect(notes.allSatisfy { Calendar.current.dateComponents([.hour, .minute], from: $0.at) == DateComponents(hour: 7, minute: 15) })
        // Bei Krankheit erinnert nichts.
        try state.store.update { $0.pauseStreak(.sick, from: today, today: today) }
        await state.signals.settlePlan()
        #expect(fake.notes[.reminder] == [])
        // Die Einstellung überlebt einen Neustart.
        #expect(try makeState().signals.settings.reminders.count == 7)
    }

    @Test func widgetShowsTheComingDays() throws {
        let state = try makeState()
        let (_, snapshot) = SignalFaces.plan(state.store.data, reminders: [:], now: .now)
        #expect(snapshot.days.count == 14 && snapshot.entry(on: .now)?.title == state.store.data.todayFocus(on: today).title)
        #expect(snapshot.entry(on: .now.addingTimeInterval(86_400 * 20)) == nil)
        #expect(try JSONDecoder().decode(WidgetSnapshot.self, from: JSONEncoder().encode(snapshot)) == snapshot)
    }

    // MARK: Kurzbefehle

    @Test func siriStartsThePlannedWorkoutOnce() throws {
        let state = try makeState()
        let monday = (0..<14).map { today + $0 }.first { if case .ready = state.store.data.todayFocus(on: $0).state { true } else { false } }!
        let text = try StartWorkoutIntent.start(state, today: monday)
        #expect(text.hasSuffix("gestartet.") && state.workout.isPresented)
        let id = state.workout.workout?.id
        let again = try StartWorkoutIntent.start(state, today: monday)
        #expect(again == "Dein Training läuft schon." && state.workout.workout?.id == id)
    }

    @Test func siriRespectsAStop() throws {
        let state = try makeState()
        let day = (0..<14).map { today + $0 }.first { if case .ready = state.store.data.todayFocus(on: $0).state { true } else { false } }!
        try state.store.update { $0.logPain(PainReport(date: today, exercise: "", score: 2, neurological: true), id: "p", now: 0) }
        #expect(throws: IntentProblem.self) { try StartWorkoutIntent.start(state, today: day) }
        #expect(state.workout.workout == nil)
    }

    @Test func siriSavesTheWeightAndKeepsTheRest() throws {
        let state = try makeState()
        try state.store.update { try $0.saveWeight(WeightEntry(date: today, kg: 80, bodyFat: 18), note: "Notiz") }
        try LogWeightIntent.save(LogWeightIntent.rounded(79.456), in: state, today: today, now: .now)
        let weights = state.store.data.weights
        #expect(weights.count == 1 && weights[0].kg == 79.46 && weights[0].bodyFat == 18 && state.store.data.weightNote(on: today) == "Notiz")
        #expect(throws: IntentProblem.self) { try LogWeightIntent.save(500, in: state, today: today, now: .now) }
        #expect(state.store.data.weights == weights)
    }
}
