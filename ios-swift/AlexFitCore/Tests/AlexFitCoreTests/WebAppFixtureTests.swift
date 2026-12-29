import Foundation
import Testing
@testable import AlexFitCore

/// Vergleich mit aufgezeichneten Ergebnissen der echten Web-App. Alle Daten sind erfunden.
@Suite struct WebAppFixtureTests {
    let web = WebRules.shared
    let catalog = ExerciseCatalog.shared

    @Test func moveSessions() {
        func sorted(_ list: [PlannedSession]) -> [PlannedSession] {
            list.sorted { ($0.date, $0.slot.rawValue) < ($1.date, $1.slot.rawValue) }
        }
        var moved = 0, errors: Set<String> = []
        for (i, c) in web.shift.enumerated() {
            var schedule = Schedule(sessions: c.weekPlans)
            do {
                let count = try schedule.move(from: c.from, to: c.to, includingFollowing: c.all, today: c.today,
                                              phase: c.phase, history: c.history)
                #expect(count == c.result.count, "Fall \(i): \(c.result)")
                moved += 1
                #expect(sorted(schedule.sessions) == c.after, "Fall \(i)")
            } catch {
                #expect(error.rawValue == c.result.error, "Fall \(i)")
                #expect(schedule == Schedule(sessions: c.weekPlans), "Fall \(i): nach Fehler verändert")
                errors.insert(error.rawValue)
            }
            #expect(schedule.changes == c.changes, "Fall \(i)")
        }
        #expect(moved > 50)
        #expect(errors.count == MoveError.allCases.count, "Jede Fehlermeldung muss vorkommen")
    }

    @Test func streakSkipsAndWeeklyGoal() {
        for (i, c) in web.consistency.enumerated() {
            let state = Consistency(
                today: c.today, phase: c.phase, schedule: Schedule(sessions: c.weekPlans),
                history: c.history.map { WorkoutRecord(date: $0.date, dayID: $0.dayId, status: $0.status) },
                cardio: c.cardio, skippedDays: Set(c.skips.values.joined()), frozenStreak: c.paused ? c.frozen : nil)
            #expect(state.streak == c.streak, "Fall \(i)")
            #expect("\(state.sessionsThisWeek) / \(Consistency.weeklyGoal(c.weekGoal))" == c.week, "Fall \(i)")
            for d in c.days {
                #expect(state.schedule.activity(on: d.date, phase: c.phase) == d.type, "Fall \(i), \(d.date.iso)")
                #expect(state.canSkip(d.date) == d.canSkip, "Fall \(i), \(d.date.iso)")
                #expect(state.remainingSkips(inMonthOf: d.date) == d.left, "Fall \(i), \(d.date.iso)")
            }
        }
    }

    @Test func personalRecordsAndProgression() {
        for (i, c) in web.records.enumerated() {
            let mine = Performance.records(in: c.history, phase: c.phase)
            #expect(mine.map(\.exercise) == c.records.map(\.name), "Fall \(i)")
            for (a, b) in zip(mine, c.records) {
                #expect(a.weight == b.weight && a.reps == b.reps && a.isBodyweight == b.isBW, "Fall \(i), \(b.name)")
            }
            #expect(Performance.highlights(mine).map(\.exercise) == c.top, "Fall \(i)")
            for p in c.progression {
                p.result.expectSame(Progression.advice(
                    for: catalog.definition(p.name, in: c.phase), history: c.history, steps: .standard,
                    isBlocked: Safety.defaultBlocked.contains(p.name)), "Fall \(i), \(p.name)")
            }
        }
    }

    private func snapshot(_ e: DraftExercise) -> WebRules.Draft {
        let d = e.definition
        return WebRules.Draft(
            name: d.name, unit: d.unit, bw: d.bodyweight, reps: d.reps, restTimer: d.restSeconds,
            weightBasis: d.weightBasis.rawValue, perSide: d.perSide, targetSeconds: d.targetSeconds, added: e.isAdded,
            sets: e.sets.map { .init(weight: $0.weight, reps: $0.amount, done: $0.isDone, rpe: $0.rpe) })
    }

    @Test func runningWorkout() throws {
        var recordCount = 0
        for (i, c) in web.workouts.enumerated() {
            let context = WorkoutDraft.Context(phase: c.phase, history: c.history, blocked: Set(c.blocked))
            var draft = try WorkoutDraft(day: #require(TrainingPlan.phase(c.phase).day(c.dayId)),
                                         cycleStart: c.cycleStart, today: c.today, context: context)
            #expect(draft.prefilledFrom == c.prefillDate, "Fall \(i)")
            #expect(draft.exercises.map(snapshot) == c.started, "Fall \(i)")
            for (n, s) in c.steps.enumerated() {
                let position = SetPosition(exercise: s.ei, set: s.si)
                switch s.op {
                case "enter", "enterAndToggle":
                    if !draft.exercises[s.ei].definition.bodyweight { draft.exercises[s.ei].sets[s.si].weight = s.weight }
                    draft.exercises[s.ei].sets[s.si].amount = s.reps
                    draft.exercises[s.ei].sets[s.si].rpe = s.rpe
                    if s.op == "enterAndToggle" { _ = try? draft.toggleSet(position, context: context) }
                case "toggle": _ = try? draft.toggleSet(position, context: context)
                case "add": try? draft.addSet(to: s.ei, context: context)
                case "remove": try? draft.removeLastSet(from: s.ei)
                case "copy": try? draft.copyLastSet(in: s.ei, context: context)
                case "swap": try? draft.swapExercise(at: s.ei, to: #require(s.name), context: context)
                case "addExercise":
                    let template = try #require(catalog.library.first { $0.name == s.name })
                    try? draft.addExercise(template, context: context)
                default: Issue.record("Unbekannter Schritt \(s.op)")
                }
                #expect(draft.exercises.count == s.count, "Fall \(i), Schritt \(n) \(s.op)")
                let changed = s.op == "addExercise" ? draft.exercises.count - 1 : s.ei
                #expect(snapshot(draft.exercises[changed]) == s.after, "Fall \(i), Schritt \(n) \(s.op)")
            }
            let done = draft.completion
            #expect(done.done == c.completion.done && done.total == c.completion.total
                && done.invalid == c.completion.invalid && done.isComplete == c.completion.completed, "Fall \(i)")
            let records = draft.records(context: context)
            #expect(records == c.exercises, "Fall \(i)")
            recordCount += records.count(where: \.hasRecord)
            #expect(Performance.volume(records) == c.volume, "Fall \(i)")
        }
        #expect(recordCount > 0)
    }

    @Test func painAndTrainingHold() {
        for (i, c) in web.safety.enumerated() {
            #expect(Safety.isTrainingOnHold(reports: c.painLog) == c.hold, "Fall \(i)")
            let names = ["Dumbbell Bench Press", "Lateral Raises", "Romanian Deadlift"]
            #expect(names.map { Safety.hasPain($0, reports: c.painLog, today: c.today) } == c.pain, "Fall \(i)")
        }
    }

    @Test func weeklyReview() {
        for (i, c) in web.review.enumerated() {
            let review = WeeklyReview(weekOf: c.today, history: c.history, cardio: c.cardio, changes: c.changes)
            #expect(review.workouts == c.workouts && review.minutes == c.minutes, "Fall \(i)")
            #expect(review.cardioEntries == c.cardioCount && review.moves == c.moved, "Fall \(i)")
            #expect(review.gains.map(\.before) == c.gains.map(\.before), "Fall \(i)")
            #expect(review.gains.map(\.after) == c.gains.map(\.after), "Fall \(i)")
            // Die Web-App zeigt je nach Stelle den deutschen Namen oder den Schlüssel.
            for (a, b) in zip(review.gains, c.gains) {
                #expect([a.exercise, catalog.displayName(a.exercise)].contains(b.name), "Fall \(i)")
            }
        }
    }

    @Test func cardioTimer() throws {
        for (i, c) in web.cardio.enumerated() {
            let intervals = try #require(CardioSession.Intervals(
                workSeconds: c.options.workSeconds, restSeconds: c.options.restSeconds, rounds: c.options.rounds))
            let start = 1_000_000
            var session = CardioSession(type: c.options.type, intervals: c.options.mode == .free ? nil : intervals, at: start)
            for (n, s) in c.steps.enumerated() {
                let now = start + s.at
                switch s.op {
                case "start": break
                case "tick": session.sync(at: now)
                case "pause": session.pause(at: now)
                case "resume": session.sync(at: now); session.resume(at: now)
                case "skip": session.skip(at: now)
                case "finish": session.finish(at: now)
                default: Issue.record("Unbekannter Schritt \(s.op)")
                }
                let mine = WebRules.Cardio.State(
                    mode: session.mode, status: session.status, phase: session.phase, round: session.round,
                    rounds: session.intervals.rounds, elapsedMs: session.elapsedMs, remainingMs: session.remainingMs,
                    completedRounds: session.completedRounds, skippedPhases: session.skippedPhases, complete: session.isComplete)
                #expect(mine == s.state, "Fall \(i), Schritt \(n) \(s.op)")
            }
        }
    }

    @Test func plusAndMinusButtons() throws {
        let context = WorkoutDraft.Context(phase: .p1)
        for c in web.steppers {
            var draft = try WorkoutDraft(day: #require(TrainingPlan.phase(.p1).day("d1")), cycleStart: day("2027-01-04"),
                                         today: day("2027-01-04"), context: context)
            let first = SetPosition(exercise: 0, set: 0)
            draft.exercises[0].sets[0] = c.field == "weight" ? DraftSet(weight: c.value) : DraftSet(amount: c.value.map { Int($0) })
            let result = c.field == "weight"
                ? draft.steppedWeight(at: first, up: c.direction > 0, steps: .standard)
                : draft.steppedAmount(at: first, up: c.direction > 0).map(Double.init)
            #expect(result == c.result, "\(c)")
        }
    }

    @Test func phasesSicknessRecoveryAndMaximum() {
        for c in web.phases {
            let state = ProgramState(phase: c.phase, phaseStart: c.today, phaseEnd: c.programEnd, cycleStart: c.today)
            #expect(state.suggestedPhase(today: c.today) == c.next, "\(c)")
        }
        for c in web.sick {
            var state = ProgramState(phase: .p1, phaseStart: c.today, phaseEnd: c.programEnd, cycleStart: c.today, sickDays: Set(c.existing))
            state.extendForSickness(from: c.start, through: c.today)
            #expect(state.phaseEnd == c.newEnd && state.sickDays == Set(c.sickDays), "\(c)")
        }
        for c in web.recovery {
            #expect(RecoveryEntry(date: day("2027-01-01"), sleep: c.sleep, energy: c.energy, stress: c.stress).score == c.score, "\(c)")
        }
        for c in web.oneRepMax { #expect(Performance.estimatedMaximum(weight: c.weight, reps: c.reps) == c.value, "\(c)") }
    }
}
