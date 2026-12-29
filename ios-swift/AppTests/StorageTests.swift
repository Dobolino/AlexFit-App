import AlexFitCore
import Foundation
import Testing
@testable import AlexFit

/// Speicher, Import und Rückgängig mit echten Dateien. Alle Daten sind erfunden.
@MainActor
@Suite final class StorageTests {
    let directory = FileManager.default.temporaryDirectory.appending(path: "AlexFitTests-\(UUID().uuidString)")
    var url: URL { directory.appending(path: "Test.store") }
    let today = Day("2027-01-04")!

    deinit { try? FileManager.default.removeItem(at: directory) }

    private func sample(_ count: Int = 5) -> AppData {
        var data = AppData(startingOn: today)
        data[.history] = (0..<count).map { ["id": .string("h\($0)"), "date": "2027-01-01", "name": .string("T\($0)"), "exercises": [], "fremd": ["a": [1, .null]]] }
        data[.weights] = [["date": "2027-01-02", "kg": 80.5]]
        data[.photos] = [["id": "p1", "date": "2027-01-02", "data": .string(String(repeating: "A", count: 400_000))]]
        data.values["unbekannt"] = ["bleibt": true]
        return data
    }
    private func backup(_ data: AppData) throws -> Backup { try Backup(file: Backup.file(for: data, exportedAt: .now)) }

    @Test func newStoreIsEmptyAndStaysAfterRestart() throws {
        let first = try DataStore(url: url, today: today).data
        #expect(first == AppData(startingOn: today))
        #expect(try DataStore(url: url, today: today + 30).data == first, "Der Programmstart darf sich nicht verschieben")
    }

    @Test func everyChangeSurvivesARestart() throws {
        let store = try DataStore(url: url, today: today)
        try store.update { $0 = sample() }
        #expect(try DataStore(url: url).data == sample())
        try store.update {
            $0[.history].remove(at: 1)
            $0[.history][0]["name"] = "Neu"
            $0[.weights].append(["date": "2027-01-03", "kg": 80])
            $0.values["unbekannt"] = nil
        }
        let again = try DataStore(url: url).data
        #expect(again == store.data && again[.history].count == 4 && again.values["unbekannt"] == nil)
        #expect(again[.history].map { $0["id"]?.string } == ["h0", "h2", "h3", "h4"])
    }

    @Test func runningWorkoutContinuesAtTheSamePlace() throws {
        let context = WorkoutDraft.Context(phase: .p1)
        let draft = try WorkoutDraft(day: #require(TrainingPlan.phase(.p1).day("d1")), cycleStart: today, today: today, context: context)
        var workout = ActiveWorkout(id: "h1", startedAt: "2027-01-04T08:00:00Z", draft: draft, now: 1_000_000)
        let store = try DataStore(url: url, today: today)
        for index in 0..<2 {
            workout.draft.exercises[0].sets[index].amount = 10
            try workout.draft.toggleSet(SetPosition(exercise: 0, set: index), context: context)
            workout.restEndsAt = Double(2_000_000 + index)
            try store.update { $0.activeWorkout = workout }
            // Neu öffnen, als wäre die App gerade beendet worden.
            let restored = try #require(try DataStore(url: url).data.activeWorkout)
            #expect(restored == workout)
            #expect(restored.seconds(at: 1_600_000) == 600)
        }
        #expect(try DataStore(url: url).data.activeWorkout?.draft.nextOpenSet(blocked: []) == SetPosition(exercise: 1, set: 0))
    }

    @Test func failedChangeLeavesEverythingAsItWas() throws {
        struct Stop: Error {}
        let store = try DataStore(url: url, today: today)
        try store.update { $0 = sample() }
        #expect(throws: Stop.self) { try store.update { $0[.history] = []; throw Stop() } }
        #expect(store.data == sample())
        // NaN lässt sich nicht als JSON schreiben: Fehler mitten im Speichern.
        #expect(throws: (any Error).self) {
            try store.update { $0[.history] = []; $0[.weights] = []; $0[.cardio] = [["time": .number(.nan)]] }
        }
        #expect(store.data == sample())
        try store.update { $0.meta["weekGoal"] = 3 }
        let again = try DataStore(url: url).data
        #expect(again[.history] == sample()[.history] && again[.weights] == sample()[.weights] && again.meta["weekGoal"] == 3)
    }

    @Test(arguments: ImportMode.allCases) func undoRestoresExactlyTheOldState(_ mode: ImportMode) throws {
        let store = try DataStore(url: url, today: today)
        try store.update { $0 = sample(2) }
        var incoming = sample(6)
        incoming.meta["weekGoal"] = 2
        let center = BackupCenter(store: store, directory: directory)
        #expect(center.undoPoint == nil)
        let plan = center.plan(try backup(incoming), mode: mode, today: today)
        #expect(store.data == sample(2), "Die Vorschau speichert nichts")
        try center.apply(plan)
        #expect(store.data[.history].count == 6)
        #expect(store.data.meta["weekGoal"] == (mode == .merge ? 5 : 2))
        try center.markExported(on: today)
        #expect(!center.hasChangesSinceImport)

        // Rückgängig geht auch nach einem Neustart.
        let reopened = try DataStore(url: url), later = BackupCenter(store: reopened, directory: directory)
        #expect(later.undoPoint != nil && !later.hasChangesSinceImport)
        try reopened.update { $0[.weights].append(["date": "2027-01-04", "kg": 79]) }
        #expect(later.hasChangesSinceImport)
        try later.undo()
        #expect(reopened.data == sample(2) && later.undoPoint == nil)
        #expect(try DataStore(url: url).data == sample(2))
        #expect(BackupCenter(store: reopened, directory: directory).undoPoint == nil)
    }

    @Test func failedImportKeepsDataAndEarlierUndo() throws {
        let store = try DataStore(url: url, today: today), center = BackupCenter(store: store, directory: directory)
        try center.apply(center.plan(try backup(sample(3)), mode: .replace, today: today))
        // Ohne Ordner lässt sich der alte Stand nicht ablegen, also darf auch nichts importiert werden.
        let broken = BackupCenter(store: store, directory: directory.appending(path: "fehlt"))
        #expect(throws: (any Error).self) { try broken.apply(broken.plan(try backup(sample(9)), mode: .replace, today: today)) }
        #expect(store.data[.history].count == 3 && center.undoPoint != nil)
    }

    @Test func damagedStoreIsNotOverwritten() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let junk = Data(repeating: 7, count: 5000)
        try junk.write(to: url)
        #expect(throws: (any Error).self) { try DataStore(url: url) }
        #expect(try Data(contentsOf: url) == junk)
    }

    @Test func exportReadsBackFromAFile() async throws {
        let store = try DataStore(url: url, today: today), center = BackupCenter(store: store, directory: directory)
        try store.update { $0 = sample(400) }
        let file = directory.appending(path: BackupCenter.fileName(for: today))
        try center.exportFile().write(to: file)
        #expect(try await BackupCenter.read(file).data == store.data)
        await #expect(throws: Backup.Problem.self) {
            try Data("kein json".utf8).write(to: file)
            return try await BackupCenter.read(file)
        }
    }
}
