/// Eine Meldung zu Beschwerden. Regeln und Texte entsprechen der Web-App.
public struct PainReport: Hashable, Codable, Sendable {
    public enum Stage: String, Codable, CaseIterable, Sendable { case before, during, after, nextDay }
    public var date: Day
    public var stage: Stage?
    /// Leer bei allgemeinen Beschwerden.
    public var exercise: String
    /// 0 bis 10
    public var score: Double
    /// Neue oder zunehmende Taubheit, Kribbeln, Schwäche oder unsicheres Gehen.
    public var neurological: Bool
    public var note: String?
    /// Zeitpunkt der Eingabe im ISO-Format.
    public var createdAt: String?

    public init(
        date: Day, stage: Stage? = nil, exercise: String = "", score: Double, neurological: Bool = false,
        note: String? = nil, createdAt: String? = nil
    ) {
        self.date = date; self.stage = stage; self.exercise = exercise; self.score = score
        self.neurological = neurological; self.note = note; self.createdAt = createdAt
    }

    var isRelevant: Bool { score > 0 || neurological }
    var sortKey: String { createdAt.flatMap { $0.isEmpty ? nil : $0 } ?? date.iso }
}

public enum Safety {
    public static let defaultBlocked: Set<String> = ["Farmer's Walk (Dumbbells)", "Pike Push-ups", "Dumbbell Shrugs"]
    static let painWindowDays = 14

    /// Die letzte passende Meldung der vergangenen 14 Tage entscheidet.
    public static func hasPain(_ exercise: String, reports: [PainReport], today: Day) -> Bool {
        latest(reports.filter { $0.date >= today + -painWindowDays && ($0.exercise.isEmpty || $0.exercise == exercise) })?
            .isRelevant ?? false
    }

    /// Neurologische Symptome halten das Training an, bis eine spätere allgemeine Meldung ohne sie vorliegt.
    public static func isTrainingOnHold(reports: [PainReport]) -> Bool {
        latest(reports.filter { $0.neurological || $0.exercise.isEmpty })?.neurological ?? false
    }

    /// Sperren nach einer neuen Meldung. Die App hebt nie selbst eine Sperre auf.
    public static func blocked(_ blocked: Set<String>, after report: PainReport) -> Set<String> {
        report.isRelevant && !report.exercise.isEmpty ? blocked.union([report.exercise]) : blocked
    }

    public static func message(for report: PainReport?) -> String {
        if report?.neurological == true {
            return "Training unterbrechen. Neue oder zunehmende Taubheit, Kribbeln, Schwäche oder unsicheres Gehen dringend medizinisch abklären lassen."
        }
        if let report, report.score > 0 {
            return "Beschwerdeauslösende Übung pausieren und anpassen. Anhaltende oder zunehmende Nackenbeschwerden ärztlich oder physiotherapeutisch abklären lassen."
        }
        return "Beschwerden weiter beobachten; keine automatische medizinische Freigabe."
    }

    private static func latest(_ reports: [PainReport]) -> PainReport? {
        reports.enumerated().max { ($0.element.sortKey, $0.offset) < ($1.element.sortKey, $1.offset) }?.element
    }
}
