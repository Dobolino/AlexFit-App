import AlexFitCore
import Foundation
import HealthKit
import Testing
@testable import AlexFit

/// Ersatz für Apple Health. Merkt sich, was AlexFit schreibt und löscht.
final class FakeHealth: HealthGateway, @unchecked Sendable {
    var isAvailable = true
    var asked: [Set<HealthFeature>] = []
    var allowed = true
    var entries: [String: HealthItem] = [:]
    var saves = 0
    var others: [HealthOverlap] = []
    var failure: (any Error)?
    var foundWeights: [ForeignWeight] = []
    var values = HealthDay(sleepSeconds: 27_000)

    func requestAccess(for features: Set<HealthFeature>) async throws { asked.append(features) }
    func mayWrite(_ content: HealthItem.Content) -> Bool { allowed }
    func overlaps(with item: HealthItem) async throws -> [HealthOverlap] { others.filter { $0.start < item.end && $0.end > item.start } }
    func save(_ item: HealthItem, version: Int) async throws {
        if let failure { throw failure }
        entries[item.id] = item
        saves += 1
    }
    func delete(id: String) async throws {
        if let failure { throw failure }
        entries[id] = nil
    }
    func day(_ day: DateInterval, night: DateInterval) async throws -> HealthDay { values }
    func heartRate(from start: Date, to end: Date) async throws -> HeartRate? { HeartRate(average: 120, maximum: 150) }
    func weights(since: Date) async throws -> [ForeignWeight] { foundWeights }
    func workouts(since: Date) async throws -> [ForeignWorkout] { [] }
}

/// Alle Daten sind erfunden.
@MainActor
@Suite final class HealthSyncTests {
    let directory = FileManager.default.temporaryDirectory.appending(path: "AlexFitHealth-\(UUID().uuidString)")
    private let fake = FakeHealth()
    let today = Day(.now)
    let longAgo = Date.now.addingTimeInterval(-86_400)
    private func makeState() throws -> AppState { try AppState(storeURL: directory.appending(path: "Test.store"), gateway: fake, signals: FakeSignals(), saveWidget: { _ in }) }

    deinit { try? FileManager.default.removeItem(at: directory) }

    /// Eine beendete Einheit. Sie begann vor zehn Minuten und dauerte `seconds`.
    private func ride(_ state: AppState, seconds: Int = 60, minutesAgo: Int = 10) throws {
        let start = CardioModel.milliseconds() - minutesAgo * 60_000
        var session = CardioSession(type: .cycling, at: start)
        session.finish(at: start + seconds * 1000)
        try state.store.update { data in
            data.activeCardio = session
            try data.saveCardioSession(km: 1, intensity: nil, note: "")
        }
    }

    @Test func nothingHappensUntilTurnedOn() async throws {
        let state = try makeState()
        try ride(state)
        await state.health.sync()
        await state.health.refreshToday()
        #expect(fake.asked.isEmpty && fake.entries.isEmpty && state.health.today == nil)
        #expect(state.health.status(of: state.store.data[.cardio][0], from: .cardio) == .off)
        // Jede Funktion fragt nur ihre eigene Erlaubnis.
        await state.health.turnOn(.daily)
        #expect(fake.asked == [[.daily]] && state.health.today?.sleepSeconds == 27_000 && !state.health.isOn(.workouts))
        // Frühere Funktionen bleiben in der Anfrage, sonst verwirft Apple Health deren Erlaubnis.
        await state.health.turnOn(.body)
        _ = await state.health.findWeights()
        #expect(fake.asked.last == [.daily, .body, .importWeights])
    }

    @Test func savesUpdatesAndDeletesOnce() async throws {
        let state = try makeState()
        await state.health.turnOn(.workouts, at: longAgo)
        try ride(state)
        await state.health.sync()
        await state.health.sync()
        #expect(fake.entries.count == 1 && fake.saves == 1)
        let raw = state.store.data[.cardio][0]
        #expect(state.health.status(of: raw, from: .cardio) == .saved)
        var entry = state.store.data.cardioEntries[0]
        entry.km = 2
        try state.store.update { try $0.saveCardio(entry, replacing: raw, id: "x") }
        await state.health.sync()
        #expect(fake.entries.count == 1 && fake.saves == 2 && fake.entries.values.first?.content == .cardio(.cycling, meters: 2000))
        // Auch nach einem Neustart entsteht nichts doppelt.
        let restarted = try makeState()
        await restarted.health.sync()
        #expect(fake.saves == 2)
        try restarted.store.update { _ = $0.delete($0[.cardio][0], from: .cardio) }
        await restarted.health.sync()
        #expect(fake.entries.isEmpty)
    }

    @Test func olderEntriesOnlyOnRequest() async throws {
        let state = try makeState()
        try ride(state)
        await state.health.turnOn(.workouts)
        #expect(fake.entries.isEmpty)
        let raw = state.store.data[.cardio][0]
        #expect(state.health.status(of: raw, from: .cardio) == .available)
        await state.health.add(try HealthItem.workout(raw, from: .cardio).get())
        #expect(fake.entries.count == 1 && state.health.status(of: raw, from: .cardio) == .saved)
    }

    @Test func overlapsAreAskedFirst() async throws {
        let state = try makeState()
        await state.health.turnOn(.workouts, at: longAgo)
        fake.others = [HealthOverlap(name: "Radfahren", source: "Uhr", start: .now.addingTimeInterval(-590), end: .now)]
        try ride(state)
        try ride(state, minutesAgo: 60)
        await state.health.sync()
        #expect(fake.entries.count == 1 && state.health.openQuestions.count == 1)
        let id = try #require(state.health.openQuestions.first?.item.id)
        await state.health.answer(id, saves: false)
        await state.health.sync()
        #expect(fake.entries.count == 1 && state.health.openQuestions.isEmpty)
        // Die Antwort lässt sich später ändern.
        let raw = try #require(state.store.data[.cardio].first { state.health.status(of: $0, from: .cardio) == .declined })
        await state.health.add(try HealthItem.workout(raw, from: .cardio).get())
        #expect(fake.entries.count == 2)
    }

    @Test func worksWithoutPermissionAndCatchesUp() async throws {
        let state = try makeState()
        fake.allowed = false
        await state.health.turnOn(.workouts, at: longAgo)
        try ride(state)
        await state.health.sync()
        #expect(fake.entries.isEmpty && state.health.lacksPermission(.workouts) && state.health.problem == nil && state.store.data[.cardio].count == 1)
        fake.allowed = true
        fake.failure = HKError(.errorDatabaseInaccessible)
        await state.health.sync()
        #expect(fake.entries.isEmpty && state.health.problem != nil)
        fake.failure = nil
        await state.health.sync()
        #expect(fake.entries.count == 1 && state.health.problem == nil)
    }

    @Test func weightsAreSavedAndAdoptedWithoutEcho() async throws {
        let state = try makeState()
        await state.health.turnOn(.body, at: longAgo)
        try state.store.update { try $0.saveWeight(WeightEntry(date: today, kg: 80, bodyFat: 20), note: "", at: .now) }
        await state.health.sync()
        #expect(Set(fake.entries.keys) == ["weight-\(today.iso)", "bodyfat-\(today.iso)"])
        try state.store.update { data in try data.saveWeight(WeightEntry(date: today, kg: 80), note: "", at: .now) }
        await state.health.sync()
        #expect(Array(fake.entries.keys) == ["weight-\(today.iso)"])
        fake.foundWeights = [ForeignWeight(date: .now, kg: 81, bodyFat: nil, source: "Waage"), ForeignWeight(date: .now.addingTimeInterval(-3 * 86_400), kg: 82, bodyFat: nil, source: "Waage")]
        let found = try #require(await state.health.findWeights())
        #expect(found.map(\.kg) == [82])
        try state.store.update { try $0.adopt(found[0]) }
        await state.health.sync()
        #expect(state.store.data.weights.count == 2 && fake.entries.count == 1)
    }

    @Test func importsNeverDeleteInHealth() async throws {
        let state = try makeState()
        await state.health.turnOn(.workouts, at: longAgo)
        try ride(state)
        await state.health.sync()
        let empty = try Backup(file: Backup.file(for: AppData(startingOn: today), exportedAt: .now))
        try state.backups.apply(state.backups.plan(empty, mode: .replace))
        await state.health.sync()
        #expect(state.store.data[.cardio].isEmpty && fake.entries.count == 1)
        try state.backups.undo()
        await state.health.sync()
        #expect(state.store.data[.cardio].count == 1 && fake.entries.count == 1)
    }

    @Test func turnedOffMeansUntouched() async throws {
        let state = try makeState()
        await state.health.turnOn(.workouts, at: longAgo)
        try ride(state)
        await state.health.sync()
        state.health.turnOff(.workouts)
        try state.store.update { _ = $0.delete($0[.cardio][0], from: .cardio) }
        await state.health.sync()
        #expect(fake.entries.count == 1)
    }

    @Test func overlappingSleepCountsOnce() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        func part(_ from: Double, _ to: Double) -> DateInterval { DateInterval(start: start + from, end: start + to) }
        let night = part(0, 1000)
        #expect(DateInterval.covered([part(100, 300), part(200, 400), part(150, 250), part(900, 1200), part(-50, 10)], within: night) == 410)
        #expect(DateInterval.covered([], within: night) == 0)
    }
}
