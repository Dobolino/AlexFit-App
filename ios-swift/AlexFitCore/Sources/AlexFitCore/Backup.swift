import Foundation

/// Eine Sicherungsdatei im Format 2 der Web-App.
public struct Backup: Sendable {
    public static let formatVersion = 2
    public static let schemaVersion = 4
    public static let appName = "AlexFit"

    public let data: AppData
    public let exportedAt: String?

    public struct Problem: Error, Hashable, Sendable { public let messages: [String] }

    /// Liest und prüft eine Datei. Bei einem Fehler nennt `Problem` die Stellen.
    public init(file: Data) throws(Problem) {
        guard let payload = try? JSONValue(data: file) else { throw Problem(messages: ["Die Datei ist kein gültiges JSON."]) }
        try self.init(payload: payload)
    }

    public init(payload: JSONValue) throws(Problem) {
        let problems = Self.problems(in: payload)
        guard problems.isEmpty else { throw Problem(messages: problems) }
        data = AppData(values: payload["data"]?.object ?? [:])
        exportedAt = payload["exportedAt"]?.string
    }

    public static func file(for data: AppData, exportedAt: Date) throws -> Data {
        let payload: JSONValue = [
            "app": .string(appName), "backupVersion": .number(Double(formatVersion)), "schemaVersion": .number(Double(schemaVersion)),
            "exportedAt": .string(exportedAt.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))),
            "data": .object(data.values),
        ]
        return try payload.data(pretty: true)
    }

    // MARK: Prüfung, gleich streng wie die Web-App

    static func problems(in payload: JSONValue) -> [String] {
        guard payload.object != nil else { return ["Die Datei enthält keine Sicherung."] }
        if let app = payload["app"], app.isTruthy, app.string != appName { return ["Die Sicherung stammt nicht aus AlexFit."] }
        guard let data = payload["data"], data.object != nil else { return ["Die Datei enthält keine AlexFit-Daten."] }
        var found: [String] = []
        for kind in RecordKind.allCases where data[kind.rawValue] != nil && data[kind.rawValue]?.array == nil {
            found.append("Der Bereich «\(kind.title)» ist beschädigt.")
        }
        func check(_ kind: RecordKind, _ test: (JSONValue) -> String?) {
            for (index, entry) in (data[kind.rawValue]?.array ?? []).enumerated() {
                guard let reason = test(entry) else { continue }
                let date = entry["date"]?.string.map { " (\($0.prefix(20)))" } ?? ""
                found.append("\(kind.title), Eintrag \(index + 1)\(date): \(reason)")
            }
        }
        check(.history) { entry in
            if entry["date"]?.day == nil { return "Datum ungültig" }
            guard let exercises = entry["exercises"]?.array else { return "Übungen fehlen" }
            return exercises.allSatisfy { $0["name"]?.string != nil && $0["sets"]?.array != nil } ? nil : "Übung ohne Name oder Sätze"
        }
        check(.weights) { entry in
            if entry["date"]?.day == nil { return "Datum ungültig" }
            return entry["kg"]?.number.map(WeightEntry.validKg.contains) == true ? nil : "Gewicht nicht zwischen 30 und 300 kg"
        }
        check(.templates) { entry in
            guard entry["name"]?.string != nil, let exercises = entry["exercises"]?.array else { return "Name oder Übungen fehlen" }
            return exercises.allSatisfy { $0["name"]?.string != nil } ? nil : "Übung ohne Name"
        }
        check(.cardio) { entry in
            if entry["date"]?.day == nil { return "Datum ungültig" }
            if entry["type"]?.string.flatMap(CardioType.init) == nil { return "Unbekannte Cardio-Art" }
            return entry["time"]?.number.map { $0 > 0 } == true ? nil : "Dauer ungültig"
        }
        if let coach = data["coach"] {
            if coach.object == nil {
                found.append("Der Bereich «Plan und Befinden» ist beschädigt.")
            } else {
                for key in ["blockedExercises"] + CoachList.allCases.map(\.rawValue) where coach[key] != nil && coach[key]?.array == nil {
                    found.append("Der Bereich «Plan und Befinden» ist beschädigt (\(key)).")
                }
            }
        }
        if let meta = data["meta"], meta.isTruthy {
            if meta.object == nil {
                found.append("Der Bereich «Einstellungen» ist beschädigt.")
            } else {
                if let phase = meta["activePhase"], phase.isTruthy, phase.string.flatMap(PhaseID.init) == nil {
                    found.append("Einstellungen: unbekannte Trainingsphase")
                }
                for key in ["programStart", "programEnd", "cycleStart"] where meta[key] != nil && meta[key]?.day == nil {
                    found.append("Einstellungen: Datum ungültig (\(key))")
                }
            }
        }
        return found
    }
}

extension RecordKind {
    public var title: String {
        switch self {
        case .history: "Training"
        case .weights: "Gewicht"
        case .cardio: "Cardio"
        case .recovery: "Erholung"
        case .photos: "Fotos"
        case .templates: "Vorlagen"
        }
    }
}

extension CoachList {
    public var title: String {
        switch self {
        case .painLog: "Beschwerden"
        case .measurements: "Bauchumfang"
        case .weekPlans: "Wochenplan"
        case .checkins: "Fortschrittschecks"
        case .dailyNutrition: "Ernährung (Archiv)"
        case .recipes: "Rezepte (Archiv)"
        case .cookingPlans: "Kochpläne (Archiv)"
        }
    }
}
