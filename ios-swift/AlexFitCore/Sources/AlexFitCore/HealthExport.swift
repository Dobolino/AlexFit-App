import Foundation

/// Echte Uhrzeiten einer Einheit in Millisekunden. Nur damit kommt sie in Apple Health.
struct ClockTimes: Hashable, Sendable {
    let start: Double
    let end: Double
    /// Je Beginn und Ende.
    let pauses: [[Double]]

    var activeSeconds: Double { (end - start - pauses.reduce(0) { $0 + $1[1] - $1[0] }) / 1000 }
    var json: JSONValue {
        ["start": .number(start.rounded()), "end": .number(end.rounded()), "pauses": .array(pauses.map { .array($0.map { .number($0.rounded()) }) })]
    }
    init(start: Double, end: Double, pauses: [[Double]]) { self.start = start; self.end = end; self.pauses = pauses }
    /// Verlangt eine lückenlose Reihenfolge, denn Sicherungen können verändert sein.
    init?(json: JSONValue?) {
        guard let start = json?["start"]?.number, let end = json?["end"]?.number, start > 0, start < end else { return nil }
        var last = start, pauses: [[Double]] = []
        for pause in json?["pauses"]?.array ?? [] {
            guard let pair = pause.array?.compactMap(\.number), pair.count == 2, last <= pair[0], pair[0] <= pair[1], pair[1] <= end else { return nil }
            last = pair[1]
            pauses.append(pair)
        }
        self.init(start: start, end: end, pauses: pauses)
    }
}

/// Warum ein Eintrag nicht in Apple Health kommt.
public enum HealthGap: String, Error, Sendable {
    case noTime = "Die Uhrzeit ist nicht gespeichert. Apple Health braucht Beginn und Ende."
    case unknownPauses = "Wann die Pausen waren, ist nicht gespeichert."
    case changed = "Datum oder Dauer wurden geändert. Die Uhrzeit passt nicht mehr dazu."
    case fromHealth = "Dieser Eintrag stammt aus Apple Health."
    case unreadable = "Dieser Eintrag ist unvollständig."
}

/// Ein Eintrag, den AlexFit in Apple Health anlegt.
public struct HealthItem: Hashable, Sendable, Identifiable {
    public enum Content: Hashable, Sendable {
        case strength(name: String)
        case cardio(CardioType, meters: Double?)
        case weight(kg: Double)
        /// Prozent, zum Beispiel 18.5.
        case bodyFat(percent: Double)
    }
    /// Bleibt bei Änderungen gleich. Daran erkennt Apple Health denselben Eintrag.
    public let id: String
    public let content: Content
    public let start: Date
    public let end: Date
    public let pauses: [DateInterval]

    /// Abschnitte ohne Pausen. Die Distanz gehört nur dorthin: Den Anteil in einer Pause zieht Apple Health ab.
    public var activeParts: [DateInterval] {
        let begins = [start] + pauses.map(\.end), ends = pauses.map(\.start) + [end]
        return zip(begins, ends).filter { $0 < $1 }.map { DateInterval(start: $0, end: $1) }
    }
    public var isWorkout: Bool { switch content { case .strength, .cardio: true; case .weight, .bodyFat: false } }
    /// Ändert sich, sobald in Apple Health etwas anderes stehen müsste.
    public var fingerprint: String {
        let body = switch content {
        case .strength(let name): "strength|\(name)"
        case .cardio(let type, let meters): "\(type.rawValue)|\(meters.map { "\($0)" } ?? "-")"
        case .weight(let kg): "kg|\(kg)"
        case .bodyFat(let percent): "bf|\(percent)"
        }
        func ms(_ date: Date) -> String { String(Int((date.timeIntervalSince1970 * 1000).rounded())) }
        return ([body, ms(start), ms(end)] + pauses.map { "\(ms($0.start))-\(ms($0.end))" }).joined(separator: "|")
    }

    init(id: String, content: Content, times: ClockTimes) {
        self.id = id; self.content = content
        start = Date(timeIntervalSince1970: times.start / 1000)
        end = Date(timeIntervalSince1970: times.end / 1000)
        pauses = times.pauses.map { DateInterval(start: Date(timeIntervalSince1970: $0[0] / 1000), end: Date(timeIntervalSince1970: $0[1] / 1000)) }
    }

    /// Eine Einheit aus dem Verlauf (`.history`) oder aus dem Cardio-Protokoll (`.cardio`).
    public static func workout(_ raw: JSONValue, from kind: RecordKind, timeZone: TimeZone = .current) -> Result<HealthItem, HealthGap> {
        guard let key = raw["id"]?.string, !key.isEmpty else { return .failure(.unreadable) }
        let own = raw[AppData.iPhoneKey]
        if own?["fromHealth"] == true { return .failure(.fromHealth) }
        var times = ClockTimes(json: own)
        if kind == .cardio {
            guard let entry = CardioEntry(json: raw) else { return .failure(.unreadable) }
            guard let times else { return .failure(.noTime) }
            guard abs(times.activeSeconds - entry.minutes * 60) <= 2, entry.date == Day(Date(timeIntervalSince1970: times.start / 1000), timeZone: timeZone) else { return .failure(.changed) }
            return .success(HealthItem(id: "cardio-\(key)", content: .cardio(entry.type, meters: entry.meters ?? entry.km.map { $0 * 1000 }), times: times))
        }
        let seconds = raw["durationSeconds"]?.number
        if times == nil {
            // Einheiten der Web-App: brauchbar, wenn zwischen Beginn und Ende keine Pause fehlt.
            guard let start = LogEntry.start(["startedAt": raw["startedAt"] ?? .null]), let end = LogEntry.start(["endedAt": raw["endedAt"] ?? .null]),
                  start < end, let seconds else { return .failure(.noTime) }
            guard abs(end.timeIntervalSince(start) - seconds) <= 5 else { return .failure(.unknownPauses) }
            times = ClockTimes(start: start.timeIntervalSince1970 * 1000, end: end.timeIntervalSince1970 * 1000, pauses: [])
        }
        guard let times else { return .failure(.noTime) }
        if let seconds, abs(times.activeSeconds - seconds) > 5 { return .failure(.unknownPauses) }
        let type: CardioType? = switch raw["energyType"]?.string {
        case "rowing": .rowing
        case "running": .jogging
        case "cycling": .cycling
        case "walking": .walking
        default: nil
        }
        return .success(HealthItem(id: "workout-\(key)", content: type.map { .cardio($0, meters: nil) } ?? .strength(name: raw["name"]?.string ?? "Krafttraining"), times: times))
    }

    /// Gewicht und, falls erfasst, Körperfett. Nur mit gespeicherter Uhrzeit.
    public static func body(_ raw: JSONValue, timeZone: TimeZone = .current) -> Result<[HealthItem], HealthGap> {
        guard let entry = WeightEntry(json: raw) else { return .failure(.unreadable) }
        let own = raw[AppData.iPhoneKey]
        if own?["fromHealth"] == true { return .failure(.fromHealth) }
        guard let at = own?["at"]?.number, at > 0 else { return .failure(.noTime) }
        guard Day(Date(timeIntervalSince1970: at / 1000), timeZone: timeZone) == entry.date else { return .failure(.changed) }
        let times = ClockTimes(start: at, end: at, pauses: [])
        var items = [HealthItem(id: "weight-\(entry.date.iso)", content: .weight(kg: entry.kg), times: times)]
        if let fat = entry.bodyFat, WeightEntry.validBodyFat.contains(fat) { items.append(HealthItem(id: "bodyfat-\(entry.date.iso)", content: .bodyFat(percent: fat), times: times)) }
        return .success(items)
    }
}

/// Ein Training einer anderen App, das ins Cardio-Protokoll übernommen werden kann.
public struct ForeignWorkout: Hashable, Sendable, Identifiable {
    public let id: String
    public let type: CardioType
    public let start: Date
    public let seconds: Double
    public let meters: Double?
    public let heartRate: Double?
    public let source: String
    public init(id: String, type: CardioType, start: Date, seconds: Double, meters: Double?, heartRate: Double?, source: String) {
        self.id = id; self.type = type; self.start = start; self.seconds = seconds; self.meters = meters; self.heartRate = heartRate; self.source = source
    }
}

/// Eine Gewichtsmessung einer anderen App oder Waage.
public struct ForeignWeight: Hashable, Sendable, Identifiable {
    public let date: Date
    public let kg: Double
    public let bodyFat: Double?
    public let source: String
    public var id: Date { date }
    public init(date: Date, kg: Double, bodyFat: Double?, source: String) { self.date = date; self.kg = kg; self.bodyFat = bodyFat; self.source = source }
}

extension AppData {
    /// Alles, was in Apple Health stehen kann.
    public func healthItems(timeZone: TimeZone = .current) -> [HealthItem] {
        self[.history].compactMap { try? HealthItem.workout($0, from: .history, timeZone: timeZone).get() }
            + self[.cardio].compactMap { try? HealthItem.workout($0, from: .cardio, timeZone: timeZone).get() }
            + self[.weights].flatMap { (try? HealthItem.body($0, timeZone: timeZone).get()) ?? [] }
    }

    /// Letzte Messung pro Tag, nur für Tage ohne eigenen Eintrag. Neueste zuerst.
    public func newWeights(_ found: [ForeignWeight], timeZone: TimeZone = .current) -> [ForeignWeight] {
        let taken = Set(weights.map(\.date))
        return Dictionary(grouping: found.filter { WeightEntry.validKg.contains($0.kg) }) { Day($0.date, timeZone: timeZone) }
            .filter { !taken.contains($0.key) }.compactMap { $0.value.max { $0.date < $1.date } }.sorted { $0.date > $1.date }
    }
    /// Trainings, die noch nicht übernommen sind. `isKnown`: Am selben Tag gibt es schon eine Einheit dieser Sportart.
    public func newWorkouts(_ found: [ForeignWorkout], timeZone: TimeZone = .current) -> [(workout: ForeignWorkout, isKnown: Bool)] {
        let ids = Set(self[.cardio].compactMap { $0["id"]?.string }), entries = cardioEntries
        return found.filter { !ids.contains("cardio-hk-\($0.id)") && $0.seconds >= 1 }.sorted { $0.start > $1.start }.map { workout in
            let day = Day(workout.start, timeZone: timeZone)
            return (workout, entries.contains { $0.date == day && $0.type == workout.type })
        }
    }

    public mutating func adopt(_ weight: ForeignWeight, timeZone: TimeZone = .current) throws(BodyError) {
        guard !newWeights([weight], timeZone: timeZone).isEmpty else { return }
        let day = Day(weight.date, timeZone: timeZone), fat = weight.bodyFat.map { round($0, digits: 1) }
        try saveWeight(WeightEntry(date: day, kg: round(weight.kg, digits: 2), bodyFat: fat.flatMap { WeightEntry.validBodyFat.contains($0) ? $0 : nil }), note: "")
        if let index = self[.weights].lastIndex(where: { $0["date"]?.day == day }) { self[.weights][index][Self.iPhoneKey] = Self.origin(weight.source) }
    }
    public mutating func adopt(_ workout: ForeignWorkout, timeZone: TimeZone = .current) {
        guard !newWorkouts([workout], timeZone: timeZone).isEmpty else { return }
        let meters = workout.meters.flatMap { $0 > 0 ? $0 : nil }
        let entry = CardioEntry(type: workout.type, date: Day(workout.start, timeZone: timeZone), minutes: round(workout.seconds / 60, digits: 2),
                                km: meters.map { round($0 / 1000, digits: 2) }.flatMap { $0 > 0 ? $0 : nil }, meters: meters.map { $0.rounded() },
                                heartRate: workout.heartRate.map { $0.rounded() })
        self[.cardio] = Self.byDate(self[.cardio] + [entry.json(basedOn: ["id": .string("cardio-hk-\(workout.id)"), Self.iPhoneKey: Self.origin(workout.source)])])
    }
    private static func origin(_ source: String) -> JSONValue { ["fromHealth": true, "source": .string(source)] }
}

extension JSONValue {
    /// Von welcher App ein übernommener Eintrag stammt.
    public var healthSource: String? { self[AppData.iPhoneKey]?["fromHealth"] == true ? self[AppData.iPhoneKey]?["source"]?.string : nil }
}
