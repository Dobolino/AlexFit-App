public struct WeightEntry: Hashable, Codable, Sendable {
    public var date: Day
    public var kg: Double
    /// Körperfett in Prozent, falls gemessen.
    public var bodyFat: Double?
    enum CodingKeys: String, CodingKey { case date, kg, bodyFat = "bf" }
    public init(date: Day, kg: Double, bodyFat: Double? = nil) { self.date = date; self.kg = kg; self.bodyFat = bodyFat }

    public static let validKg = 30.0...300.0
    public static let validBodyFat = 5.0...60.0
}

/// Mittel der letzten 7 Tage im Vergleich zu den 7 Tagen davor.
public struct WeightTrend: Hashable, Sendable {
    public let current: Double?
    public let previous: Double?
    public let currentCount: Int
    public let previousCount: Int
    public let change: Double?
    /// Erst ab drei Messungen pro Woche aussagekräftig.
    public var isReady: Bool { currentCount >= 3 && previousCount >= 3 }

    public init(_ entries: [WeightEntry], until end: Day) {
        // Pro Tag gilt der letzte Eintrag.
        var order: [Day] = [], values: [Day: Double] = [:]
        for entry in entries where WeightEntry.validKg.contains(entry.kg) && entry.date <= end {
            if values.updateValue(entry.kg, forKey: entry.date) == nil { order.append(entry.date) }
        }
        func window(_ range: ClosedRange<Day>) -> [Double] { order.filter(range.contains).compactMap { values[$0] } }
        func mean(_ list: [Double]) -> Double? {
            list.isEmpty ? nil : round(list.reduce(0, +) / Double(list.count), digits: 2)
        }
        let a = window((end + -6)...end), b = window((end + -13)...(end + -7))
        current = mean(a)
        previous = mean(b)
        currentCount = a.count
        previousCount = b.count
        change = if let current, let previous { round(current - previous, digits: 2) } else { nil }
    }
}

public enum ProgressCheck {
    public static let intervalDays = 14
    /// Ob nach 14 Tagen wieder ein Fortschrittscheck ansteht.
    public static func isDue(lastChecks: [Day], today: Day) -> Bool {
        lastChecks.max().map { $0.days(to: today) >= intervalDays } ?? true
    }
}

/// Schlaf, Energie und Stress von 1 bis 5.
public struct RecoveryEntry: Hashable, Codable, Sendable {
    public var date: Day
    public var sleep: Int
    public var energy: Int
    public var stress: Int
    public var note: String?
    public init(date: Day, sleep: Int, energy: Int, stress: Int, note: String? = nil) {
        self.date = date; self.sleep = sleep; self.energy = energy; self.stress = stress; self.note = note
    }

    /// Schlaf 40 %, Energie 40 %, wenig Stress 20 %.
    public var score: Double {
        round(Double(sleep) * 0.4 + Double(energy) * 0.4 + Double(6 - stress) * 0.2, digits: 1)
    }
    /// Hinweis, den geplanten Umfang vor dem Start zu prüfen.
    public var isLow: Bool { score < 3 }
}

/// Wochenrückblick, ohne Bewertung verschobener Tage.
public struct WeeklyReview: Hashable, Sendable {
    public struct Gain: Hashable, Sendable {
        public let exercise: String
        public let before: Double
        public let after: Double
    }
    public let workouts: Int
    public let minutes: Double
    public let cardioEntries: Int
    public let moves: Int
    /// Übungen mit höherem Gewicht als in der Vorwoche.
    public let gains: [Gain]

    public init(weekOf day: Day, history: [WorkoutRecord], cardio: [CardioRecord], changes: [ScheduleChange]) {
        let start = day.monday, week = start...(start + 6)
        let current = history.filter { week.contains($0.date) }
        let previous = history.filter { $0.date >= start + -7 && $0.date < start }
        func best(_ list: [WorkoutRecord], _ name: String) -> Double {
            list.flatMap(\.exercises)
                .filter { $0.name == name && $0.bodyweight != true && $0.unit != .seconds }
                .flatMap(\.sets).compactMap(\.weight).reduce(0, max)
        }
        var seen: Set<String> = []
        workouts = current.count
        minutes = current.reduce(0) { $0 + ($1.minutes ?? 0) }
        cardioEntries = cardio.count { week.contains($0.date) }
        moves = changes.count { week.contains($0.date) }
        gains = current.flatMap(\.exercises).map(\.name).filter { seen.insert($0).inserted }.compactMap { name in
            let before = best(previous, name), after = best(current, name)
            return before > 0 && after > before ? Gain(exercise: name, before: before, after: after) : nil
        }
    }
}
