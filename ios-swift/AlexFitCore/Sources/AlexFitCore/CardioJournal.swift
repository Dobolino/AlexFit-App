import Foundation

public enum CardioError: String, Error, Sendable {
    case noTime = "Bitte eine Zeit eingeben."
    case duplicate = "Diese Aktivität ist bereits erfasst."
    case notFinished = "Bitte zuerst die Einheit beenden."
    case nothingRecorded = "Noch keine Trainingszeit erfasst. Starte eine neue Einheit."
    case missing = "Dieser Eintrag ist nicht mehr vorhanden."
}

/// Eine erfasste Cardio-Einheit. Fehlende Angaben bleiben leer.
public struct CardioEntry: Hashable, Sendable {
    public typealias Intensity = PlannedSession.Intensity
    public var type: CardioType
    public var date: Day
    public var minutes: Double
    public var km: Double?
    /// Nur beim Rudern.
    public var meters: Double?
    public var heartRate: Double?
    public var intensity: Intensity?
    public var note: String

    public init(type: CardioType, date: Day, minutes: Double, km: Double? = nil, meters: Double? = nil,
                heartRate: Double? = nil, intensity: Intensity? = nil, note: String = "") {
        self.type = type; self.date = date; self.minutes = minutes; self.km = km; self.meters = meters
        self.heartRate = heartRate; self.intensity = intensity; self.note = note
    }

    public init?(json: JSONValue) {
        guard let record = CardioRecord(json: json) else { return nil }
        func positive(_ key: String) -> Double? { json[key]?.number.flatMap { $0 > 0 ? $0 : nil } }
        self.init(type: record.type, date: record.date, minutes: record.minutes, km: positive("dist"), meters: positive("meters"),
                  heartRate: positive("hr"), intensity: json["intensity"]?.string.flatMap(Intensity.init), note: json["note"]?.string ?? "")
    }

    /// Stunden, Minuten und Sekunden als Minuten, auf zwei Stellen wie in der Web-App.
    public static func minutes(hours: Int, minutes: Int, seconds: Int) -> Double {
        round(Double(hours * 60 + minutes) + Double(seconds) / 60, digits: 2)
    }
    public var totalSeconds: Int { Int(roundHalfUp(round(minutes, digits: 2) * 60)) }

    /// Tempo in km/h, nur mit erfasster Distanz.
    public var speed: Double? {
        guard minutes > 0 else { return nil }
        if type == .rowing { return meters.map { $0 / minutes / 60 * 3.6 } }
        return type == .hiit ? nil : km.map { $0 / (minutes / 60) }
    }
    /// Sekunden pro Kilometer, beim Rudern pro 500 m.
    public var pace: Double? {
        switch type {
        case .walking, .jogging: km.map { minutes / $0 * 60 }
        case .rowing: meters.map { 500 / ($0 / minutes / 60) }
        case .cycling, .hiit: nil
        }
    }

    /// Übernimmt nur Felder, die diese App kennt. Alles andere im Eintrag bleibt stehen.
    func json(basedOn old: JSONValue) -> JSONValue {
        var json = old
        json["type"] = .string(type.rawValue)
        json["date"] = .string(date.iso)
        json["time"] = .number(minutes)
        json["dist"] = type == .rowing || type == .hiit ? nil : km.map(JSONValue.number)
        json["meters"] = type == .rowing ? meters.map(JSONValue.number) : nil
        json["hr"] = heartRate.map(JSONValue.number)
        json["intensity"] = intensity.map { .string($0.rawValue) }
        json["note"] = .string(String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1000)))
        return json
    }
}

/// Worin der Verlauf einer Sportart gezeigt wird.
public enum CardioMeasure: Sendable {
    case speed, pacePerKm, pacePer500, minutes
    public init(_ type: CardioType) {
        self = switch type {
        case .walking, .cycling: .speed
        case .jogging: .pacePerKm
        case .rowing: .pacePer500
        case .hiit: .minutes
        }
    }
    public func value(_ entry: CardioEntry) -> Double? {
        switch self {
        case .speed: entry.speed
        case .pacePerKm, .pacePer500: entry.pace
        case .minutes: entry.minutes
        }
    }
}

/// Auswertung einer Sportart über einen Zeitraum.
public struct CardioStats: Hashable, Sendable {
    public let type: CardioType
    public let entries: [CardioEntry]
    public let minutes: Double
    /// Mittel der Geschwindigkeiten, als km/h oder Sekunden pro Strecke. Ohne Distanz leer.
    public let average: Double?

    public init(_ type: CardioType, _ all: [CardioEntry]) {
        self.type = type
        entries = all.filter { $0.type == type }.enumerated().sorted { ($0.element.date, $0.offset) < ($1.element.date, $1.offset) }.map(\.element)
        minutes = round(entries.reduce(0) { $0 + $1.minutes }, digits: 2)
        let speeds = entries.compactMap(\.speed), mean = speeds.isEmpty ? nil : speeds.reduce(0, +) / Double(speeds.count)
        average = switch CardioMeasure(type) {
        case .speed: mean
        case .pacePerKm: mean.map { 3600 / $0 }
        case .pacePer500: mean.map { 500 / ($0 / 3.6) }
        case .minutes: nil
        }
    }
}

extension AppData {
    public var cardioEntries: [CardioEntry] { self[.cardio].compactMap(CardioEntry.init(json:)) }

    /// Trägt eine Einheit nach oder ändert den Eintrag `old`.
    public mutating func saveCardio(_ entry: CardioEntry, replacing old: JSONValue? = nil, id: String) throws(CardioError) {
        guard entry.minutes > 0 else { throw .noTime }
        var list = self[.cardio]
        if let old {
            guard let index = list.firstIndex(of: old) else { throw .missing }
            list[index] = entry.json(basedOn: old)
        } else {
            let distance = entry.km ?? entry.meters ?? 0
            guard !cardioEntries.contains(where: {
                $0.date == entry.date && $0.type == entry.type && abs($0.minutes - entry.minutes) < 0.01 && ($0.km ?? $0.meters ?? 0) == distance
            }) else { throw .duplicate }
            list.append(entry.json(basedOn: ["id": .string(id)]))
        }
        self[.cardio] = Self.byDate(list)
    }

    /// Speichert die beendete Einheit genau einmal und schliesst sie ab.
    @discardableResult
    public mutating func saveCardioSession(km: Double? = nil, meters: Double? = nil, intensity: CardioEntry.Intensity?, note: String,
                                           timeZone: TimeZone = .current) throws(CardioError) -> CardioEntry {
        guard let session = activeCardio, session.status == .finished else { throw .notFinished }
        guard session.elapsedMs > 0 else { throw .nothingRecorded }
        let date = Day(Date(timeIntervalSince1970: Double(session.startedAt) / 1000), timeZone: timeZone)
        let entry = CardioEntry(type: session.type, date: date, minutes: Double(session.elapsedMs) / 60_000, km: km, meters: meters, intensity: intensity, note: note)
        let id = "cardio-cs-\(session.startedAt)"
        if !self[.cardio].contains(where: { $0["id"]?.string == id }) {
            var base: JSONValue = ["id": .string(id), "source": "live-timer"]
            if let pauses = session.pauses, let end = session.endedAt {
                base[Self.iPhoneKey] = ClockTimes(start: Double(session.startedAt), end: Double(end), pauses: pauses.map { $0.map(Double.init) }).json
            }
            self[.cardio] = Self.byDate(self[.cardio] + [entry.json(basedOn: base)])
        }
        activeCardio = nil
        return entry
    }

    /// Löscht genau diesen Eintrag. `false`, falls er nicht mehr da ist.
    @discardableResult
    public mutating func delete(_ entry: JSONValue, from kind: RecordKind) -> Bool {
        guard let index = self[kind].firstIndex(of: entry) else { return false }
        self[kind].remove(at: index)
        return true
    }

    /// Nach Datum sortiert, bei gleichem Datum in der bisherigen Reihenfolge.
    static func byDate(_ entries: [JSONValue]) -> [JSONValue] {
        entries.enumerated().sorted { ($0.element["date"]?.string ?? "", $0.offset) < ($1.element["date"]?.string ?? "", $1.offset) }.map(\.element)
    }
}
