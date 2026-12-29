import Foundation

/// Eine Einheit im Trainingsverlauf, gelesen wie in der Web-App. Was in alten Einträgen fehlt, bleibt sichtbar offen.
public struct LogEntry: Hashable, Sendable, Identifiable {
    public enum Status: String, Sendable { case partial = "Teiltraining", completed = "Abgeschlossen", saved = "Gespeichert" }
    public enum Basis: String, Sendable {
        case bodyweight = "Körpergewicht", assisted = "Unterstützung / Widerstand", perHand = "Last je Hantel"
        case unknown = "Gespeicherte Last · Bezug unbekannt", entered = "Eingetragene Last"
    }
    public struct Set: Hashable, Sendable {
        public let isBodyweight: Bool
        public let weight: Double?
        public let isTime: Bool
        /// Wiederholungen oder Sekunden.
        public let amount: Double?
        public let isRecord: Bool
        public let rpe: Double?
        /// Weitere Teile eines Dropsatzes aus alten Einträgen.
        public let drops: [Double]
        let volume: Double
    }
    public struct Exercise: Hashable, Sendable {
        public let name: String
        public let basis: Basis
        public let sets: [Set]
        public let planned: Double?
        public var volume: Double { sets.reduce(0) { $0 + $1.volume } }
    }
    /// Wo der Eintrag liegt. `raw` ist der unveränderte Eintrag, etwa zum Löschen.
    public let source: RecordKind
    public let index: Int
    public let raw: JSONValue
    public let isCardio: Bool
    public let title: String
    public let date: Day?
    public let startedAt: Date?
    public let status: Status
    public let exercises: [Exercise]
    public let done: Double
    public let planned: Double?
    public let seconds: Double?
    public let note: String
    /// Nur bei Einträgen aus dem Cardio-Protokoll.
    public let cardio: CardioEntry?
    public let dayID: String?
    public var id: String { "\(source.rawValue)-\(index)" }
    public var volume: Double { exercises.reduce(0) { $0 + $1.volume } }

    fileprivate func order(in timeZone: TimeZone) -> Double {
        if let startedAt { return startedAt.timeIntervalSince1970 }
        guard let date else { return 0 }
        let noon = Double(date.number) * 86_400 + 43_200
        return noon - Double(timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: noon)))
    }

    private static func amount(_ value: JSONValue?) -> Double? {
        let number: Double? = if let text = value?.string { JSONValue.string(text.replacing(",", with: ".")).number } else { value?.number }
        return number.flatMap { $0 >= 0 ? $0 : nil }
    }
    private static func present(_ value: JSONValue?) -> JSONValue? { value == .null ? nil : value }

    static func start(_ json: JSONValue) -> Date? {
        for key in ["startedAt", "startTime", "endedAt", "completedAt", "date"] {
            guard let text = json[key]?.string, text.has(#"T\d\d:\d\d"#) else { continue }
            for style in [Date.ISO8601FormatStyle(includingFractionalSeconds: true), Date.ISO8601FormatStyle()] {
                if let date = try? style.parse(text) { return date }
            }
        }
        return nil
    }

    public init(workout json: JSONValue, index: Int, resolve: (String) -> ExerciseDefinition?) {
        let trusted = json["prVersion"]?.number == 1
        let exercises = (json["exercises"]?.array ?? []).filter { $0.object != nil }.map { exercise in
            let name = exercise["name"]?.string ?? "", known = resolve(name)
            let bodyweight = exercise["bw"]?.bool ?? known?.bodyweight ?? false
            let own = exercise["weightBasis"]?.string ?? ""
            let basis = own.isEmpty ? known?.weightBasis.rawValue ?? "unknown" : own
            let unit = exercise["unit"]?.string ?? ""
            let timed = unit == "seconds" || (unit.isEmpty && known?.unit == .seconds)
            let assisted = (basis + " " + name).has("assist|unterstütz|band|resistance")
            let counts = ["perHand", "external", "total", "barbell", "machine"].contains(basis)
            let sets = (exercise["sets"]?.array ?? []).filter { $0.object != nil && $0["done"] != false }.map { set -> Set in
                let seconds = Self.amount(set["seconds"]), reps = Self.amount(set["reps"])
                let weight = Self.amount(Self.present(set["weight"]) ?? set["kg"]), isTime = timed || seconds != nil
                let amount = isTime ? seconds ?? reps : reps
                let isValid = (amount ?? 0) > 0 && (bodyweight || isTime || (weight ?? 0) > 0)
                let rpe = Self.amount(set["rpe"]).flatMap { $0 > 0 && $0 <= 10 ? $0 : nil }
                let drops = set["leverageDrop"]?.isTruthy == true ? [set["drop2reps"], set["drop3reps"]].compactMap(Self.amount).filter { $0 > 0 } : []
                return Set(isBodyweight: bodyweight, weight: weight, isTime: isTime, amount: amount,
                           isRecord: trusted && set["pr"] == true && isValid && !isTime && !assisted, rpe: rpe, drops: drops,
                           volume: !bodyweight && !isTime && !assisted && counts ? (weight ?? 0) * (reps ?? 0) : 0)
            }
            let label: Basis = bodyweight ? .bodyweight : assisted ? .assisted : basis == "perHand" ? .perHand : basis == "unknown" ? .unknown : .entered
            return Exercise(name: name.isEmpty ? "Übung" : name, basis: label, sets: sets, planned: Self.amount(exercise["plannedSets"]))
        }
        self.exercises = exercises
        let detailed = exercises.reduce(0) { $0 + $1.sets.count }
        let done = detailed > 0 ? Double(detailed) : Self.amount(json["sets"]) ?? 0
        let planned = Self.amount(Self.present(json["totalSets"]) ?? json["plannedSets"])
            ?? (!exercises.isEmpty && exercises.allSatisfy { $0.planned != nil } ? exercises.reduce(0) { $0 + $1.planned! } : nil)
        self.done = done; self.planned = planned
        let state = json["status"]?.string
        status = state == "partial" || planned.map { done < $0 } == true ? .partial : state == "completed" ? .completed : .saved
        source = .history; self.index = index; raw = json; cardio = nil
        isCardio = ["rowing", "cardio", "running", "cycling", "walking"].contains(json["energyType"]?.string)
        title = [json["name"]?.string, json["title"]?.string].compactMap { $0 }.first { !$0.isEmpty } ?? "Krafttraining"
        startedAt = Self.start(json)
        date = json["date"]?.day ?? startedAt.map { Day($0) }
        seconds = Self.amount(json["durationSeconds"]) ?? Self.amount(json["duration"]).map { $0 * 60 }
        note = json["note"]?.string ?? ""
        dayID = json["dayId"]?.string
    }

    public init(cardio json: JSONValue, index: Int) {
        source = .cardio; self.index = index; raw = json; isCardio = true; exercises = []; done = 0; planned = nil; dayID = nil
        cardio = CardioEntry(json: json)
        title = json["type"]?.string.flatMap { CardioType(rawValue: $0)?.title ?? $0 } ?? "Cardio"
        startedAt = Self.start(json)
        date = json["date"]?.day ?? startedAt.map { Day($0) }
        status = json["status"]?.string == "partial" ? .partial : .saved
        seconds = Self.amount(json["durationSeconds"]) ?? Self.amount(json["time"]).map { $0 * 60 }
        note = json["note"]?.string ?? ""
    }
}

extension AppData {
    /// Kraft und Cardio zusammen, neueste zuerst.
    public func trainingLog(today: Day, catalog: ExerciseCatalog = .shared, timeZone: TimeZone = .current) -> [LogEntry] {
        let phase = program(today: today).phase
        var known: [String: ExerciseDefinition?] = [:]
        func resolve(_ name: String) -> ExerciseDefinition? {
            if let found = known[name] { return found }
            let definition = catalog.template(name, in: phase).map(ExerciseDefinition.init)
            known[name] = .some(definition)
            return definition
        }
        let strength = self[.history].enumerated().filter { $0.element.object != nil }.map { LogEntry(workout: $0.element, index: $0.offset, resolve: resolve) }
        let cardio = self[.cardio].enumerated().filter { $0.element.object != nil }.map { LogEntry(cardio: $0.element, index: $0.offset) }
        return (strength + cardio).map { ($0, $0.order(in: timeZone)) }.enumerated().sorted { a, b in
            if a.element.1 != b.element.1 { return a.element.1 > b.element.1 }
            if a.element.0.index != b.element.0.index { return a.element.0.index > b.element.0.index }
            return a.offset < b.offset
        }.map(\.element.0)
    }
}
