/// Bestwerte, geschätztes Maximum und Volumen.
public struct PersonalRecord: Hashable, Sendable {
    public let exercise: String
    public let weight: Double
    public let reps: Int
    public let isBodyweight: Bool
}

public enum Performance {
    /// Geschätztes Maximum nach Epley, auf 0,1 kg gerundet.
    public static func estimatedMaximum(weight: Double, reps: Int) -> Double? {
        guard weight > 0, reps > 0 else { return nil }
        return reps == 1 ? weight : round(weight * (1 + Double(reps) / 30), digits: 1)
    }

    static func isValid(weight: Double, reps: Int, bodyweight: Bool, unit: MeasureUnit) -> Bool {
        reps > 0 && (bodyweight || unit == .seconds || (weight.isFinite && weight > 0))
    }

    static func isEligible(
        name: String, basis: WeightBasis?, bodyweight: Bool, unit: MeasureUnit, target: String?, weight: Double, reps: Int
    ) -> Bool {
        guard unit == .reps, !name.has("assist|unterst[üu]tzt|band"), !(basis?.rawValue ?? "").has("assist|band"),
              isValid(weight: weight, reps: reps, bodyweight: bodyweight, unit: unit) else { return false }
        if bodyweight { return true }
        guard let range = RepRange(target) else { return false }
        return (range.min...max(range.min, range.max)).contains(reps)
    }

    /// Positiv, wenn der erste Wert besser ist.
    static func compare(_ a: (weight: Double, reps: Int), _ b: (weight: Double, reps: Int), bodyweight: Bool) -> Double {
        bodyweight
            ? Double(a.reps - b.reps)
            : a.weight * (1 + Double(a.reps) / 30) - b.weight * (1 + Double(b.reps) / 30)
    }

    /// Bestwert je Übung, in der Reihenfolge ihres ersten Auftretens.
    public static func records(in history: [WorkoutRecord], phase: PhaseID, catalog: ExerciseCatalog = .shared) -> [PersonalRecord] {
        var order: [String] = [], best: [String: PersonalRecord] = [:]
        for exercise in history.flatMap(\.exercises) {
            let base = catalog.definition(exercise.name, in: phase)
            let bodyweight = exercise.bodyweight ?? base.bodyweight
            for set in exercise.sets {
                let weight = set.weight ?? 0
                guard let reps = set.reps, isEligible(
                    name: exercise.name, basis: exercise.weightBasis ?? base.weightBasis, bodyweight: bodyweight,
                    unit: exercise.unit ?? base.unit, target: exercise.targetReps ?? base.reps, weight: weight, reps: reps
                ) else { continue }
                if let old = best[exercise.name] {
                    guard compare((weight, reps), (old.weight, old.reps), bodyweight: bodyweight) > 0.01 else { continue }
                } else {
                    order.append(exercise.name)
                }
                best[exercise.name] = PersonalRecord(
                    exercise: exercise.name, weight: bodyweight ? 0 : weight, reps: reps, isBodyweight: bodyweight)
            }
        }
        return order.compactMap { best[$0] }
    }

    /// Drei Bestwerte für die Übersicht: zwei mit Gewicht und einer mit Körpergewicht, sonst aufgefüllt.
    public static func highlights(_ records: [PersonalRecord]) -> [PersonalRecord] {
        func sorted(_ list: [PersonalRecord]) -> [PersonalRecord] {
            list.enumerated().sorted {
                ($1.element.weight, $1.element.reps, $0.offset) < ($0.element.weight, $0.element.reps, $1.offset)
            }.map(\.element)
        }
        let weighted = sorted(records.filter { !$0.isBodyweight }), bodyweight = sorted(records.filter(\.isBodyweight))
        let top = weighted.prefix(2) + bodyweight.prefix(1) + weighted.dropFirst(2) + bodyweight.dropFirst(1)
        return Array(top.prefix(3))
    }

    /// Bewegte Last aus den eingetragenen Gewichten. Ohne Körpergewicht, Zeit und unterstützte Übungen.
    public static func volume(_ exercises: [ExerciseRecord]) -> Double {
        exercises.reduce(0) { total, exercise in
            guard exercise.bodyweight != true, exercise.unit != .seconds,
                  exercise.weightBasis == .perHand || exercise.weightBasis == .external,
                  !exercise.name.has("assisted|band") else { return total }
            return total + exercise.sets.reduce(0) { $0 + ($1.weight ?? 0) * Double($1.reps ?? 0) }
        }
    }
}
