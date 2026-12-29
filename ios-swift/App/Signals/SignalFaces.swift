import AlexFitCore
import Foundation

/// Übersetzt den Stand der App in Texte für Mitteilungen, Live-Aktivität und Widget.
enum SignalFaces {
    // MARK: Live-Aktivität

    @MainActor static func activity(workout model: WorkoutModel, cardio: CardioModel, data: AppData) -> (TrainingActivity, TrainingActivity.ContentState)? {
        if let workout = model.workout {
            return (TrainingActivity(id: workout.id, kind: .strength, symbol: "dumbbell.fill"), strength(model, workout, data))
        }
        guard let session = cardio.session else { return nil }
        return (TrainingActivity(id: "c\(session.startedAt)", kind: .cardio, symbol: session.type.symbol), state(session))
    }

    @MainActor private static func strength(_ model: WorkoutModel, _ workout: ActiveWorkout, _ data: AppData) -> TrainingActivity.ContentState {
        let clock: TrainingActivity.Clock = workout.runningSince.map { .up(Date(milliseconds: $0)) } ?? .still(clock(Int(workout.elapsedSeconds)))
        guard let position = model.position else {
            return .init(now: .init(label: workout.draft.name, title: "Alles erledigt", detail: "Training in AlexFit abschliessen", clock: clock))
        }
        let exercise = workout.draft.exercises[position.exercise], set = exercise.sets[position.set], definition = exercise.definition
        let isReady = !set.isDone && (set.amount ?? 0) > 0 && (definition.bodyweight || (set.weight ?? 0) > 0)
        let count = "Satz \(position.set + 1) von \(exercise.sets.count)", target = target(set, definition)
        let open = TrainingActivity.Face(label: count, title: ExerciseCatalog.shared.title(definition.name), detail: target ?? "Werte in AlexFit eintragen",
                                         clock: clock, actions: isReady ? [.completeSet] : [])
        guard let rest = model.rest else { return .init(now: open) }
        var pause = open
        pause.label = "Pause"
        pause.detail = [count, target].compactMap(\.self).joined(separator: " · ")
        pause.clock = .down(rest)
        pause.actions = [.extendRest, .skipRest]
        pause.isRest = true
        var after = open
        after.label = "Pause vorbei"
        after.detail = isReady ? pause.detail : "\(count) · Werte eintragen"
        return .init(now: pause, later: after, changesAt: rest.upperBound)
    }

    private static func target(_ set: DraftSet, _ definition: ExerciseDefinition) -> String? {
        guard let amount = set.amount, amount > 0 else { return nil }
        if definition.unit == .seconds { return "\(amount) s" }
        guard !definition.bodyweight, let weight = set.weight, weight > 0 else { return "\(amount) Wdh." }
        return "\(weight.kg) × \(amount)"
    }

    /// Nächster offener Satz, für die Mitteilung.
    @MainActor static func next(_ model: WorkoutModel, data: AppData) -> String? {
        guard let position = model.position, let exercise = model.workout?.draft.exercises[position.exercise] else { return nil }
        return "\(ExerciseCatalog.shared.title(exercise.definition.name)), Satz \(position.set + 1) von \(exercise.sets.count)"
    }

    static func state(_ session: CardioSession) -> TrainingActivity.ContentState {
        let title = session.type.title, plan = session.intervals, isFree = session.mode == .free
        let round = isFree ? "Freies Training" : "Intervall \(session.round) von \(plan.rounds)"
        switch session.status {
        case .finished:
            return .init(now: .init(label: "Beendet", title: title, detail: "In AlexFit speichern", clock: .still(clock(ms: session.elapsedMs))))
        case .paused:
            let shown = isFree ? session.elapsedMs / 1000 : (session.remainingMs + 999) / 1000
            return .init(now: .init(label: "Pausiert", title: title, detail: round, clock: .still(clock(shown)), actions: [.resumeCardio]))
        case .running:
            guard let end = session.phaseEndsAt else {
                return .init(now: .init(label: "Läuft", title: title, detail: round, clock: .up(Date(milliseconds: Double(session.lastSync - session.elapsedMs))), actions: [.pauseCardio]))
            }
            let isRest = session.phase == .rest, length = isRest ? plan.restSeconds : plan.workSeconds
            let ends = Date(milliseconds: Double(end)), starts = Date(milliseconds: Double(end - length * 1000))
            let now = TrainingActivity.Face(label: isRest ? "Erholung" : "Belastung", title: title, detail: round, clock: .down(starts...ends), actions: [.pauseCardio], isRest: isRest)
            // Gesperrt schaltet niemand um. Sicher bekannt ist dann nur noch das Ende der ganzen Einheit.
            guard let finish = session.upcomingEvents.last, finish.at > end else {
                return .init(now: now, later: .init(label: "Geschafft", title: title, detail: "In AlexFit speichern", clock: .still(clock(ms: session.elapsedMs + session.remainingMs))), changesAt: ends)
            }
            let later = TrainingActivity.Face(label: "Bis zum Schluss", title: title, detail: "\(plan.rounds) × \(plan.workSeconds) s, Erholung \(plan.restSeconds) s",
                                              clock: .down(ends...Date(milliseconds: Double(finish.at))), actions: [.pauseCardio])
            return .init(now: now, later: later, changesAt: ends)
        }
    }

    // MARK: Intervalle

    /// iOS merkt sich höchstens 64 Mitteilungen pro App. Erinnerungen brauchen bis zu 21, eine die Satzpause.
    static let maximumIntervalNotes = 42

    static func notes(_ session: CardioSession) -> [SignalNote] {
        let events = session.upcomingEvents, plan = session.intervals
        let kept = events.count <= maximumIntervalNotes ? events : events.prefix(maximumIntervalNotes - 1) + events.suffix(1)
        return kept.map { event in
            let at = Date(milliseconds: Double(event.at))
            return switch event.kind {
            case .work: SignalNote(at: at, title: "Belastung", body: "Intervall \(event.round) von \(plan.rounds), \(plan.workSeconds) s")
            case .rest: SignalNote(at: at, title: "Erholung", body: "\(plan.restSeconds) s")
            case .finish: SignalNote(at: at, title: "Geschafft", body: "Alle Intervalle sind vorbei. Öffne AlexFit zum Speichern.")
            }
        }
    }

    // MARK: Erinnerungen und Widget

    static func plan(_ data: AppData, reminders: [Int: Int], now: Date, calendar: Calendar = .current) -> ([SignalNote], WidgetSnapshot) {
        let today = Day(now, timeZone: calendar.timeZone), parts = calendar.dateComponents([.hour, .minute], from: now)
        let notes = data.trainingReminders(times: reminders, from: today, minuteNow: (parts.hour ?? 0) * 60 + (parts.minute ?? 0)).compactMap { reminder -> SignalNote? in
            let day = reminder.day.iso.split(separator: "-").compactMap { Int($0) }
            let components = DateComponents(year: day[0], month: day[1], day: day[2], hour: reminder.minute / 60, minute: reminder.minute % 60)
            return calendar.date(from: components).map { SignalNote(at: $0, title: reminder.title, body: reminder.detail) }
        }
        let days = data.outlook(from: today, days: 14).map { entry in
            let plan = TrainingPlan.phase(data.program(today: entry.day).phase).day(entry.type)
            let symbol = entry.state == .rest ? "moon.zzz.fill" : CardioType(rawValue: entry.type)?.symbol ?? (plan?.isFlexibleCardio == true ? "figure.run" : "dumbbell.fill")
            return WidgetSnapshot.Entry(day: entry.day.iso, title: entry.title, detail: entry.detail, symbol: symbol, color: plan?.color, state: entry.state.rawValue)
        }
        return (notes, WidgetSnapshot(days: days))
    }
}
