import AlexFitCore
import Foundation
import Observation

/// Bindeglied zwischen Speicher und laufendem Training. Jede Änderung wird sofort gespeichert.
@MainActor
@Observable
final class WorkoutModel {
    let store: DataStore
    var isPresented: Bool
    /// Vom Benutzer gewählter Satz. Ohne Auswahl gilt der nächste offene.
    private var selection: SetPosition? { didSet { if selection != oldValue { didSelect() } } }
    @ObservationIgnored var didSelect: () -> Void = {}
    private(set) var summary: WorkoutSummary?
    var message: String?
    /// Zählt abgelaufene Pausen und erledigte Sätze, damit das iPhone dazu vibriert.
    private(set) var finishedRests = 0
    private(set) var finishedSets = 0
    private(set) var finishedHolds = 0
    /// Laufende Haltezeit einer Übung auf Sekunden.
    private(set) var hold: ClosedRange<Date>?
    @ObservationIgnored private var cache: (history: [JSONValue], coach: JSONValue, meta: JSONValue, context: WorkoutDraft.Context)?

    init(store: DataStore) {
        self.store = store
        isPresented = store.data.activeWorkout != nil
    }

    var workout: ActiveWorkout? { store.data.activeWorkout }

    var context: WorkoutDraft.Context {
        let data = store.data
        if let cache, cache.history == data[.history], cache.coach == data.coach, cache.meta == data.meta { return cache.context }
        let context = data.workoutContext(today: Day(.now))
        cache = (data[.history], data.coach, data.meta, context)
        return context
    }

    /// Der Satz, der gross angezeigt wird.
    var position: SetPosition? {
        guard let draft = workout?.draft else { return nil }
        let blocked = context.blocked
        if let selection, draft.exercises.indices.contains(selection.exercise),
           draft.exercises[selection.exercise].sets.indices.contains(selection.set),
           !blocked.contains(draft.exercises[selection.exercise].definition.name) { return selection }
        return draft.nextOpenSet(blocked: blocked)
    }

    /// Zeitraum der laufenden Pause.
    var rest: ClosedRange<Date>? {
        guard let workout, let end = workout.restEndsAt, end > Self.now else { return nil }
        return Date(milliseconds: min(workout.restStartedAt ?? Self.now, end))...Date(milliseconds: end)
    }

    private static var now: Double { (Date.now.timeIntervalSince1970 * 1000).rounded(.down) }

    // MARK: Start und Ende

    /// Liefert den Grund, falls das Training nicht starten kann.
    func start(dayID: String, today: Day) -> String? {
        begin { try $0.startWorkout(dayID: dayID, at: .now, today: today) }
    }

    private func begin(_ change: (inout AppData) throws -> Void) -> String? {
        do {
            try store.update(change)
            selection = nil
            summary = nil
            isPresented = true
            return nil
        } catch {
            return AppState.text(error)
        }
    }

    func finish() {
        do {
            var result: WorkoutSummary?
            try store.update { result = try $0.finishWorkout(at: .now, today: Day(.now)) }
            summary = result
        } catch let error as FinishError {
            message = error.rawValue
        } catch {
            message = "Training nicht gespeichert. Dein laufendes Training bleibt erhalten.\n\(error.localizedDescription)"
        }
    }

    func discard() {
        do {
            try store.update { $0.activeWorkout = nil }
            isPresented = false
        } catch {
            message = "Der Entwurf konnte nicht gelöscht werden. Dein Training bleibt erhalten."
        }
    }

    func dismissed() {
        hold = nil
        summary = nil
        selection = nil
    }

    // MARK: Sätze

    func select(_ position: SetPosition?) {
        hold = nil
        selection = position
    }

    func updateSet(_ position: SetPosition, _ change: (inout DraftSet) -> Void) {
        selection = position
        edit { change(&$0.draft.exercises[position.exercise].sets[position.set]) }
    }

    func toggleSet(_ position: SetPosition) {
        let context = context, fallback = store.data.meta["defaultRestTime"]?.integer ?? TrainingPlan.defaultRestSeconds
        edit { workout in
            let isDone = try workout.draft.toggleSet(position, context: context)
            if isDone, workout.draft.nextOpenSet(blocked: context.blocked) != nil {
                workout.startRest(seconds: workout.draft.exercises[position.exercise].definition.restSeconds ?? fallback, at: Self.now)
            } else {
                workout.endRest()
            }
            selection = isDone ? nil : position
            if isDone { finishedSets += 1 }
        }
    }

    func addSet(to exercise: Int) {
        let context = context
        edit { try $0.draft.addSet(to: exercise, context: context) }
    }
    func removeLastSet(from exercise: Int) { edit { try $0.draft.removeLastSet(from: exercise) } }
    func copyLastSet(in exercise: Int) {
        let context = context
        edit { try $0.draft.copyLastSet(in: exercise, context: context) }
    }
    func swap(_ exercise: Int, to name: String) {
        let context = context
        edit { try $0.draft.swapExercise(at: exercise, to: name, context: context) }
        selection = SetPosition(exercise: exercise, set: 0)
    }

    func add(_ exercise: ExerciseTemplate) {
        let context = context
        edit { try $0.draft.addExercise(exercise, context: context) }
        if let count = workout?.draft.exercises.count { selection = SetPosition(exercise: count - 1, set: 0) }
    }
    func removeExercise(at index: Int) {
        hold = nil
        selection = nil
        edit { try $0.draft.removeExercise(at: index) }
    }

    // MARK: Vorlagen

    /// Startet eine eigene Vorlage. Liefert den Grund, falls es nicht geht.
    func start(templateID: String, today: Day) -> String? {
        begin { try $0.startTemplate(templateID, at: .now, today: today) }
    }
    func saveTemplate(named name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        do { try store.update { $0.saveTemplate(named: name, at: .now, today: Day(.now)) } } catch { message = AppState.text(error) }
    }
    /// Macht das eben beendete, veränderte Training zum neuen Standard.
    func saveAsStandard(_ draft: WorkoutDraft) -> Bool {
        do {
            try store.update { $0.saveStandardPlan(draft, at: .now, today: Day(.now)) }
            return true
        } catch {
            message = AppState.text(error)
            return false
        }
    }

    // MARK: Uhr, Pause, Notiz

    func toggleClock() { edit { $0.runningSince == nil ? $0.resume(at: Self.now) : $0.pause(at: Self.now) } }
    func extendRest() { edit { $0.extendRest(by: 30) } }
    func skipRest() { edit { $0.endRest() } }
    func setNote(_ note: String) { if workout?.note != note { edit { $0.note = note } } }

    /// Wartet auf das Ende der Pause. Nach einer Unterbrechung zählt die echte Uhrzeit.
    func waitForRestEnd() async {
        guard let end = workout?.restEndsAt else { return }
        try? await Task.sleep(for: .milliseconds(max(0, end - Self.now)))
        guard !Task.isCancelled, workout?.restEndsAt == end else { return }
        if Self.now - end < 3000 { finishedRests += 1 }
        skipRest()
    }

    /// Startet die Haltezeit. Ohne Eingabe gilt das Ziel der Übung.
    func startHold(_ position: SetPosition) {
        guard let exercise = workout?.draft.exercises[position.exercise] else { return }
        let seconds = exercise.sets[position.set].amount ?? exercise.definition.targetSeconds ?? 30
        updateSet(position) { $0.amount = seconds }
        hold = .now...Date.now.addingTimeInterval(Double(seconds))
    }
    func stopHold() { hold = nil }
    func waitForHoldEnd() async {
        guard let current = hold else { return }
        try? await Task.sleep(for: .seconds(max(0, current.upperBound.timeIntervalSinceNow)))
        guard !Task.isCancelled, hold == current else { return }
        hold = nil
        finishedHolds += 1
    }

    private func edit(_ change: (inout ActiveWorkout) throws -> Void) {
        guard var workout else { return }
        do {
            try change(&workout)
            try store.update { $0.activeWorkout = workout }
        } catch let error as DraftError {
            message = error.rawValue
        } catch {
            message = "Änderung nicht gespeichert.\n\(error.localizedDescription)"
        }
    }
}

extension Date {
    init(milliseconds: Double) { self.init(timeIntervalSince1970: milliseconds / 1000) }
}
