import Foundation
import Testing
@testable import AlexFitCore

/// Grenzfälle, die unabhängig von der Web-App gelten müssen.
@Suite struct EdgeCaseTests {
    let monday = day("2026-12-28")

    @Test(arguments: ["Europe/Zurich", "Pacific/Auckland", "America/Los_Angeles", "UTC"])
    func calendarDayFollowsTimeZoneAndDaylightSaving(_ zone: String) throws {
        let timeZone = try #require(TimeZone(identifier: zone))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        // Alle 30 Minuten rund um beide Zeitumstellungen und den Jahreswechsel.
        for start in ["2026-10-23", "2026-12-30", "2027-03-26"] {
            let base = Date(timeIntervalSince1970: Double(day(start).number) * 86_400)
            for step in 0..<240 {
                let date = base.addingTimeInterval(Double(step) * 1800)
                let parts = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
                let mine = Day(date, timeZone: timeZone)
                #expect(mine.iso == String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!))
                #expect(mine.weekday == parts.weekday! - 1)
            }
        }
    }

    @Test func dayCodingRejectsInvalidDates() throws {
        #expect(try JSONDecoder().decode([Day].self, from: Data(#"["2026-12-29"]"#.utf8)) == [day("2026-12-29")])
        #expect(throws: DecodingError.self) { try JSONDecoder().decode([Day].self, from: Data(#"["2026-02-30"]"#.utf8)) }
    }

    @Test func movingKeepsBikeRidesAndCrossesYears() throws {
        let bike = PlannedSession(date: monday + 1, slot: .bike, type: "cycling", minutes: 90, intensity: .easy)
        var schedule = Schedule(sessions: [bike])
        let count = try schedule.move(from: monday, to: monday + 7, includingFollowing: true, today: monday, phase: .p1, history: [])
        #expect(count == 5)
        #expect(schedule.bike(on: monday + 1) == bike)
        #expect(schedule.primary(on: day("2027-01-04"))?.type == "d1")
        #expect(schedule.primary(on: monday)?.type == PlannedSession.rest)
    }

    @Test func fillingAWeekKeepsExistingEntries() {
        let own = PlannedSession(date: monday, type: "d3", minutes: 45)
        var schedule = Schedule(sessions: [own])
        schedule.fillWeek(of: monday + 6, phase: .p1)
        schedule.fillWeek(of: monday, phase: .p1)
        #expect(schedule.sessions.count == 7 && schedule.primary(on: monday) == own)
        schedule.replaceWeek(of: monday, with: [own, PlannedSession(date: monday + 7, type: "d1", minutes: 60)])
        #expect(schedule.sessions == [own])
    }

    @Test func deloadHalvesTheWorkAndPhasesEndWithP4() {
        func sets(_ id: PhaseID) -> Int { TrainingPlan.phase(id).days.flatMap(\.exercises).compactMap(\.sets).reduce(0, +) }
        #expect(sets(.p3) < sets(.p1) && sets(.p1) < sets(.p2) && sets(.p2) == sets(.p4))
        #expect(PhaseID.p4.next == nil)
        var state = ProgramState(startingOn: monday)
        #expect(state.phaseEnd == monday + 14)
        state.switchPhase(to: .p1, today: monday + 3)
        #expect(state.phaseStart == monday)
        state.switchPhase(to: .p3, today: monday + 14)
        #expect(state.phaseEnd == monday + 21 && state.cycleStart == monday)
    }

    @Test func painBlocksExerciseUntilReleasedByHand() {
        let report = PainReport(date: monday, exercise: "Goblet Squat", score: 3)
        let blocked = Safety.blocked([], after: report)
        #expect(blocked == ["Goblet Squat"])
        #expect(Safety.blocked(blocked, after: PainReport(date: monday, exercise: "Goblet Squat", score: 0)) == blocked)
        #expect(Safety.blocked([], after: PainReport(date: monday, score: 4)).isEmpty)
    }

    @Test func holdAndBlockedExercisesStopTheWorkout() throws {
        let plan = try #require(TrainingPlan.phase(.p1).day("d1"))
        #expect(throws: DraftError.onHold) {
            try WorkoutDraft(day: plan, cycleStart: monday, today: monday, context: .init(phase: .p1, isOnHold: true))
        }
        let blocked = WorkoutDraft.Context(phase: .p1, blocked: ["Dumbbell Bench Press"])
        var draft = try WorkoutDraft(day: plan, cycleStart: monday, today: monday, context: blocked)
        draft.exercises[0].sets[0].amount = 10
        let first = SetPosition(exercise: 0, set: 0)
        #expect(throws: DraftError.blocked) { try draft.toggleSet(first, context: blocked) }
        #expect(throws: DraftError.unknown) { try draft.toggleSet(SetPosition(exercise: 9, set: 0), context: blocked) }
        #expect(draft.nextOpenSet(blocked: blocked.blocked) == SetPosition(exercise: 1, set: 0))
        #expect(throws: DraftError.incomplete) { try draft.toggleSet(SetPosition(exercise: 1, set: 0), context: blocked) }
    }

    /// Bewusste Abweichung: Die Web-App wertet einen Satz ganz ohne das Feld `reps` als Ziel erreicht.
    /// Solche Sätze entstehen nur in veränderten Sicherungen. Hier führen sie nie zu mehr Gewicht.
    @Test func missingRepsNeverIncreaseTheWeight() {
        let bench = ExerciseDefinition(ExerciseTemplate(name: "Dumbbell Bench Press", sets: 2, reps: "8–12"))
        func advice(_ reps: Int?) -> ProgressionAdvice {
            let sets = [SetRecord(weight: 22.5, reps: 12, rpe: 8), SetRecord(weight: 22.5, reps: reps, rpe: 8)]
            let history = [0, 3].map { WorkoutRecord(date: monday + $0, exercises: [ExerciseRecord(name: bench.name, sets: sets)]) }
            return Progression.advice(for: bench, history: history, steps: .standard)
        }
        #expect(advice(12).suggestedKg == 24)
        #expect(advice(nil).action == .hold)
    }

    @Test func missingValuesStayMissing() throws {
        let trend = WeightTrend([], until: monday)
        #expect(trend.current == nil && trend.change == nil && !trend.isReady)
        #expect(Performance.estimatedMaximum(weight: 0, reps: 8) == nil)
        #expect(Performance.records(in: [WorkoutRecord(date: monday, exercises: [ExerciseRecord(name: "Dumbbell Bench Press", sets: [SetRecord()])])], phase: .p1).isEmpty)
        #expect(Consistency(today: monday, phase: .p1).streak == 0)
        #expect(Consistency.weeklyGoal(nil) == 4 && Consistency.weeklyGoal(0) == 4 && Consistency.weeklyGoal(12) == 7)
    }

    @Test func interruptedDraftAndTimerSurviveSaving() throws {
        let context = WorkoutDraft.Context(phase: .p2)
        var draft = try WorkoutDraft(day: #require(TrainingPlan.phase(.p2).day("d1")), cycleStart: monday, today: monday, context: context)
        draft.exercises[0].sets[0] = DraftSet(weight: 16, amount: 10, rpe: 8)
        try draft.toggleSet(SetPosition(exercise: 0, set: 0), context: context)
        #expect(try JSONDecoder().decode(WorkoutDraft.self, from: JSONEncoder().encode(draft)) == draft)

        // Unterbrochen und viel später fortgesetzt: gleiches Ergebnis wie ohne Unterbrechung.
        let start = CardioSession(type: .rowing, intervals: .init(workSeconds: 30, restSeconds: 10, rounds: 4), at: 0)
        var restored = try JSONDecoder().decode(CardioSession.self, from: JSONEncoder().encode(start)), live = start
        for now in stride(from: 0, through: 95_000, by: 250) { live.sync(at: now) }
        restored.sync(at: 95_000)
        #expect(restored == live && live.round == 3)
    }

    @Test func upcomingEventsMatchTheTimer() throws {
        let intervals = try #require(CardioSession.Intervals(workSeconds: 30, restSeconds: 10, rounds: 3))
        var session = CardioSession(type: .hiit, intervals: intervals, at: 1000)
        let events = session.upcomingEvents
        #expect(events.map(\.at) == [31_000, 41_000, 71_000, 81_000, 111_000])
        #expect(events.map(\.kind) == [.rest, .work, .rest, .work, .finish])
        session.pause(at: 5000)
        #expect(session.upcomingEvents.isEmpty)
        session.sync(at: 900_000)
        #expect(session.elapsedMs == 4000)
        session.resume(at: 900_000)
        #expect(session.upcomingEvents.first?.at == 926_000)
        #expect(CardioSession.Intervals(workSeconds: 0, restSeconds: 0, rounds: 1) == nil)
        #expect(CardioSession.Intervals(workSeconds: 3600, restSeconds: 3601, rounds: 1) == nil)
        #expect(CardioSession.Intervals(workSeconds: 1, restSeconds: 0, rounds: 101) == nil)
    }

    @Test func catalogIsComplete() {
        let catalog = ExerciseCatalog.shared
        #expect(catalog.library.count == 58)
        for name in Set(TrainingPlan.phases.flatMap(\.days).flatMap(\.exercises).map(\.name)) {
            #expect(catalog.muscles[name] != nil, "Muskeln fehlen: \(name)")
            // Die Web-App hat für diese eine Übung kein Video.
            if name == "Hanging Leg Raises" { #expect(catalog.videoURL(for: name) == nil); continue }
            #expect(catalog.videoURL(for: name)?.host() == "www.youtube.com", "Video fehlt: \(name)")
        }
        let options = catalog.alternatives(to: "Dumbbell Bench Press", blocked: [])
        #expect(!options.isEmpty && !options.contains("Dumbbell Bench Press"))
        #expect(!catalog.alternatives(to: "Dumbbell Bench Press", blocked: [options[0]]).contains(options[0]))
    }

    @Test func legDayNextToHardRideIsFlagged() {
        func schedule(_ intensity: PlannedSession.Intensity, offset: Int) -> Schedule {
            Schedule(sessions: [PlannedSession(date: monday + 1, type: "d4", minutes: 60),
                                PlannedSession(date: monday + 1 + offset, slot: .bike, type: "cycling", minutes: 60, intensity: intensity)])
        }
        #expect(schedule(.hard, offset: 1).hasLegAndBikeConflict(inWeekOf: monday))
        #expect(!schedule(.hard, offset: 2).hasLegAndBikeConflict(inWeekOf: monday))
        #expect(!schedule(.easy, offset: 0).hasLegAndBikeConflict(inWeekOf: monday))
    }
}
