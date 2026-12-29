/// Kurzfassung eines Tages für Widget und Erinnerungen.
public struct DayOutlook: Hashable, Sendable {
    public enum State: String, Codable, Sendable { case planned, running, done, skipped, rest, paused }
    public let day: Day
    public let state: State
    public let title: String
    public let detail: String
    /// `rest`, ein Trainingstag oder eine Cardio-Art, für Symbol und Farbe.
    public let type: String
}

/// Eine geplante Trainingserinnerung.
public struct TrainingReminder: Hashable, Sendable {
    public let day: Day
    /// Minuten seit Mitternacht
    public let minute: Int
    public let title: String
    public let detail: String
}

extension AppData {
    /// Heute und die folgenden Tage. Für die Zukunft zählt nur der Plan, nicht was gerade läuft.
    public func outlook(from today: Day, days: Int) -> [DayOutlook] {
        var later = self
        later.activeWorkout = nil
        later.activeCardio = nil
        let skipped = skippedDays, isPaused = pauseReason != nil
        return (0..<days).map { offset in
            let day = today + offset, focus = (offset == 0 ? self : later).todayFocus(on: day)
            let type = focus.day?.id ?? CardioType.allCases.first { $0.title == focus.title }?.rawValue ?? PlannedSession.rest
            let state: DayOutlook.State, detail: String
            switch focus.state {
            case .workoutRunning: (state, detail) = (.running, "Training läuft")
            case .cardioRunning(let finished): (state, detail) = (.running, finished ? "Noch nicht gespeichert" : "Training läuft")
            case .rest: (state, detail) = (.rest, "Erholung eingeplant")
            case .done: (state, detail) = (.done, "Erledigt")
            case .cardioPlanned, .ready:
                if skipped.contains(day) { (state, detail) = (.skipped, "Übersprungen") }
                else if isPaused { (state, detail) = (.paused, "Serie pausiert") }
                else { (state, detail) = (.planned, focus.detail) }
            }
            return DayOutlook(day: day, state: state, title: focus.title, detail: detail, type: type)
        }
    }

    /// Erinnerungen nur für geplante Einheiten, die noch offen sind. `times` enthält pro Wochentag (0 = Sonntag) die Minuten seit Mitternacht.
    public func trainingReminders(times: [Int: Int], from today: Day, minuteNow: Int, days: Int = 21) -> [TrainingReminder] {
        guard !times.isEmpty else { return [] }
        return outlook(from: today, days: days).compactMap { entry in
            guard entry.state == .planned, let minute = times[entry.day.weekday], entry.day > today || minute > minuteNow else { return nil }
            return TrainingReminder(day: entry.day, minute: minute, title: "Heute: \(entry.title)", detail: entry.detail)
        }
    }
}
