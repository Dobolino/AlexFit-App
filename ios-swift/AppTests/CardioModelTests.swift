import AlexFitCore
import Foundation
import Testing
import UIKit
@testable import AlexFit

/// Laufende Cardio-Einheit, Neustart und Fotos. Alle Daten sind erfunden.
@MainActor
@Suite final class CardioModelTests {
    let directory = FileManager.default.temporaryDirectory.appending(path: "AlexFitTests-\(UUID().uuidString)")
    var url: URL { directory.appending(path: "Test.store") }
    let today = Day(.now)
    let plan = CardioSession.Intervals(workSeconds: 1, restSeconds: 30, rounds: 2)

    deinit { try? FileManager.default.removeItem(at: directory) }

    /// Speichert eine Einheit, die vor `seconds` begann und danach unterbrochen wurde.
    private func interrupted(after synced: Int, startedSecondsAgo seconds: Int, intervals: CardioSession.Intervals? = nil) throws -> CardioModel {
        let start = CardioModel.milliseconds() - seconds * 1000
        var session = CardioSession(type: .rowing, intervals: intervals, at: start)
        session.sync(at: start + synced * 1000)
        try DataStore(url: url, today: today).update { $0.activeCardio = session }
        return CardioModel(store: try DataStore(url: url))
    }

    @Test func everyStepIsSavedAndEndsInOneEntry() throws {
        let model = CardioModel(store: try DataStore(url: url, today: today))
        model.start(.cycling, intervals: nil)
        #expect(model.isRunning && !model.asksToContinue)
        #expect(try DataStore(url: url).data.activeCardio == model.session)
        // Eine zweite Einheit überschreibt die laufende nicht.
        model.start(.rowing, intervals: nil)
        #expect(model.session?.type == .cycling)
        model.pause()
        #expect(try DataStore(url: url).data.activeCardio?.status == .paused)
        model.resume()
        try model.store.update { data in data.activeCardio?.sync(at: CardioModel.milliseconds() + 90_000) }
        model.finish()
        model.save(km: 1, meters: nil, intensity: .easy, note: "")
        let entries = try DataStore(url: url).data.cardioEntries
        #expect(model.session == nil && entries.count == 1 && entries[0].km == 1 && entries[0].minutes >= 1.5 && model.saved != nil)
    }

    @Test func restartAsksAndLetsTimeContinue() throws {
        let model = try interrupted(after: 60, startedSecondsAgo: 600)
        #expect(model.asksToContinue && !model.isRunning)
        // Bis zur Antwort zählt nichts.
        model.sync()
        #expect(model.session?.elapsedMs == 60_000 && model.state(at: .now)?.elapsedMs == 60_000)
        model.continueRunning()
        #expect(model.isRunning && (600_000..<610_000).contains(model.session?.elapsedMs ?? 0))
    }

    @Test func restartCanReturnToTheLastState() throws {
        let model = try interrupted(after: 60, startedSecondsAgo: 600)
        model.returnToLastState()
        #expect(model.session?.status == .paused && model.session?.elapsedMs == 60_000)
        model.resume()
        #expect((60_000..<65_000).contains(model.session?.elapsedMs ?? 0))
    }

    @Test func finishingAfterARestartKeepsTheLastState() throws {
        let model = try interrupted(after: 60, startedSecondsAgo: 36_000)
        model.finishAfterRestart()
        #expect(model.session?.status == .finished && model.session?.elapsedMs == 60_000)
    }

    @Test func pausedSessionDoesNotAsk() throws {
        try DataStore(url: url, today: today).update { data in
            var session = CardioSession(type: .walking, intervals: nil, at: 1000)
            session.pause(at: 5000)
            data.activeCardio = session
        }
        let model = CardioModel(store: try DataStore(url: url))
        #expect(!model.asksToContinue && model.session?.elapsedMs == 4000)
    }

    @Test func phaseChangesAreNoticed() async throws {
        let model = CardioModel(store: try DataStore(url: url, today: today))
        model.start(.hiit, intervals: plan)
        await model.waitForChange()
        #expect(model.phaseChanges == 1 && model.session?.phase == .rest)
        // Von Hand gewechselt ist kein Signal nötig.
        model.skip()
        #expect(model.phaseChanges == 1 && model.session?.round == 2)
        await model.waitForChange()
        #expect(model.completions == 1 && model.session?.isComplete == true)
    }

    @Test func discardLeavesNoEntry() throws {
        let model = CardioModel(store: try DataStore(url: url, today: today))
        model.start(.walking, intervals: nil)
        model.finish()
        model.discard()
        #expect(model.session == nil && model.store.data.cardioEntries.isEmpty)
    }

    @Test func photosAreReducedAndSurviveARestart() async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 1600, height: 1200), format: format).pngData { UIColor.orange.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 1600, height: 1200)) }
        let jpeg = try #require(await PhotoDraft.shrink(picture))
        try DataStore(url: url, today: today).update { $0.addPhoto(jpeg: jpeg, date: Day(.now), id: "p1") }
        let store = try DataStore(url: url), photo = try #require(store.data.photos.first)
        let image = try #require(photo.jpeg.flatMap(UIImage.init(data:)))
        #expect(image.size == CGSize(width: 800, height: 600))
        try store.update { $0.deletePhoto(id: "p1") }
        #expect(store.data.photos.isEmpty)
        #expect(await PhotoDraft.shrink(Data("kein Bild".utf8)) == nil)
    }
}
