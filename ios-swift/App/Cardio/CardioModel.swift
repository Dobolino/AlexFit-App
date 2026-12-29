import AlexFitCore
import Foundation
import Observation

/// Bindeglied zwischen Speicher und laufender Cardio-Einheit. Jede Änderung wird sofort gespeichert.
@MainActor
@Observable
final class CardioModel {
    let store: DataStore
    /// Nach einem Neustart entscheidest du, wie es weitergeht. Bis dahin bleibt der letzte Stand unverändert.
    private(set) var asksToContinue: Bool
    private(set) var saved: CardioEntry?
    var message: String?
    /// Zählen Wechsel und Abschluss, damit das iPhone dazu vibriert.
    private(set) var phaseChanges = 0
    private(set) var completions = 0

    init(store: DataStore) {
        self.store = store
        asksToContinue = store.data.activeCardio?.status == .running
    }

    var session: CardioSession? { store.data.activeCardio }
    var isRunning: Bool { session?.status == .running && !asksToContinue }

    static func milliseconds(_ date: Date = .now) -> Int { Int(date.timeIntervalSince1970 * 1000) }

    /// Der Stand zu einem Zeitpunkt, nur für die Anzeige.
    func state(at date: Date) -> CardioSession? {
        guard var session else { return nil }
        if !asksToContinue { session.sync(at: Self.milliseconds(date)) }
        return session
    }

    func start(_ type: CardioType, intervals: CardioSession.Intervals?) {
        guard session == nil else { return }
        saved = nil
        write { $0.activeCardio = CardioSession(type: type, intervals: intervals, at: Self.milliseconds()) }
    }
    func pause() { edit { $0.pause(at: Self.milliseconds()) } }
    func resume() { edit { $0.resume(at: Self.milliseconds()) } }
    func skip() { edit { $0.skip(at: Self.milliseconds()) } }
    func finish() { edit { $0.finish(at: Self.milliseconds()) } }
    func sync() { if isRunning { edit { $0.sync(at: Self.milliseconds()) } } }

    /// Läuft bis zum nächsten Wechsel, längstens zehn Sekunden, und speichert dann den Stand.
    func waitForChange() async {
        guard isRunning, let session else { return }
        let rest = session.phaseEndsAt.map { max(0, $0 - Self.milliseconds()) } ?? 10_000
        try? await Task.sleep(for: .milliseconds(min(rest, 10_000)))
        guard !Task.isCancelled else { return }
        sync()
        guard let new = self.session, new.phase != session.phase || new.round != session.round || new.status != session.status else { return }
        if new.status == .finished { completions += 1 } else { phaseChanges += 1 }
    }

    // MARK: Nach einem Neustart

    func continueRunning() { asksToContinue = false; sync() }
    func returnToLastState() { asksToContinue = false; edit { $0.pauseAtLastSync() } }
    /// Beendet beim letzten gespeicherten Stand, damit eine vergessene Einheit nicht stundenlang wird.
    func finishAfterRestart() { returnToLastState(); finish() }

    // MARK: Abschluss

    func save(km: Double?, meters: Double?, intensity: CardioEntry.Intensity?, note: String) {
        var entry: CardioEntry?
        write { entry = try $0.saveCardioSession(km: km, meters: meters, intensity: intensity, note: note) }
        if let entry { saved = entry; completions += 1 }
    }
    func discard() { write { $0.activeCardio = nil } }
    func dismissSaved() { saved = nil }

    private func edit(_ change: (inout CardioSession) -> Void) {
        guard var session else { return }
        change(&session)
        write { $0.activeCardio = session }
    }
    private func write(_ change: (inout AppData) throws -> Void) {
        do { try store.update(change) } catch { message = AppState.text(error) }
    }
}
