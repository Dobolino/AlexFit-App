import AlexFitCore
import Foundation
import HealthKit
import Observation

/// Was AlexFit in Apple Health angelegt hat. Gehört zu diesem iPhone und steht darum nicht in der Sicherung.
struct HealthLedger: Codable, Equatable {
    /// Eingeschaltete Funktionen und seit wann. Ältere Einträge kommen nur einzeln und auf Wunsch dazu.
    var enabled: [String: Date] = [:]
    /// Funktionen, deren Erlaubnis schon einmal gefragt wurde.
    var asked: Set<HealthFeature> = []
    /// Kennung und Stand des Eintrags in Apple Health.
    var written: [String: String] = [:]
    var questions: [String: [HealthOverlap]] = [:]
    /// Antworten auf Überschneidungen und Einträge, die von Hand gewählt wurden.
    var approved: Set<String> = []
    var declined: Set<String> = []
}

/// Hält Apple Health auf dem Stand von AlexFit. Ohne Erlaubnis läuft alles andere normal weiter.
@MainActor
@Observable
final class HealthSync {
    enum Status: Equatable { case off, saved, question([HealthOverlap]), declined, waiting, available, impossible(HealthGap) }

    private(set) var ledger: HealthLedger
    /// Zuletzt gelesene Werte für «Heute».
    private(set) var today: HealthDay?
    /// Grund, falls etwas nicht gesichert werden konnte. Der nächste Versuch folgt von selbst.
    private(set) var problem: String?
    var message: String?
    /// Funktion, für die gerade das Erlaubnisfenster von Apple offen ist oder geladen wird.
    private(set) var asking: HealthFeature?

    @ObservationIgnored let gateway: any HealthGateway
    @ObservationIgnored private let store: DataStore
    @ObservationIgnored private let url: URL
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var runsAgain = false

    init(store: DataStore, directory: URL, gateway: any HealthGateway = HealthKitGateway()) {
        self.store = store; self.gateway = gateway
        url = directory.appending(path: "Health.json")
        ledger = (try? JSONDecoder().decode(HealthLedger.self, from: Data(contentsOf: url))) ?? HealthLedger()
    }

    private func edit(_ change: (inout HealthLedger) -> Void) {
        var new = ledger
        change(&new)
        guard new != ledger else { return }
        ledger = new
        do {
            try JSONEncoder().encode(new).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch { problem = "Der Stand für Apple Health liess sich nicht speichern." }
    }

    // MARK: Ein und aus

    func isOn(_ feature: HealthFeature) -> Bool { gateway.isAvailable && ledger.enabled[feature.rawValue] != nil }

    /// Fragt die Erlaubnis und schaltet ein. Nur ab jetzt entstandene Einträge werden automatisch gesichert.
    func turnOn(_ feature: HealthFeature, at now: Date = .now) async {
        guard await ask(for: feature) else { return }
        edit { $0.enabled[feature.rawValue] = now }
        if feature == .daily { await refreshToday() }
        await sync()
    }
    func turnOff(_ feature: HealthFeature) {
        edit { ledger in
            ledger.enabled[feature.rawValue] = nil
            if feature == .workouts { ledger.questions = [:] }
        }
        if feature == .daily { today = nil }
        problem = nil
    }
    /// Schreiberlaubnis für eine Trainingssitzung. Das automatische Sichern bleibt, wie es ist.
    func allowSession() async -> Bool { await ask(for: .workouts) && gateway.mayWrite(.strength(name: "")) }
    private func ask(for feature: HealthFeature) async -> Bool {
        guard gateway.isAvailable else { message = "Apple Health ist auf diesem Gerät nicht verfügbar."; return false }
        guard asking == nil else { return false }
        asking = feature
        defer { asking = nil }
        do {
            try await gateway.requestAccess(for: ledger.asked.union([feature]))
            edit { $0.asked.insert(feature) }
            return true
        } catch {
            message = "Das Erlaubnisfenster von Apple Health liess sich nicht öffnen. Versuche es nochmals."
            return false
        }
    }
    /// Bei fehlender Schreiberlaubnis. Ob Lesen erlaubt ist, verrät Apple nicht.
    func lacksPermission(_ feature: HealthFeature) -> Bool {
        guard isOn(feature) else { return false }
        return switch feature {
        case .workouts: !gateway.mayWrite(.strength(name: ""))
        case .body: !gateway.mayWrite(.weight(kg: 0)) && !gateway.mayWrite(.bodyFat(percent: 0))
        default: false
        }
    }

    // MARK: Abgleich

    private func feature(_ item: HealthItem) -> HealthFeature { item.isWorkout ? .workouts : .body }
    private func isWanted(_ item: HealthItem) -> Bool {
        guard let since = ledger.enabled[feature(item).rawValue], !ledger.declined.contains(item.id) else { return false }
        return item.end >= since || ledger.written[item.id] != nil || ledger.approved.contains(item.id)
    }

    /// Schreibt Neues, ersetzt Geändertes und löscht eigene Einträge, die es in AlexFit nicht mehr gibt.
    func sync() async {
        guard !isRunning else { runsAgain = true; return }
        isRunning = true
        defer { isRunning = false }
        repeat {
            runsAgain = false
            await syncOnce()
        } while runsAgain
    }

    private func syncOnce() async {
        guard isOn(.workouts) || isOn(.body) else { return }
        let items = store.data.healthItems(), ids = Set(items.map(\.id))
        edit { ledger in ledger.questions = ledger.questions.filter { ids.contains($0.key) } }
        var failure: String?
        for item in items where isWanted(item) && ledger.written[item.id] != item.fingerprint && gateway.mayWrite(item.content) {
            do {
                if item.isWorkout, ledger.written[item.id] == nil, !ledger.approved.contains(item.id) {
                    let overlaps = try await gateway.overlaps(with: item)
                    guard overlaps.isEmpty else {
                        edit { $0.questions[item.id] = overlaps }
                        continue
                    }
                }
                try await gateway.save(item, version: Int(Date.now.timeIntervalSince1970 * 1000))
                edit { $0.written[item.id] = item.fingerprint; $0.questions[item.id] = nil }
            } catch {
                failure = Self.text(error)
                if Self.isLocked(error) { break }
            }
        }
        // Nach dem Schreiben nochmals prüfen: Inzwischen kann sich der Bestand geändert haben.
        let current = Set(store.data.healthItems().map(\.id))
        for id in ledger.written.keys.sorted() where !current.contains(id) && isOn(id.hasPrefix("weight-") || id.hasPrefix("bodyfat-") ? .body : .workouts) {
            do {
                try await gateway.delete(id: id)
                edit { $0.written[id] = nil; $0.approved.remove(id) }
            } catch {
                failure = Self.text(error)
                if Self.isLocked(error) { break }
            }
        }
        problem = failure
    }

    private static func isLocked(_ error: any Error) -> Bool { (error as? HKError)?.code == .errorDatabaseInaccessible }
    private static func text(_ error: any Error) -> String {
        isLocked(error) ? "Das iPhone war gesperrt. AlexFit versucht es beim nächsten Öffnen nochmals." : "Nicht alles liess sich in Apple Health sichern. AlexFit versucht es später nochmals.\n\(error.localizedDescription)"
    }

    /// Nach einem Import oder dessen Rücknahme: Was in AlexFit fehlt, bleibt in Apple Health stehen.
    func keepEntriesMissingInData() {
        let ids = Set(store.data.healthItems().map(\.id))
        edit { ledger in ledger.written = ledger.written.filter { ids.contains($0.key) } }
    }

    // MARK: Einzelne Einträge

    /// Offene Fragen mit dem passenden Eintrag, neueste zuerst.
    var openQuestions: [(item: HealthItem, overlaps: [HealthOverlap])] {
        guard isOn(.workouts), !ledger.questions.isEmpty else { return [] }
        return store.data.healthItems().compactMap { item in ledger.questions[item.id].map { (item, $0) } }.sorted { $0.item.start > $1.item.start }
    }
    func answer(_ id: String, saves: Bool) async {
        edit { ledger in
            ledger.questions[id] = nil
            if saves { ledger.approved.insert(id); ledger.declined.remove(id) } else { ledger.declined.insert(id) }
        }
        if saves { await sync() }
    }
    /// Sichert einen einzelnen älteren Eintrag. Überschneidungen werden auch hier zuerst gezeigt.
    func add(_ item: HealthItem) async {
        do {
            let overlaps = ledger.declined.contains(item.id) ? [] : try await gateway.overlaps(with: item)
            if overlaps.isEmpty { await answer(item.id, saves: true) } else { edit { $0.questions[item.id] = overlaps } }
        } catch { message = Self.text(error) }
    }

    func status(of raw: JSONValue, from kind: RecordKind) -> Status {
        switch HealthItem.workout(raw, from: kind) {
        case .failure(let gap): return gap == .fromHealth || isOn(.workouts) ? .impossible(gap) : .off
        case .success(let item):
            guard isOn(.workouts) else { return .off }
            if let overlaps = ledger.questions[item.id] { return .question(overlaps) }
            if ledger.declined.contains(item.id) { return .declined }
            if ledger.written[item.id] == item.fingerprint { return .saved }
            return isWanted(item) ? .waiting : .available
        }
    }

    // MARK: Lesen

    /// Schlaf zählt von gestern 18 Uhr bis heute 18 Uhr zur heutigen Nacht.
    func refreshToday(at now: Date = .now) async {
        guard isOn(.daily) else { return }
        let start = Calendar.current.startOfDay(for: now)
        let night = DateInterval(start: start.addingTimeInterval(-6 * 3600), end: start.addingTimeInterval(18 * 3600))
        // Bei gesperrtem iPhone ist Health nicht lesbar. Dann bleibt der letzte Stand stehen.
        if let day = try? await gateway.day(DateInterval(start: start, end: max(now, start)), night: night), isOn(.daily) { today = day }
    }
    func heartRate(for item: HealthItem) async -> HeartRate? {
        guard isOn(.pulse), item.isWorkout else { return nil }
        return try? await gateway.heartRate(from: item.start, to: item.end)
    }

    func findWeights() async -> [ForeignWeight]? {
        await find(.importWeights) { store.data.newWeights(try await gateway.weights(since: .now.addingTimeInterval(-365 * 86_400))) }
    }
    func findWorkouts() async -> [(workout: ForeignWorkout, isKnown: Bool)]? {
        await find(.importWorkouts) { store.data.newWorkouts(try await gateway.workouts(since: .now.addingTimeInterval(-90 * 86_400))) }
    }
    private func find<Value>(_ feature: HealthFeature, _ search: () async throws -> Value) async -> Value? {
        guard await ask(for: feature) else { return nil }
        do { return try await search() } catch {
            message = "Apple Health liess sich nicht lesen.\n\(error.localizedDescription)"
            return nil
        }
    }
}
