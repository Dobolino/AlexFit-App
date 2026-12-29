/// Vorschlag für das nächste Gewicht einer Übung.
public struct ProgressionAdvice: Hashable, Sendable {
    public enum Action: String, Sendable { case hold, increase }
    public let action: Action
    public let currentKg: Double?
    public let suggestedKg: Double?
    public let reason: String

    static func hold(_ reason: String, current: Double? = nil) -> Self {
        Self(action: .hold, currentKg: current, suggestedKg: nil, reason: reason)
    }
}

public enum Progression {
    /// Höchster RPE-Wert, bei dem eine Steigerung möglich ist.
    public static let maximumRPE = 8.0
    /// Grösster erlaubter Schritt, rund 10 %.
    public static let maximumFactor = 1.101

    public static func advice(
        for exercise: ExerciseDefinition, history: [WorkoutRecord],
        steps: DumbbellSteps, isBlocked: Bool = false, hasPain: Bool = false
    ) -> ProgressionAdvice {
        if isBlocked || hasPain { return .hold("Beschwerden oder Übungssperre: keine Laststeigerung.") }
        if exercise.bodyweight || exercise.unit != .reps {
            return .hold("Fortschritt über saubere Wiederholungen oder Zeit verfolgen.")
        }
        guard let range = RepRange(exercise.reps) else {
            return .hold("Zuerst einen Wiederholungsbereich festlegen.")
        }
        let sessions = history.filter(\.isCompleted).sortedByDate().compactMap { $0.exercise(exercise.name) }.suffix(2)
        guard sessions.count == 2, let latest = sessions.last else {
            return .hold("Zwei protokollierte Einheiten dieser Übung abwarten.")
        }
        // Es zählt das Ziel, das in der jeweiligen Einheit galt.
        let checked = sessions.map { record in
            let planned = positive(record.plannedSets) ?? positive(exercise.sets) ?? 3
            return (sets: record.sets, planned: planned, target: (RepRange(record.targetReps) ?? range).max)
        }
        let current = latest.sets.first?.weight ?? 0
        guard current != 0, checked.allSatisfy({ $0.sets.count >= $0.planned }) else {
            return .hold("Noch nicht alle geplanten Arbeitssätze erreicht.", current: current)
        }
        // Fehlen die Wiederholungen, gilt das Ziel als nicht erreicht.
        guard checked.allSatisfy({ session in
            session.sets.prefix(session.planned).allSatisfy { ($0.weight ?? 0) == current && ($0.reps ?? 0) >= session.target }
        }) else {
            return .hold("Erst in zwei Einheiten alle Arbeitssätze am oberen Wiederholungsziel schaffen.", current: current)
        }
        guard checked.allSatisfy({ session in
            session.sets.prefix(session.planned).allSatisfy { $0.rpe.map { $0 <= maximumRPE } ?? false }
        }) else {
            return .hold("Anstrengung erfassen: mindestens zwei Wiederholungen Reserve (RPE höchstens 8).", current: current)
        }
        guard let next = steps.next(after: current) else {
            return .hold("Höchste Hantelstufe erreicht. Wiederholungen, Technik oder Tempo mit dem Coach prüfen.", current: current)
        }
        guard next / current <= maximumFactor else {
            return .hold("Nächste Hantelstufe mehr als 10 % höher: Zwischengewicht oder Wiederholungsprogression prüfen.", current: current)
        }
        return ProgressionAdvice(
            action: .increase, currentKg: current, suggestedKg: next,
            reason: "Zwei vollständige Einheiten am oberen Wiederholungsziel, RPE höchstens 8 und keine gemeldeten Beschwerden.")
    }

    private static func positive(_ value: Int?) -> Int? { value.flatMap { $0 == 0 ? nil : $0 } }
}
