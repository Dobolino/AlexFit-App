import Foundation

/// Übungsbibliothek aus der Web-App: Hinweise, Muskeln, Videos und Alternativen.
public struct ExerciseCatalog: Decodable, Sendable {
    public struct Muscles: Decodable, Hashable, Sendable {
        public let primary: [String]
        public let secondary: [String]
        enum CodingKeys: String, CodingKey { case primary = "pri", secondary = "sec" }
    }
    public struct Info: Decodable, Hashable, Sendable {
        public let primary: [String]?
        public let secondary: [String]?
        public let tip: String?
    }
    public struct VideoNote: Decodable, Hashable, Sendable {
        public let publisher: String
        public let note: String
    }

    public let library: [ExerciseTemplate]
    /// Übungen aus dem archivierten Gym-Programm, nur für alte Einträge.
    public let archived: [ExerciseTemplate]
    public let displayNames: [String: String]
    public let muscles: [String: Muscles]
    public let muscleLabels: [String: String]
    public let info: [String: Info]
    public let videoNotes: [String: VideoNote]
    /// Frühere deutsche Übungsnamen und ihr heutiger Schlüssel
    let legacyNames: [String: String]
    public let warmup: [String]
    public let cooldown: [String]
    private let alternatives: [[String]]
    /// YouTube-Kennungen
    private let videos: [String: String]

    public static let shared: ExerciseCatalog = {
        guard let url = Bundle.module.url(forResource: "catalog", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let catalog = try? JSONDecoder().decode(ExerciseCatalog.self, from: data)
        else { preconditionFailure("catalog.json fehlt oder ist beschädigt") }
        return catalog
    }()

    /// Der deutsche Anzeigename. Gespeichert wird immer der Schlüssel `name`.
    public func displayName(_ name: String) -> String { displayNames[name] ?? name }

    /// Technikvideo auf YouTube. Es öffnet sich ausserhalb der App.
    public func videoURL(for name: String) -> URL? {
        videos[name].flatMap { URL(string: "https://www.youtube.com/watch?v=\($0)") }
    }

    /// Sucht zuerst im aktiven Plan, dann in der Bibliothek, dann im Archiv.
    public func template(_ name: String, in phase: PhaseID) -> ExerciseTemplate? {
        TrainingPlan.phase(phase).days.lazy.flatMap(\.exercises).first { $0.name == name }
            ?? library.first { $0.name == name }
            ?? archived.first { $0.name == name }
    }

    public func definition(_ name: String, in phase: PhaseID) -> ExerciseDefinition {
        ExerciseDefinition(template(name, in: phase) ?? ExerciseTemplate(name: name))
    }

    /// Mögliche Alternativen, ohne gesperrte Übungen.
    public func alternatives(to name: String, blocked: Set<String>) -> [String] {
        (alternatives.first { $0.contains(name) } ?? []).filter { candidate in
            candidate != name && !blocked.contains(candidate) && library.contains { $0.name == candidate }
        }
    }
}
