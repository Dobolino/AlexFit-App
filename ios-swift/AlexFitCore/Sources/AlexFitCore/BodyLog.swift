import Foundation

public enum BodyError: String, Error, Sendable {
    case weight = "Bitte ein Gewicht zwischen 30 und 300 kg eingeben."
    case bodyFat = "Bitte einen Körperfettwert zwischen 5 und 60 % eingeben."
    case waist = "Bitte einen Umfang zwischen 40 und 200 cm eingeben."
    case tooFewWeights = "Für einen belastbaren Trend mindestens drei Gewichtsmessungen pro Vergleichswoche erfassen."
}

/// Bauchumfang auf Nabelhöhe.
public struct WaistEntry: Hashable, Sendable {
    public var date: Day
    public var cm: Double
    public init(date: Day, cm: Double) { self.date = date; self.cm = cm }
    init?(json: JSONValue) {
        guard let date = json["date"]?.day, let cm = json["waistCm"]?.number, cm > 0 else { return nil }
        self.init(date: date, cm: cm)
    }
    public static let valid = 40.0...200.0
}

/// Weg vom Start- zum Zielgewicht.
public struct WeightGoal: Hashable, Sendable {
    public let start: Double
    public let goal: Double
    /// Anteil des Wegs zwischen 0 und 1. Ohne Unterschied zwischen Start und Ziel gibt es keinen.
    public func fraction(at current: Double) -> Double? {
        start == goal ? nil : max(0, min(1, (start - current) / (start - goal)))
    }
}

extension AppData {
    public var waists: [WaistEntry] { self[.measurements].compactMap(WaistEntry.init(json:)).sorted { $0.date < $1.date } }

    public var weightGoal: WeightGoal? {
        guard let start = meta["startKg"]?.number, let goal = meta["goalKg"]?.number, start > 0, goal > 0 else { return nil }
        return WeightGoal(start: start, goal: goal)
    }
    public mutating func setWeightGoal(start: Double, goal: Double) throws(BodyError) {
        guard WeightEntry.validKg.contains(start), WeightEntry.validKg.contains(goal) else { throw .weight }
        meta["startKg"] = .number(start)
        meta["goalKg"] = .number(goal)
    }

    public func weightNote(on day: Day) -> String { self[.weights].last { $0["date"]?.day == day }?["note"]?.string ?? "" }

    /// Ein Wert pro Tag. Gibt es schon einen, wird er ersetzt; weitere Angaben darin bleiben.
    /// `now` ist die Uhrzeit der Eingabe. Gemerkt wird sie nur für Werte von heute, sonst wäre sie erfunden.
    public mutating func saveWeight(_ entry: WeightEntry, note: String, at now: Date? = nil, timeZone: TimeZone = .current) throws(BodyError) {
        guard WeightEntry.validKg.contains(entry.kg) else { throw .weight }
        if let bodyFat = entry.bodyFat, !WeightEntry.validBodyFat.contains(bodyFat) { throw .bodyFat }
        var list = self[.weights]
        let index = list.lastIndex { $0["date"]?.day == entry.date }
        var json = index.map { list[$0] } ?? ["date": .string(entry.date.iso)]
        json["kg"] = .number(entry.kg)
        json["bf"] = entry.bodyFat.map(JSONValue.number)
        json["note"] = .string(note.trimmingCharacters(in: .whitespacesAndNewlines))
        if let now, json[Self.iPhoneKey] == nil, Day(now, timeZone: timeZone) == entry.date { json[Self.iPhoneKey] = ["at": .number((now.timeIntervalSince1970 * 1000).rounded())] }
        if let index { list[index] = json } else { list.append(json) }
        self[.weights] = Self.byDate(list)
    }
    /// Löscht den angezeigten, also den letzten Wert eines Tages.
    public mutating func deleteWeight(_ entry: WeightEntry) {
        guard let index = self[.weights].lastIndex(where: { WeightEntry(json: $0) == entry }) else { return }
        self[.weights].remove(at: index)
    }

    public mutating func saveWaist(_ entry: WaistEntry) throws(BodyError) {
        guard WaistEntry.valid.contains(entry.cm) else { throw .waist }
        let json: JSONValue = ["id": .string(entry.date.iso), "date": .string(entry.date.iso), "waistCm": .number(entry.cm)]
        self[.measurements] = Self.byDate(self[.measurements].filter { $0["date"]?.day != entry.date } + [json])
    }
    public mutating func deleteWaist(on day: Day) { self[.measurements].removeAll { $0["date"]?.day == day } }

    // MARK: Fortschrittscheck

    public func isCheckInDue(today: Day) -> Bool { ProgressCheck.isDue(lastChecks: checkInDays, today: today) }

    /// Hält den Trend von heute fest. Der nächste Check ist in 14 Tagen fällig.
    public mutating func completeCheckIn(today: Day) throws(BodyError) {
        let trend = WeightTrend(weights, until: today)
        guard trend.isReady else { throw .tooFewWeights }
        func number(_ value: Double?) -> JSONValue { value.map(JSONValue.number) ?? .null }
        let summary: JSONValue = [
            "date": .string(today.iso),
            "trend": ["current": number(trend.current), "previous": number(trend.previous), "currentCount": .number(Double(trend.currentCount)),
                      "previousCount": .number(Double(trend.previousCount)), "ready": true, "change": number(trend.change)],
        ]
        self[.checkins] = self[.checkins].filter { $0["date"]?.day != today } + [["id": .string(today.iso), "date": .string(today.iso), "summary": summary]]
    }

    /// Bericht für den Coach. Gleiche Zeilen wie in der Web-App; Erholung und Beschwerden sind ausgeschrieben.
    public func coachReport(today: Day, title: (String) -> String) -> String {
        func number(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(Locale(identifier: "de_CH"))) }
        let trend = WeightTrend(weights, until: today), recent = (today + -20)...today
        let goal = coach["profile"]?["goalMode"]?.string.map { $0 == "recomp" ? "Rekomposition" : $0 } ?? "offen"
        let rides = cardio.filter { $0.type == .cycling && recent.contains($0.date) }
        func sets(_ exercise: ExerciseRecord) -> String {
            exercise.sets.map { set in
                (set.weight.flatMap { $0 > 0 ? "\(number($0)) kg × " : nil } ?? "")
                    + (exercise.unit == .seconds ? "\(set.seconds ?? set.reps ?? 0) s" : "\(set.reps ?? 0) Wdh") + (set.rpe.map { " RPE \(number($0))" } ?? "")
            }.joined(separator: ", ")
        }
        var lines = [
            "AlexFit Check-in · \(today.iso)", "Ziel: \(goal)",
            "Gewichtsmittel letzte / vorherige 7 Tage: \(trend.current.map(number) ?? "offen") / \(trend.previous.map(number) ?? "offen") kg (\(trend.currentCount)/\(trend.previousCount) Messtage)",
            "Gewichtstrend: \(trend.isReady ? "\(number(trend.change ?? 0)) kg/Woche" : "noch zu wenig Daten")",
            "Bauchumfang: \(waists.suffix(3).map { "\($0.date.iso) \(number($0.cm)) cm" }.joined(separator: "; "))",
            "Ernährung wird separat in Yazio geführt.", "Training (letzte 21 Tage):",
        ]
        lines += workouts.filter { recent.contains($0.date) }.map { workout in
            "\(workout.date.iso) \(workout.name ?? "Training") (\(workout.minutes.map(number) ?? "?") Min): "
                + workout.exercises.map { "\(title($0.name)): \(sets($0))" }.joined(separator: " | ")
        }
        lines.append("Bike: \(rides.count) Ausfahrten, \(number(roundHalfUp(rides.reduce(0) { $0 + $1.minutes }))) Minuten")
        lines.append("Erholung (Schlaf/Energie/Stress): " + recovery.filter { ((today + -13)...today).contains($0.date) }
            .map { "\($0.date.iso) \($0.sleep)/\($0.energy)/\($0.stress)" + (($0.note ?? "").isEmpty ? "" : " \($0.note!)") }.joined(separator: "; "))
        lines.append("Beschwerden: " + painReports.filter { recent.contains($0.date) }.map {
            "\($0.date.iso) \($0.exercise.isEmpty ? "allgemein" : title($0.exercise)) \(number($0.score))/10" + ($0.neurological ? ", neurologische Symptome gemeldet" : "")
                + (($0.note ?? "").isEmpty ? "" : ", \($0.note!)")
        }.joined(separator: "; "))
        lines.append("Bitte Kalorienbedarf, Trainingslast und nächste Schritte anhand dieser Daten prüfen.")
        return lines.joined(separator: "\n")
    }
}

/// Fortschrittsfoto, gespeichert wie in der Web-App als JPEG in Textform.
public struct PhotoEntry: Hashable, Sendable, Identifiable {
    public let id: String
    public let date: Day
    /// «data:image/jpeg;base64,…»
    public let dataURL: String
    public init?(json: JSONValue) {
        guard let id = json["id"]?.string, let date = json["date"]?.day, let data = json["data"]?.string else { return nil }
        self.id = id; self.date = date; dataURL = data
    }
    public var jpeg: Data? { dataURL.split(separator: ",", maxSplits: 1).last.flatMap { Data(base64Encoded: String($0), options: .ignoreUnknownCharacters) } }
}

extension AppData {
    /// Neueste zuerst.
    public var photos: [PhotoEntry] {
        self[.photos].compactMap(PhotoEntry.init(json:)).enumerated().sorted { ($0.element.date, $0.offset) > ($1.element.date, $1.offset) }.map(\.element)
    }
    public mutating func addPhoto(jpeg: Data, date: Day, id: String) {
        self[.photos].append(["id": .string(id), "date": .string(date.iso), "data": .string("data:image/jpeg;base64," + jpeg.base64EncodedString())])
    }
    public mutating func deletePhoto(id: String) { self[.photos].removeAll { $0["id"]?.string == id } }
}
