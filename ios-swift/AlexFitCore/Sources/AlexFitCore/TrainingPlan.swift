public enum PhaseID: String, CaseIterable, Codable, Sendable {
    case p1, p2, p3, p4
    /// Die folgende Phase. Der Wechsel bleibt eine bewusste Entscheidung.
    public var next: PhaseID? {
        let all = Self.allCases
        return all.firstIndex(of: self).flatMap { $0 + 1 < all.count ? all[$0 + 1] : nil }
    }
}

public struct PlanDay: Hashable, Sendable {
    public let id: String
    public let label: String
    public let name: String
    public let color: String
    public let muscles: [String]
    public let duration: String
    /// Cardio nach Wahl statt fester Übungen.
    public let isFlexibleCardio: Bool
    public let note: String?
    public let exercises: [ExerciseTemplate]
}

public struct TrainingPhase: Hashable, Sendable {
    public let id: PhaseID
    public let label: String
    public let subtitle: String
    public let weeks: Int
    public let color: String
    /// Wiederholungen in Reserve.
    public let reserve: String
    public let guidance: String
    public let days: [PlanDay]

    public func day(_ id: String) -> PlanDay? { days.first { $0.id == id } }
    /// Geplanter Trainingstag für einen Wochentag (0 = Sonntag).
    public func dayID(weekday: Int) -> String? { TrainingPlan.schedule[weekday] }
}

public enum TrainingPlan {
    public static let version = "upper-lower-v2-2026-12"
    public static let cycleWeeks = 12
    public static let defaultRestSeconds = 120
    public static let schedule = [1: "d1", 2: "d4", 3: "d2", 5: "d3", 6: "d5"]
    public static let strengthDayIDs: Set<String> = ["d1", "d2", "d3", "d4"]
    public static let cardioDayID = "d5"

    public static let phases: [TrainingPhase] = [
        phase(.p1, 2, "Wiedereinstieg", "#2563EB", "ca. 3", main: 2, accessory: 2,
              "Woche 1–2: alle Übungen mit zwei Arbeitssätzen. Etwa drei saubere Wiederholungen Reserve lassen; Technik und Verträglichkeit prüfen. Optional Dead Bug zur Technik."),
        phase(.p2, 4, "Aufbau", "#8B5CF6", "2–3", main: 3, accessory: 2,
              "Woche 3–6: Hauptübungen drei Sätze, Rest zwei. Zuerst über Wiederholungen steigern, dann den kleinsten Gewichtsschritt."),
        phase(.p3, 1, "Deload", "#14B8A6", "4–5", main: 2, accessory: 1,
              "Woche 7: Erholungswoche. Hauptübungen zwei Sätze, Rest einer; Gewicht gleich oder etwa 10 % leichter."),
        phase(.p4, 5, "Festigen", "#10B981", "2", main: 3, accessory: 2,
              "Woche 8–12: wie im Aufbau. Wenn die Erholung passt, Brust, Rücken und Beine auf 12–14 Sätze pro Woche steigern."),
    ]

    public static func phase(_ id: PhaseID) -> TrainingPhase { phases.first { $0.id == id }! }

    private static func phase(
        _ id: PhaseID, _ weeks: Int, _ subtitle: String, _ color: String, _ reserve: String,
        main: Int, accessory: Int, _ guidance: String
    ) -> TrainingPhase {
        func day(
            _ dayID: String, _ number: Int, _ name: String, _ color: String, _ muscles: [String],
            cardio: Bool = false, note: String? = nil, _ exercises: [ExerciseTemplate]
        ) -> PlanDay {
            PlanDay(
                id: dayID, label: "Tag \(number)", name: name, color: color, muscles: muscles,
                duration: cardio ? "flexibel" : "45–60 Min.", isFlexibleCardio: cardio, note: note,
                exercises: exercises.map {
                    var exercise = $0
                    exercise.sets = exercise.isMain == true ? main : accessory
                    return exercise
                })
        }
        return TrainingPhase(
            id: id, label: "Phase \(id.rawValue.dropFirst())", subtitle: subtitle, weeks: weeks, color: color,
            reserve: reserve, guidance: guidance,
            days: [
                day("d1", 1, "Oberkörper A", "#3B82F6", ["Brust", "Rücken", "Schultern", "Trizeps", "Bizeps"], [
                    ex("Dumbbell Bench Press", "Brust", true, "8–12", 120, startKg: 16,
                       note: "Flache Bank; Kopf bequem auflegen. Start ca. 15–17,5 kg pro Hantel – alte Bestwerte nur als Referenz."),
                    ex("Single-Arm Dumbbell Row", "Rücken", true, "8–12 je Seite", 120,
                       note: "Freie Hand auf der Bank abstützen. Beide Seiten ergeben einen Satz; Pause danach."),
                    ex("Push-ups (Reebok Deck)", "Brust", false, "8–15", 90, bw: true,
                       note: "Normale Liegestütze oder Hände auf einer stabilen Bank erhöhen."),
                    ex("Overhead Triceps Extension", "Trizeps", false, "12–15", 90,
                       note: "Aus dem 4er-Split übernommen. Rumpf stabil, Ellbogen zeigen nach oben."),
                    ex("Lateral Raises", "Schultern", false, "12–20", 90,
                       note: "Leicht und kontrolliert, ohne Schulterhochziehen."),
                    ex("Hammer Curls", "Bizeps", false, "10–15", 90),
                ]),
                day("d4", 2, "Unterkörper A", "#F59E0B", ["Quadrizeps", "Hinterschenkel", "Gesäß", "Waden", "Core"], [
                    ex("Goblet Squat", "Quadrizeps", true, "8–12", 120, basis: .external, startKg: 16,
                       note: "Eine Hantel vor der Brust; das Gewicht dieser einen Hantel erfassen. Start ca. 16–18 kg."),
                    ex("Romanian Deadlift", "Hinterschenkel", true, "8–12", 120,
                       note: "Hüfte zurückführen; Kopf in Verlängerung der Wirbelsäule halten."),
                    ex("Reverse Dumbbell Lunges", "Quadrizeps", false, "8–12 je Seite", 120,
                       note: "Rückwärts aussteigen. Beide Seiten ergeben einen Satz; Pause danach."),
                    ex("Standing Calf Raises", "Waden", false, "12–20", 60, bw: true,
                       note: "Einbeinig auf einer Stufe mit Kurzhantel möglich."),
                    ex("Hanging Leg Raises", "Core", false, "8–12", 60, bw: true,
                       note: "An der Klimmzugstange, Kopf neutral. Start mit Knie anziehen, später gestreckte Beine. Alternative: Reverse Crunch am Boden."),
                ]),
                day("d2", 3, "Oberkörper B", "#8B5CF6", ["Rücken", "Brust", "Schultern", "Hintere Schulter", "Bizeps"], [
                    ex("Pull-ups / Negative Pull-ups", "Rücken", true, "6–8", 120, bw: true,
                       note: "Aus dem 4er-Split übernommen. Schulterblätter zuerst aktivieren; Negative langsam ablassen."),
                    ex("Neutral-Grip Dumbbell Bench Press", "Brust", true, "8–12", 120,
                       note: "Flache Bank, Handflächen zueinander. Variante: Schrägbankdrücken auf dem Reebok Deck."),
                    ex("Single-Arm Dumbbell Row", "Rücken", false, "10–15 je Seite", 90,
                       note: "Freie Hand auf der Bank abstützen. Beide Seiten ergeben einen Satz; Pause danach."),
                    ex("Dumbbell Shoulder Press", "Schultern", true, "8–12", 120, startKg: 10,
                       note: "Im Sitzen mit Rückenlehne, kein Hohlkreuz, Kinn nicht nach vorn. Start ca. 10 kg pro Hantel."),
                    ex("Reverse Flyes (Dumbbells)", "Hintere Schulter", false, "12–20", 90,
                       note: "Leicht und kontrolliert. Bei Zeitmangel auf einen Satz kürzen."),
                    ex("Dumbbell Curls", "Bizeps", false, "10–15", 90),
                    ex("Lateral Raises", "Schultern", false, "12–20", 90,
                       note: "Zweites Seitheben der Woche; leicht und ohne Schulterhochziehen."),
                ]),
                day("d3", 4, "Unterkörper B", "#EC4899", ["Quadrizeps", "Gesäß", "Hinterschenkel", "Waden", "Core"], [
                    ex("Stationary Dumbbell Split Squat", "Quadrizeps", true, "8–12 je Seite", 120,
                       note: "Beide Füsse am Boden, kein Bulgarian Split Squat. Beide Seiten ergeben einen Satz; Pause danach."),
                    ex("Weighted Glute Bridge", "Gesäß", true, "10–15", 90, basis: .external,
                       note: "Am Boden; eine gepolsterte Hantel auf der Hüfte. Gewicht dieser einen Hantel erfassen."),
                    ex("Romanian Deadlift", "Hinterschenkel", false, "10–15", 120,
                       note: "Kontrollierte Hüftbewegung; Kopf neutral halten."),
                    ex("Standing Calf Raises", "Waden", false, "12–20", 60, bw: true,
                       note: "Einbeinig auf einer Stufe mit Kurzhantel möglich."),
                    ex("Ab Wheel Rollouts", "Core", false, "5–8", 60, bw: true,
                       note: "Aus dem 4er-Split übernommen. Kurzer, kontrollierter Bewegungsweg; kein Hohlkreuz."),
                    id == .p1
                        ? ex("Side Plank", "Core", false, "20–30 s je Seite", 60, bw: true, seconds: 30,
                             note: "Woche 1–2. Ab Woche 3 ersetzt durch Suitcase Carry.")
                        : ex("Suitcase Carry", "Core", false, "30–40 s je Seite", 60, seconds: 40, basis: .external,
                             note: "Eine Hantel in einer Hand, aufrecht gehen; Seiten wechseln. Etwa 20–24 kg."),
                ]),
                day("d5", 5, "Cardio nach Wahl", "#10B981", ["Ausdauer"], cardio: true,
                    note: "Bike-Ausfahrt in Zone 2 oder 30–45 Minuten spazieren oder 20–30 Minuten Zone 2. Eine Bike-Ausfahrt ersetzt diesen Cardio-Slot.", []),
            ])
    }

    private static func ex(
        _ name: String, _ muscle: String, _ main: Bool, _ reps: String, _ rest: Int, bw: Bool? = nil,
        seconds: Int? = nil, basis: WeightBasis? = nil, startKg: Double? = nil, note: String? = nil
    ) -> ExerciseTemplate {
        ExerciseTemplate(
            name: name, muscle: muscle, reps: reps, bodyweight: bw, restSeconds: rest,
            unit: seconds == nil ? nil : .seconds, targetSeconds: seconds, weightBasis: basis,
            note: note, isMain: main, startKg: startKg)
    }
}
