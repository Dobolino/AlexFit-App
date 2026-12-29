import Foundation

public enum MeasureUnit: String, Codable, Sendable { case reps, seconds }

/// Worauf sich ein Gewicht bezieht. Unbekannte Werte aus alten Sicherungen bleiben erhalten.
public struct WeightBasis: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let perHand = WeightBasis(rawValue: "perHand")
    public static let external = WeightBasis(rawValue: "external")
}

/// Angaben zu einer Übung, wie sie in Plan, Bibliothek oder Vorlage stehen.
public struct ExerciseTemplate: Hashable, Codable, Sendable {
    public var name: String
    public var muscle: String?
    public var sets: Int?
    public var reps: String?
    public var bodyweight: Bool?
    public var restSeconds: Int?
    public var unit: MeasureUnit?
    public var targetSeconds: Int?
    public var weightBasis: WeightBasis?
    public var note: String?
    public var isMain: Bool?
    public var startKg: Double?

    enum CodingKeys: String, CodingKey {
        case name, muscle, sets, reps, unit, targetSeconds, weightBasis, note, startKg
        case bodyweight = "bw", restSeconds = "restTimer", isMain = "main"
    }

    public init(
        name: String, muscle: String? = nil, sets: Int? = nil, reps: String? = nil, bodyweight: Bool? = nil,
        restSeconds: Int? = nil, unit: MeasureUnit? = nil, targetSeconds: Int? = nil,
        weightBasis: WeightBasis? = nil, note: String? = nil, isMain: Bool? = nil, startKg: Double? = nil
    ) {
        self.name = name; self.muscle = muscle; self.sets = sets; self.reps = reps
        self.bodyweight = bodyweight; self.restSeconds = restSeconds; self.unit = unit
        self.targetSeconds = targetSeconds; self.weightBasis = weightBasis; self.note = note
        self.isMain = isMain; self.startKg = startKg
    }
}

/// Eine Übung mit allen abgeleiteten Eigenschaften.
public struct ExerciseDefinition: Hashable, Codable, Sendable {
    public var name: String
    public var muscle: String?
    public var sets: Int?
    public var reps: String?
    public var bodyweight: Bool
    public var restSeconds: Int?
    public var unit: MeasureUnit
    public var targetSeconds: Int?
    public var weightBasis: WeightBasis
    /// Beide Seiten zusammen ergeben einen Satz.
    public var perSide: Bool
    public var note: String?
    public var startKg: Double?

    public init(_ base: ExerciseTemplate) {
        let name = base.name
        var unit = base.unit ?? .reps
        var target = base.targetSeconds.flatMap { $0 == 0 ? nil : $0 }
        var rest = base.restSeconds.flatMap { $0 == 0 ? nil : $0 }
        if name.has("Rowing Intervals") {
            (unit, target, rest) = (.seconds, 120, 60)
        } else if name.has("Rowing Steady") {
            (unit, target) = (.seconds, 900)
        } else if name.has("WalkingPad Warm") {
            (unit, target) = (.seconds, 300)
        } else if name.has("Plank|Hold|Farmer.s Walk|Wall Sit|Dead Hang") {
            unit = .seconds
            target = 30
            if let match = (base.reps ?? "").firstMatch(of: /(\d+)(?:[–-](\d+))?\s*s/) {
                target = Int(match.2 ?? match.1)
            }
        }
        if unit == .seconds, let reps = base.reps, reps.contains("Min"), !name.contains("Intervals"),
           let match = reps.firstMatch(of: /(\d+)\s*Min/), let minutes = Int(match.1) {
            target = minutes * 60
        }
        self.name = name
        self.unit = unit
        targetSeconds = target
        restSeconds = rest
        muscle = base.muscle
        sets = base.sets
        reps = base.reps
        bodyweight = base.bodyweight ?? false
        note = base.note
        startKg = base.startKg
        weightBasis = base.weightBasis ?? (name.has(
            "Dumbbell|Bench Press|Lateral Raises|Front Raises|Romanian Deadlift|Hammer Curls|Concentration Curls"
        ) ? .perHand : .external)
        perSide = name.has("je Seite|Single-Arm|Lunges|Split Squat|Dead Bug")
    }

    public init(name: String) { self.init(ExerciseTemplate(name: name)) }
}

/// Wiederholungsbereich wie «8–12 je Seite».
public struct RepRange: Hashable, Sendable {
    public let min: Int
    public let max: Int

    public init?(_ text: String?) {
        guard let match = (text ?? "").firstMatch(of: /^(\d+)(?:\s*[–-]\s*(\d+))?/), let low = Int(match.1)
        else { return nil }
        min = low
        max = match.2.flatMap { Int($0) } ?? low
    }
}

extension String {
    /// Sucht ohne Beachtung der Gross- und Kleinschreibung.
    func has(_ pattern: String) -> Bool {
        range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
