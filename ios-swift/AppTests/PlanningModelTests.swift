import AlexFitCore
import Foundation
import Testing
@testable import AlexFit

/// Plan, Beschwerden und Vorlagen über den echten Speicher. Alle Daten sind erfunden.
@MainActor
@Suite final class PlanningModelTests {
    let directory = FileManager.default.temporaryDirectory.appending(path: "AlexFitTests-\(UUID().uuidString)")
    let today = Day(.now)
    let first = SetPosition(exercise: 0, set: 0)

    deinit { try? FileManager.default.removeItem(at: directory) }
    private func open() throws -> AppState { try AppState(storeURL: directory.appending(path: "Test.store"), signals: FakeSignals(), saveWidget: { _ in }) }

    @Test func planPainAndPauseSurviveARestart() throws {
        let state = try open()
        var week = state.store.data.weekPlan(of: today, today: today)
        week[5].type = PlannedSession.rest
        week[6].bikeMinutes = 90
        #expect(state.change { $0.saveWeek(week) } == nil)
        #expect(state.change { $0.logPain(PainReport(date: today, exercise: "Goblet Squat", score: 4, createdAt: "2027-01-01T10:00:00.000Z"), id: "b1", now: 0) } == nil)
        #expect(state.change { $0.pauseStreak(.sick, from: today, today: today) } == nil)
        #expect(state.change { $0.switchPhase(to: .p2, today: today) } == nil)
        #expect(state.change { $0.setDumbbells(DumbbellSteps([10, 12.5])) } == nil)

        let data = try open().store.data
        #expect(data == state.store.data)
        #expect(data.weekPlan(of: today, today: today)[6].bikeMinutes == 90 && data.schedule.primary(on: today.monday + 5)?.type == PlannedSession.rest)
        #expect(data.blockedExercises.contains("Goblet Squat") && data.pauseReason == .sick)
        #expect(data.program(today: today).phase == .p2 && data.dumbbells.weights == [10, 12.5])
    }

    @Test func refusedChangesExplainThemselvesAndChangeNothing() throws {
        let state = try open(), before = state.store.data
        #expect(state.change { try $0.reserve(today + -1, for: "d1", today: today) } == ReserveError.past.rawValue)
        #expect(state.change { try $0.moveTraining(from: today, to: today, includingFollowing: false, today: today) } == MoveError.invalidTarget.rawValue)
        #expect(state.store.data == before)
    }

    @Test func painDuringTrainingStopsClockAndRest() throws {
        let state = try open(), model = state.workout
        #expect(model.start(dayID: "d1", today: today) == nil)
        model.updateSet(first) { $0.weight = 16; $0.amount = 10 }
        model.toggleSet(first)
        #expect(model.rest != nil)
        let name = try #require(model.workout?.draft.exercises[0].definition.name)
        _ = state.change { $0.logPain(PainReport(date: today, stage: .during, exercise: name, score: 3, createdAt: "2027-01-01T10:00:00.000Z"), id: "b1", now: Date.now.timeIntervalSince1970 * 1000) }
        #expect(model.workout?.runningSince == nil && model.rest == nil)
        // Die gesperrte Übung wird nicht mehr angeboten, die nächste ist an der Reihe.
        #expect(model.position == SetPosition(exercise: 1, set: 0))
        model.toggleSet(SetPosition(exercise: 0, set: 1))
        #expect(model.message == DraftError.blocked.rawValue)
    }

    @Test func exercisesCanBeAddedRemovedAndKeptAsStandard() throws {
        let state = try open(), model = state.workout
        #expect(model.start(dayID: "d1", today: today) == nil)
        let added = try #require(ExerciseCatalog.shared.library.first { new in new.bodyweight != true && model.workout!.draft.exercises.allSatisfy { $0.definition.name != new.name } })
        model.add(added)
        #expect(model.workout?.draft.exercises.last?.definition.name == added.name && model.position?.exercise == model.workout!.draft.exercises.count - 1)
        while model.workout!.draft.exercises.count > 1 { model.removeExercise(at: 0) }
        model.removeExercise(at: 0)
        #expect(model.message == DraftError.lastExercise.rawValue && model.workout?.draft.exercises.count == 1)
        for set in model.workout!.draft.exercises[0].sets.indices {
            model.updateSet(SetPosition(exercise: 0, set: set)) { $0.weight = 10; $0.amount = 12 }
            model.toggleSet(SetPosition(exercise: 0, set: set))
        }
        model.saveTemplate(named: "  Kurz  ")
        model.finish()
        let changed = try #require(model.summary?.changedPlan)
        #expect(model.saveAsStandard(changed))
        let data = try open().store.data
        #expect(data.workoutTemplates.map(\.name) == ["Kurz", "Oberkörper A (Mein Plan)"])
        #expect(data.customPlan(for: "d1")?.map(\.name) == [added.name])
        #expect(model.start(templateID: data.workoutTemplates[0].id, today: today) == nil && model.workout?.draft.dayID == "custom")
    }
}
