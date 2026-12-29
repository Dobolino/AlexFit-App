import AlexFitCore
import Foundation
import SwiftUI
import Testing
@testable import AlexFit

/// Das laufende Training vom Start bis zum Verlauf. Alle Daten sind erfunden.
@MainActor
@Suite final class WorkoutModelTests {
    let directory = FileManager.default.temporaryDirectory.appending(path: "AlexFitTests-\(UUID().uuidString)")
    var url: URL { directory.appending(path: "Test.store") }
    let today = Day(.now)
    let first = SetPosition(exercise: 0, set: 0)

    deinit { try? FileManager.default.removeItem(at: directory) }

    private func started() throws -> WorkoutModel {
        let model = WorkoutModel(store: try DataStore(url: url, today: today))
        #expect(!model.isPresented && model.start(dayID: "d1", today: today) == nil && model.isPresented)
        return model
    }
    private func fill(_ model: WorkoutModel, _ position: SetPosition) {
        model.updateSet(position) { $0.weight = 16; $0.amount = 10; $0.rpe = 8 }
    }

    @Test func everyStepSurvivesARestart() throws {
        let model = try started()
        fill(model, first)
        #expect(try DataStore(url: url).data.activeWorkout == model.workout)
        model.toggleSet(first)
        #expect(model.rest != nil && model.finishedSets == 1 && model.position == SetPosition(exercise: 0, set: 1))

        let again = WorkoutModel(store: try DataStore(url: url))
        #expect(again.isPresented && again.workout == model.workout && again.position == model.position && again.rest == model.rest)
    }

    @Test func restCanBeExtendedSkippedAndEndsByRealTime() async throws {
        let model = try started()
        fill(model, first)
        model.toggleSet(first)
        let end = try #require(model.workout?.restEndsAt)
        model.extendRest()
        #expect(model.workout?.restEndsAt == end + 30_000)
        model.skipRest()
        #expect(model.rest == nil && model.workout?.restEndsAt == nil)

        // Pause, die abgelaufen ist, während die App beendet war: still aufräumen.
        try model.store.update { data in
            var workout = data.activeWorkout!
            workout.startRest(seconds: 60, at: (Date.now.timeIntervalSince1970 - 600) * 1000)
            data.activeWorkout = workout
        }
        #expect(model.rest == nil)
        await model.waitForRestEnd()
        #expect(model.workout?.restEndsAt == nil && model.finishedRests == 0)
    }

    @Test func reopeningASetStopsTheRest() throws {
        let model = try started()
        fill(model, first)
        model.toggleSet(first)
        model.toggleSet(first)
        #expect(model.rest == nil && model.position == first && model.workout?.draft.completion.done == 0)
    }

    @Test func incompleteSetIsRefused() throws {
        let model = try started()
        model.updateSet(first) { $0.amount = nil }
        model.toggleSet(first)
        #expect(model.message != nil && model.workout?.draft.completion.done == 0)
    }

    @Test func finishingMovesTheWorkoutIntoHistoryOnce() throws {
        let model = try started()
        model.finish()
        #expect(model.message != nil && model.workout != nil && model.summary == nil)
        fill(model, first)
        model.toggleSet(first)
        model.setNote("Erfundene Notiz")
        model.finish()
        #expect(model.summary?.isPartial == true && model.summary?.done == 1 && model.workout == nil)
        model.finish()
        let saved = try DataStore(url: url).data
        #expect(saved[.history].count == 1 && saved.activeWorkout == nil && saved[.history][0]["note"] == "Erfundene Notiz")
    }

    @Test func discardLeavesNoTrace() throws {
        let model = try started()
        model.discard()
        let saved = try DataStore(url: url).data
        #expect(!model.isPresented && saved.activeWorkout == nil && saved[.history].isEmpty)
    }

    @Test func holdRunsAndCounts() async throws {
        let model = try started()
        model.updateSet(first) { $0.amount = 1 }
        model.startHold(first)
        #expect(model.hold != nil)
        await model.waitForHoldEnd()
        #expect(model.hold == nil && model.finishedHolds == 1)
    }

    @Test func outlinesAreComplete() throws {
        let anatomy = try #require(Anatomy.shared)
        let known = Set((anatomy.front + anatomy.back).map { $0[0] })
        for (key, ids) in anatomy.regions { #expect(known.isSuperset(of: ids), "\(key)") }
        for shape in anatomy.front + anatomy.back {
            let box = Path(svg: shape[1]).boundingRect, left = anatomy.back.contains(shape) ? 37.0 : 0
            #expect(!box.isEmpty && CGRect(x: left - 1, y: -1, width: 37, height: 95).contains(box), "\(shape[0]) \(box)")
        }
        #expect(Anatomy.license.contains("Apache License"))
    }
}
