/// Ein Tag im Monatskalender.
public struct CalendarDay: Hashable, Sendable, Identifiable {
    public enum State: Hashable, Sendable {
        /// Krafttraining, mit dem Trainingstag, falls bekannt.
        case strength(dayID: String?)
        case cardio
        case skipped
        /// Ab heute geplant.
        case planned
        case open
    }
    public let day: Day
    public let state: State
    /// Laut Plan: `rest`, ein Trainingstag oder eine Cardio-Art.
    public let planned: String
    /// Zusätzlich zum Krafttraining.
    public let hasCardio: Bool
    public var id: Int { day.number }
}

public struct MonthTotals: Hashable, Sendable {
    public let strength: Int
    public let cardio: Int
    public let minutes: Double
}

/// Verlauf einer Übung über alle Einheiten.
public struct ExerciseSeries: Hashable, Sendable, Identifiable {
    public enum Measure: Sendable { case weight, reps, seconds }
    public struct Point: Hashable, Sendable {
        public let day: Day
        public let value: Double
        /// Geschätztes Maximum des besten Satzes, nur bei Gewichten.
        public let maximum: Double?
    }
    public let name: String
    public let measure: Measure
    public let points: [Point]
    public var id: String { name }
    public var best: Double { points.map(\.value).max() ?? 0 }
    public var last: Point? { points.last }
}

extension AppData {
    public func calendarMonth(of day: Day, today: Day) -> [CalendarDay] {
        let first = day.firstOfMonth, phase = program(today: today).phase, schedule = schedule, skipped = skippedDays
        let trained = Dictionary(workouts.map { ($0.date, $0.dayID) }) { $1 }, cardio = Set(cardio.map(\.date))
        return (0..<first.daysInMonth).map { offset in
            let date = first + offset, planned = schedule.activity(on: date, phase: phase)
            let state: CalendarDay.State =
                if let dayID = trained[date] { .strength(dayID: dayID) } else if skipped.contains(date) { .skipped }
                else if cardio.contains(date) { .cardio } else if date >= today, planned != PlannedSession.rest { .planned } else { .open }
            return CalendarDay(day: date, state: state, planned: planned, hasCardio: cardio.contains(date))
        }
    }

    public func totals(inMonthOf day: Day) -> MonthTotals {
        let key = day.monthKey, strength = workouts.filter { $0.date.monthKey == key }, cardio = cardio.filter { $0.date.monthKey == key }
        return MonthTotals(strength: strength.count, cardio: cardio.count, minutes: round(
            strength.reduce(0) { $0 + ($1.minutes ?? 0) } + cardio.reduce(0) { $0 + $1.minutes }, digits: 2))
    }

    /// Alle Übungen im Verlauf. Die zuletzt trainierten stehen vorn.
    public func exerciseSeries(today: Day, catalog: ExerciseCatalog = .shared) -> [ExerciseSeries] {
        let phase = program(today: today).phase
        var order: [String] = [], points: [String: [ExerciseSeries.Point]] = [:], definitions: [String: ExerciseDefinition] = [:]
        for workout in workouts.sortedByDate() {
            for exercise in workout.exercises {
                let name = exercise.name, known = definitions[name] ?? catalog.definition(name, in: phase)
                definitions[name] = known
                func value(_ set: SetRecord) -> Double {
                    known.unit == .seconds ? Double(set.seconds ?? set.reps ?? 0) : known.bodyweight ? Double(set.reps ?? 0) : set.weight ?? 0
                }
                let best = exercise.sets.map(value).max() ?? 0
                if points[name] == nil { order.append(name); points[name] = [] }
                guard best > 0 else { continue }
                let maximum = known.unit == .seconds || known.bodyweight ? nil
                    : exercise.sets.compactMap { Performance.estimatedMaximum(weight: $0.weight ?? 0, reps: $0.reps ?? 0) }.max()
                points[name]!.append(.init(day: workout.date, value: best, maximum: maximum))
            }
        }
        return order.map { name in
            let known = definitions[name]!
            return ExerciseSeries(name: name, measure: known.unit == .seconds ? .seconds : known.bodyweight ? .reps : .weight, points: points[name]!)
        }.enumerated().sorted { (($0.element.last?.day.number ?? 0), -$0.offset) > (($1.element.last?.day.number ?? 0), -$1.offset) }.map(\.element)
    }

    /// Erledigte Sätze pro Muskelgruppe in den letzten sieben Tagen, ohne Zeitübungen.
    public func setsPerMuscle(today: Day, catalog: ExerciseCatalog = .shared) -> [(muscle: String, sets: Int)] {
        let phase = program(today: today).phase
        var order: [String] = [], counts: [String: Int] = [:]
        for exercise in workouts.filter({ $0.date >= today + -6 }).flatMap(\.exercises) {
            let known = catalog.definition(exercise.name, in: phase)
            guard (exercise.unit ?? known.unit) != .seconds else { continue }
            let muscle = [exercise.muscle, known.muscle].compactMap { $0 }.first { !$0.isEmpty } ?? "Andere"
            if counts[muscle] == nil { order.append(muscle) }
            counts[muscle, default: 0] += exercise.sets.count
        }
        return order.map { ($0, counts[$0]!) }.sorted { $0.1 > $1.1 }
    }
}
