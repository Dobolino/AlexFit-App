import AlexFitCore
import Foundation
import HealthKit
import Observation
import UIKit
import WidgetKit

/// Hält Mitteilungen, Wecker, Live-Aktivität und Widget auf dem Stand der Daten.
/// Ohne Erlaubnis läuft alles andere normal weiter.
@MainActor
@Observable
final class SignalCenter {
    private(set) var settings: SignalSettings
    /// Vom Benutzer abgelehnte Erlaubnisse, für den Hinweis in den Einstellungen.
    private(set) var notificationsDenied = false
    private(set) var alarmsDenied = false
    /// Während ein Erlaubnisfenster offen ist
    private(set) var isAsking = false
    var message: String?

    @ObservationIgnored private let gateway: any SignalGateway
    @ObservationIgnored private let store: DataStore
    @ObservationIgnored private let workout: WorkoutModel
    @ObservationIgnored private let cardio: CardioModel
    @ObservationIgnored private let health: HealthSync
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let saveWidget: @Sendable (WidgetSnapshot) -> Void
    /// Ob AlexFit gerade offen und sichtbar ist. Dann vibriert die App selbst.
    @ObservationIgnored private(set) var isActive = true

    // Zuletzt übergebener Stand. Gleiches wird nicht nochmals geschickt.
    @ObservationIgnored private var sentRest: RestPlan?
    @ObservationIgnored private var sentIntervals: [SignalNote]?
    @ObservationIgnored private var sentActivity: ActivityPlan??
    @ObservationIgnored private var sentPlan: PlanInput?
    /// Aufträge laufen nacheinander, damit der letzte Stand gewinnt.
    @ObservationIgnored private var queue: Task<Void, Never>?
    @ObservationIgnored private var planTask: Task<Void, Never>?

    private struct RestPlan: Equatable { let mode: SignalSettings.Rest; let note: SignalNote? }
    private struct ActivityPlan: Equatable { let activity: TrainingActivity; let state: TrainingActivity.ContentState; let mayStart: Bool
        static func == (a: Self, b: Self) -> Bool { a.activity.id == b.activity.id && a.state == b.state && a.mayStart == b.mayStart }
    }
    private struct PlanInput: Equatable { let data: AppData; let reminders: [Int: Int]; let today: Day; let running: String? }

    static let settingsKey = "signals"

    init(store: DataStore, workout: WorkoutModel, cardio: CardioModel, health: HealthSync, gateway: any SignalGateway = SystemSignals(),
         defaults: UserDefaults = .standard, saveWidget: @escaping @Sendable (WidgetSnapshot) -> Void = SignalCenter.saveWidget) {
        self.store = store; self.workout = workout; self.cardio = cardio; self.health = health
        self.gateway = gateway; self.defaults = defaults; self.saveWidget = saveWidget
        settings = defaults.data(forKey: Self.settingsKey).flatMap { try? JSONDecoder().decode(SignalSettings.self, from: $0) } ?? SignalSettings()
        store.didChange = { [weak self] in self?.refresh() }
        workout.didSelect = { [weak self] in self?.refresh() }
    }

    // MARK: Einstellungen

    private func edit(_ change: (inout SignalSettings) -> Void) {
        change(&settings)
        if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: Self.settingsKey) }
        refresh()
    }

    func setReminder(_ weekday: Int, isOn: Bool) async {
        if isOn { guard await mayNotify() else { return } }
        edit { $0.reminders[weekday] = isOn ? $0.time(on: weekday) : nil }
    }
    func setTime(_ minute: Int, on weekday: Int) {
        edit { settings in
            settings.times[weekday] = minute
            if settings.reminders[weekday] != nil { settings.reminders[weekday] = minute }
        }
    }
    /// Ohne Erlaubnis für den Wecker kommt eine normale Mitteilung.
    func setRest(_ mode: SignalSettings.Rest) async {
        guard !isAsking else { return }
        var mode = mode
        if mode == .alarm {
            isAsking = true
            let isAllowed = if let known = gateway.mayAlarm { known } else { await gateway.askToAlarm() }
            isAsking = false
            alarmsDenied = !isAllowed
            if !isAllowed {
                mode = .notification
                message = "Der Wecker ist nicht erlaubt. AlexFit nimmt dafür eine normale Mitteilung. In den Einstellungen des iPhones kannst du ihn bei AlexFit einschalten."
            }
        }
        if mode == .notification, await !mayNotify() { mode = .off }
        edit { $0.rest = mode; $0.hasChosenRest = true }
    }
    func setIntervals(_ isOn: Bool) async {
        if isOn { guard await mayNotify() else { return } }
        edit { $0.intervals = isOn }
    }
    func setShowsActivity(_ isOn: Bool) { edit { $0.showsActivity = isOn } }
    /// Die Trainingssitzung braucht die Schreiberlaubnis von Apple Health.
    func setStaysAwake(_ isOn: Bool) async {
        if isOn {
            guard await health.allowSession() else {
                message = health.gateway.isAvailable ? "Dafür braucht AlexFit in Apple Health die Erlaubnis, Trainings zu schreiben." : "Apple Health ist auf diesem Gerät nicht verfügbar."
                return
            }
        }
        edit { $0.staysAwake = isOn }
    }

    /// Fragt nur, wenn noch nie gefragt wurde.
    private func mayNotify() async -> Bool {
        guard !isAsking else { return false }
        isAsking = true
        defer { isAsking = false }
        let isAllowed = if let known = await gateway.mayNotify() { known } else { await gateway.askToNotify() }
        notificationsDenied = !isAllowed
        if !isAllowed { message = "Mitteilungen sind für AlexFit nicht erlaubt. Du kannst das in den Einstellungen des iPhones ändern." }
        return isAllowed
    }

    // MARK: Zustand der App

    func setActive(_ isActive: Bool) {
        guard isActive != self.isActive else { return }
        self.isActive = isActive
        // Beim Sperren bleibt nur kurz Zeit. iOS soll warten, bis alles übergeben ist.
        let task = isActive ? .invalid : UIApplication.shared.beginBackgroundTask()
        refresh()
        if isActive {
            gateway.clearShown(.rest)
            gateway.clearShown(.interval)
            Task { await checkPermissions() }
        }
        guard task != .invalid else { return }
        Task { await settle(); UIApplication.shared.endBackgroundTask(task) }
    }
    /// Erlaubnisse können in den Einstellungen des iPhones geändert worden sein.
    func checkPermissions() async {
        notificationsDenied = await gateway.mayNotify() == false
        alarmsDenied = gateway.mayAlarm == false
        if alarmsDenied, settings.rest == .alarm { edit { $0.rest = notificationsDenied ? .off : .notification } }
    }

    /// Wartet, bis alle Aufträge erledigt sind.
    func settle() async {
        while let current = queue { await current.value; if queue == current { break } }
    }
    func settlePlan() async { await planTask?.value; await settle() }
    private func enqueue(_ work: @escaping @MainActor () async -> Void) {
        queue = Task { [queue] in await queue?.value; await work() }
    }

    // MARK: Abgleich

    /// Vergleicht den gewünschten Stand mit dem zuletzt übergebenen und schickt nur Änderungen.
    func refresh() {
        refreshRest()
        // Nach einem Neustart gilt der alte Stand weiter, bis du entschieden hast.
        if !cardio.asksToContinue { refreshIntervals() }
        refreshActivity()
        refreshPlan()
    }

    private func refreshRest() {
        var note: SignalNote?
        if !isActive, settings.rest != .off, let rest = workout.rest {
            note = SignalNote(at: rest.upperBound, title: "Pause vorbei", body: SignalFaces.next(workout, data: store.data) ?? "Weiter geht's.")
        }
        let plan = RestPlan(mode: settings.rest, note: note)
        guard plan != sentRest else { return }
        // Der Wecker klingelt schon. Räumt AlexFit im Hintergrund die Pause auf, darf er dadurch nicht verstummen.
        if note == nil, !isActive, plan.mode == sentRest?.mode, let due = sentRest?.note?.at, due <= .now { return }
        sentRest = plan
        enqueue { [gateway] in
            // Lässt sich der Wecker nicht stellen, kommt eine normale Mitteilung.
            let isSet = await gateway.setAlarm(plan.mode == .alarm ? note : nil)
            await gateway.replace(.rest, with: isSet ? [] : note.map { [$0] } ?? [])
        }
    }

    private func refreshIntervals() {
        let session = cardio.session
        let isOn = cardio.isRunning && session?.mode == .intervals
        let notes = isOn && settings.intervals ? SignalFaces.notes(session!) : []
        if notes != sentIntervals {
            sentIntervals = notes
            enqueue { [gateway] in await gateway.replace(.interval, with: notes) }
        }
        // Läuft auch in der Pause weiter: Vom Sperrbildschirm aus lässt sich keine neue Sitzung zuverlässig starten.
        let needsAwake = settings.staysAwake && session?.mode == .intervals && session?.status != .finished
        let isAwake = gateway.keepAwake(needsAwake ? session?.type.health : nil)
        if isOn, settings.staysAwake, !isAwake, isActive { message = "Die Trainingssitzung liess sich nicht starten. Die Zeit läuft trotzdem richtig weiter." }
    }

    private func refreshActivity() {
        // Bis zur Antwort nach einem Neustart nichts verändern.
        if cardio.asksToContinue, workout.workout == nil { return }
        var plan: ActivityPlan?
        if settings.showsActivity, let (activity, state) = SignalFaces.activity(workout: workout, cardio: cardio, data: store.data) {
            plan = ActivityPlan(activity: activity, state: state, mayStart: isActive)
        }
        if let sentActivity, sentActivity == plan { return }
        sentActivity = .some(plan)
        enqueue { [gateway] in await gateway.show(plan?.activity, plan?.state, mayStart: plan?.mayStart ?? false) }
    }

    /// Erinnerungen und Widget. Rechnet abseits der Oberfläche und nur, wenn sich am Plan etwas ändert.
    private func refreshPlan() {
        var data = store.data
        let running = data.activeWorkout.map { "k" + $0.id } ?? data.activeCardio.map { "c\($0.startedAt)\($0.status == .finished)" }
        let full = data
        data.activeWorkout = nil
        data.activeCardio = nil
        let input = PlanInput(data: data, reminders: settings.reminders, today: Day(.now), running: running)
        guard input != sentPlan else { return }
        sentPlan = input
        let previous = planTask
        planTask = Task { [weak self, saveWidget] in
            await previous?.value
            let (notes, snapshot) = await Task.detached { SignalFaces.plan(full, reminders: input.reminders, now: .now) }.value
            guard let self, self.sentPlan == input else { return }
            saveWidget(snapshot)
            self.enqueue { [gateway = self.gateway] in await gateway.replace(.reminder, with: notes) }
        }
    }

    nonisolated static func saveWidget(_ snapshot: WidgetSnapshot) {
        guard snapshot != WidgetSnapshot.load() else { return }
        try? snapshot.save()
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.kind)
    }

    // MARK: Tasten der Live-Aktivität

    func perform(_ action: ActivityAction) async {
        switch action {
        case .completeSet:
            // Nur offene Sätze. Ein zweiter Druck soll nichts zurücknehmen.
            if workout.rest == nil, let position = workout.position, workout.workout?.draft.exercises[position.exercise].sets[position.set].isDone == false { workout.toggleSet(position) }
        case .extendRest: if workout.rest != nil { workout.extendRest() }
        case .skipRest: if workout.rest != nil { workout.skipRest() }
        case .pauseCardio:
            if cardio.asksToContinue { cardio.continueRunning() }
            cardio.pause()
        case .resumeCardio: cardio.resume()
        }
        refresh()
        await settle()
    }
}
