import Foundation

public enum ImportMode: String, CaseIterable, Sendable {
    /// Ergänzt fehlende Einträge. Nichts wird gelöscht.
    case merge
    /// Ersetzt alle Bereiche, die in der Datei stehen.
    case replace
}

/// Das fertig berechnete Ergebnis eines Imports. Gespeichert ist noch nichts.
public struct ImportPlan: Sendable {
    public struct Row: Hashable, Sendable, Identifiable {
        public let title: String
        /// Einträge in der Datei
        public let inFile: Int
        /// Bisher auf dem iPhone
        public let current: Int
        public let new: Int
        /// Schon auf dem iPhone oder mehrfach in der Datei
        public let existing: Int
        /// Einträge ohne nötige Angaben. Sie werden nicht hinzugefügt.
        public let unreadable: Int
        public var id: String { title }
    }

    public let mode: ImportMode
    public let result: AppData
    public let rows: [Row]
    /// Bereiche, die in der Datei fehlen. Beim Ersetzen bleiben sie unverändert.
    public let missing: [String]
    public var newCount: Int { rows.reduce(0) { $0 + $1.new } }

    public init(_ backup: Backup, into current: AppData, mode: ImportMode, today: Day, now: Date = .now) {
        self.mode = mode
        let incoming = backup.data
        var rows: [Row] = [], missing: [String] = [], result = current

        for kind in RecordKind.allCases {
            guard incoming.values[kind.rawValue]?.array != nil else { missing.append(kind.title); continue }
            let entries = incoming[kind]
            var merged = current[kind], new = 0, existing = 0, unreadable = 0
            // Alte deutsche Übungsnamen gleich übersetzen, sonst passen sie nicht zum Verlauf.
            let translate = kind == .history && incoming.meta["namesMigrated"]?.isTruthy != true
            var keys = MergeKeys(kind: kind, entries: merged)
            for entry in entries {
                switch keys.check(entry) {
                case .unreadable: unreadable += 1
                case .existing: existing += 1
                case .new:
                    new += 1
                    var added = translate ? AppDataMigration.translatingNames(entry) : entry
                    if kind == .cardio { added["time"] = .number(round(entry["time"]?.number ?? 0, digits: 2)) }
                    if kind == .history, added["id"]?.isTruthy != true {
                        added["id"] = .string("h\(Int(now.timeIntervalSince1970 * 1000))\(UUID().uuidString.lowercased().prefix(8))")
                    }
                    merged.append(added)
                    keys.insert(added)
                }
            }
            if new > 0, kind != .photos, kind != .templates {
                merged = merged.enumerated().sorted {
                    ($0.element["date"]?.string ?? "", $0.offset) < ($1.element["date"]?.string ?? "", $1.offset)
                }.map(\.element)
            }
            rows.append(Row(title: kind.title, inFile: entries.count, current: current[kind].count, new: new, existing: existing, unreadable: unreadable))
            result[kind] = mode == .merge ? merged : entries
        }

        if incoming.values["coach"] != nil {
            for list in CoachList.allCases where !incoming[list].isEmpty || !current[list].isEmpty {
                let known = Set(current[list].map(AppData.coachKey))
                let keys = incoming[list].filter { $0.object != nil }.map(AppData.coachKey)
                let new = Set(keys).subtracting(known).count
                rows.append(Row(title: list.title, inFile: incoming[list].count, current: current[list].count, new: new,
                                existing: keys.count - new, unreadable: incoming[list].count - keys.count))
            }
            result.coach = mode == .merge
                ? AppData.mergedCoach(current.coach, incoming.coach) : AppData.normalizedCoach(incoming.coach)
        } else {
            missing.append("Plan und Befinden")
        }

        let hasMeta = incoming.values["meta"]?.object != nil
        if !hasMeta { missing.append("Einstellungen") }
        switch mode {
        case .merge:
            if hasMeta { result.meta = AppData.mergedMeta(current.meta, incoming.meta) }
            // Unbekannte Bereiche nur ergänzen. Laufende Einheiten bleiben die vom iPhone.
            let skipped: Set = ["meta", "coach", "activeSession", AppData.iPhoneKey]
            for (key, value) in incoming.values where result.values[key] == nil && !skipped.contains(key) { result.values[key] = value }
        case .replace:
            if hasMeta {
                result.meta = incoming.meta
                result.meta["v"] = .number(max(incoming.meta["v"]?.number ?? 1, Double(Backup.schemaVersion)))
            }
            let handled = Set(RecordKind.allCases.map(\.rawValue) + ["meta", "coach"])
            for (key, value) in incoming.values where !handled.contains(key) {
                // Eine leere laufende Einheit in der Datei beendet die aktuelle nicht.
                if key == "activeSession", !value.isTruthy { continue }
                result.values[key] = value
            }
        }
        AppDataMigration.run(on: &result, today: today)
        self.result = result
        self.rows = rows
        self.missing = missing
    }
}

/// Erkennt doppelte Einträge wie die Web-App.
private struct MergeKeys {
    enum Outcome { case new, existing, unreadable }
    let kind: RecordKind
    var keys: Set<[String]> = []
    var minutes: [[String]: [Double]] = [:]

    init(kind: RecordKind, entries: [JSONValue]) {
        self.kind = kind
        entries.forEach { insert($0) }
    }

    private func text(_ entry: JSONValue, _ key: String) -> String? {
        guard let value = entry[key], value.isTruthy else { return nil }
        return value.string ?? value.number.map { "\($0)" }
    }

    private func keys(of entry: JSONValue) -> [[String]] {
        switch kind {
        case .history: [text(entry, "id").map { ["id", $0] }, ["name", entry["date"]?.string ?? "", entry["name"]?.string ?? ""]].compactMap { $0 }
        case .weights, .recovery: text(entry, "date").map { [[$0]] } ?? []
        case .photos, .templates: text(entry, "id").map { [[$0]] } ?? []
        case .cardio: []
        }
    }

    mutating func insert(_ entry: JSONValue) {
        keys.formUnion(keys(of: entry))
        if kind == .cardio {
            minutes[[entry["date"]?.string ?? "", entry["type"]?.string ?? ""], default: []].append(entry["time"]?.number ?? 0)
        }
    }

    func check(_ entry: JSONValue) -> Outcome {
        let needed: [String] = switch kind {
        case .history: []
        case .weights: ["date", "kg"]
        case .cardio: ["date", "type", "time"]
        case .recovery: ["date", "sleep", "energy", "stress"]
        case .photos, .templates: ["id"]
        }
        guard entry.object != nil, needed.allSatisfy({ entry[$0]?.isTruthy == true }) else { return .unreadable }
        if kind == .cardio {
            let time = round(entry["time"]?.number ?? 0, digits: 2)
            let known = minutes[[entry["date"]?.string ?? "", entry["type"]?.string ?? ""]] ?? []
            return known.contains { abs($0 - time) < 1 } ? .existing : .new
        }
        return keys(of: entry).contains(where: keys.contains) ? .existing : .new
    }
}

extension AppData {
    static let stagesVersion = "custom-2026-10-26"
    static let coachDefaults: [String: JSONValue] = {
        var values: [String: JSONValue] = [
            "version": 1,
            "profile": [
                "age": .null, "heightCm": .null, "sex": "male", "bodyFatPct": .null, "experience": "", "sessionMinutes": .null,
                "neckSensitive": true, "restrictionsConfirmed": false, "goalMode": "recomp",
                "dumbbellWeights": .array(DumbbellSteps.standard.weights.map(JSONValue.number)),
                "targetWeeklyChange": .null, "energyAdjustmentKcal": .null, "bikePerWeek": .null,
            ],
            "blockedExercises": .array(["Farmer's Walk (Dumbbells)", "Pike Push-ups", "Dumbbell Shrugs"].map(JSONValue.string)),
        ]
        for list in CoachList.allCases { values[list.rawValue] = [] }
        return values
    }()

    static func normalizedCoach(_ input: JSONValue) -> JSONValue {
        guard let input = input.object else { return .object(coachDefaults) }
        var coach = coachDefaults.merging(input) { $1 }
        coach["version"] = 1
        for (key, value) in coachDefaults where value.array != nil && input[key]?.array == nil { coach[key] = value }
        var profile = (coachDefaults["profile"]?.object ?? [:]).merging(input["profile"]?.object ?? [:]) { $1 }
        let steps = DumbbellSteps((profile["dumbbellWeights"]?.array ?? []).compactMap(\.number))
        profile["dumbbellWeights"] = .array(steps.weights.map(JSONValue.number))
        coach["profile"] = .object(profile)
        return .object(coach)
    }

    static func coachKey(_ entry: JSONValue) -> String {
        for key in ["id", "date"] {
            if let value = entry[key], value.isTruthy { return value.string ?? value.number.map { "\($0)" } ?? "" }
        }
        return (try? entry.data()).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    /// Vorhandene Angaben gehen vor, fehlende kommen aus der Datei.
    static func mergedCoach(_ current: JSONValue, _ incoming: JSONValue) -> JSONValue {
        let a = normalizedCoach(current), b = normalizedCoach(incoming)
        // Unbekannte Felder der Datei ergänzen, damit nichts verloren geht.
        var out = JSONValue.object((b.object ?? [:]).merging(a.object ?? [:]) { $1 })
        let configured = a["profile"]?["configured"]?.isTruthy == true || a["profile"]?["restrictionsConfirmed"]?.isTruthy == true
        var profile = b["profile"]?.object ?? [:]
        if configured { profile.merge(a["profile"]?.object ?? [:]) { $1 } }
        if a["weightStagesVersion"]?.string == stagesVersion { profile["dumbbellWeights"] = a["profile"]?["dumbbellWeights"] }
        out["profile"] = .object(profile)
        var seen: Set<JSONValue> = []
        out["blockedExercises"] = .array(((a["blockedExercises"]?.array ?? []) + (b["blockedExercises"]?.array ?? [])).filter { seen.insert($0).inserted })
        for list in CoachList.allCases {
            var order: [String] = [], values: [String: JSONValue] = [:]
            for entry in (b[list.rawValue]?.array ?? []) + (a[list.rawValue]?.array ?? []) where entry.object != nil {
                let key = coachKey(entry)
                if values.updateValue(entry, forKey: key) == nil { order.append(key) }
            }
            out[list.rawValue] = .array(order.compactMap { values[$0] })
        }
        return out
    }

    /// Beim Hinzufügen bleiben Phase und Einstellungen gleich. Nur Skips und fehlende Angaben kommen dazu.
    static func mergedMeta(_ current: JSONValue, _ incoming: JSONValue) -> JSONValue {
        var meta = current
        for key in ["templateSchedule", "reminderTime"] where meta[key]?.isTruthy != true && incoming[key]?.isTruthy == true {
            meta[key] = incoming[key]
        }
        if let skips = incoming["graceSkipsByMonth"]?.object {
            var merged = meta["graceSkipsByMonth"]?.object ?? [:]
            for (month, days) in skips {
                guard let days = days.array else { continue }
                var known = merged[month]?.array ?? []
                for day in days where !known.contains(day) { known.append(day) }
                merged[month] = .array(known)
            }
            meta["graceSkipsByMonth"] = .object(merged)
        }
        if let backup = incoming["lastBackup"]?.string, !backup.isEmpty, backup > meta["lastBackup"]?.string ?? "" {
            meta["lastBackup"] = .string(backup)
        }
        if incoming["namesMigrated"]?.isTruthy == true { meta["namesMigrated"] = true }
        return meta
    }
}

/// Bringt ältere Sicherungen auf den heutigen Stand, wie die Web-App beim Start.
enum AppDataMigration {
    static func run(on data: inout AppData, today: Day) {
        var meta = data.meta
        if meta["namesMigrated"]?.isTruthy != true {
            data[.history] = data[.history].map(translatingNames)
            meta["namesMigrated"] = true
        }
        if meta["graceSkipsByMonth"]?.isTruthy != true { meta["graceSkipsByMonth"] = [:] }
        if meta["coachMigration"]?.isTruthy != true {
            if meta["cycleStart"]?.isTruthy != true {
                meta["cycleStart"] = meta["programStart"]?.isTruthy == true ? meta["programStart"] : .string(today.iso)
            }
            meta["cycleWeeks"] = .number(Double(TrainingPlan.cycleWeeks))
            meta["coachMigration"] = true
            meta["v"] = 4
        }
        let phase = meta["activePhase"]?.string.flatMap(PhaseID.init) ?? .p1
        data[.history] = data[.history].map { fillingDayID($0, phase: phase) }
        data[.cardio] = data[.cardio].map { entry in
            guard let time = entry["time"]?.number else { return entry }
            var entry = entry
            entry["time"] = .number(round(time, digits: 2))
            return entry
        }

        var coach = AppData.normalizedCoach(data.coach)
        if coach["weightStagesVersion"]?.string != AppData.stagesVersion {
            var profile = coach["profile"] ?? [:]
            profile["dumbbellWeights"] = .array(DumbbellSteps.standard.weights.map(JSONValue.number))
            coach["profile"] = profile
            coach["weightStagesVersion"] = .string(AppData.stagesVersion)
        }
        if coach["planV2Unblocked"]?.isTruthy != true {
            let released: Set = ["Dumbbell Shoulder Press", "Overhead Triceps Extension"]
            coach["blockedExercises"] = .array((coach["blockedExercises"]?.array ?? []).filter { !released.contains($0.string ?? "") })
            coach["planV2Unblocked"] = true
        }
        if meta["trainingPlanVersion"]?.string != TrainingPlan.version { startCurrentPlan(&data, &meta, &coach, today: today) }
        data.meta = meta
        data.coach = coach
    }

    /// Sicherungen vor dem aktuellen Plan: alter Stand ins Archiv, Phase 1 beginnt heute.
    private static func startCurrentPlan(_ data: inout AppData, _ meta: inout JSONValue, _ coach: inout JSONValue, today: Day) {
        let plans = coach["weekPlans"]?.array ?? []
        func isReplaced(_ plan: JSONValue) -> Bool {
            guard let date = plan["date"]?.string, let type = plan["type"]?.string else { return false }
            return date >= today.iso && ["d1", "d2", "d3", "d4", "d5"].contains(type) && plan["slot"]?.string == "primary"
        }
        coach["trainingPlanArchives"] = .array((coach["trainingPlanArchives"]?.array ?? []) + [[
            "activatedAt": .string(today.iso), "settings": meta, "weekPlans": .array(plans.filter(isReplaced)),
        ]])
        coach["weekPlans"] = .array(plans.filter { !isReplaced($0) })
        let split: Set = ["Brust / Trizeps", "Beine / Core", "Rücken / Bizeps", "Schulter / Core"]
        let linked = Set((meta["templateSchedule"]?.object ?? [:]).values)
        data[.templates] = data[.templates].map { template in
            let name = template["name"]?.string ?? "", dayName = template["dayName"]?.string ?? ""
            guard template["id"].map(linked.contains) == true || split.contains(dayName), !name.hasPrefix("Archiv 4er-Split") else { return template }
            var template = template
            let label = !name.isEmpty ? name : !dayName.isEmpty ? dayName : "Vorlage"
            template["name"] = .string("Archiv 4er-Split Juni–Juli · " + label)
            return template
        }
        let program = ProgramState(startingOn: today)
        meta["personalTemplatesRestored"] = nil
        meta["gymMode"] = false
        meta["trainingPlanVersion"] = .string(TrainingPlan.version)
        meta["templateSchedule"] = [:]
        meta["activePhase"] = "p1"
        meta["programStart"] = .string(today.iso)
        meta["programEnd"] = .string(program.phaseEnd.iso)
        meta["cycleStart"] = .string(today.iso)
        meta["cycleWeeks"] = .number(Double(TrainingPlan.cycleWeeks))
    }

    static func translatingNames(_ workout: JSONValue) -> JSONValue {
        guard let exercises = workout["exercises"]?.array else { return workout }
        var workout = workout
        workout["exercises"] = .array(exercises.map { exercise in
            guard let name = exercise["name"]?.string.flatMap({ ExerciseCatalog.shared.legacyNames[$0] }) else { return exercise }
            var exercise = exercise
            exercise["name"] = .string(name)
            return exercise
        })
        return workout
    }

    private static func fillingDayID(_ workout: JSONValue, phase: PhaseID) -> JSONValue {
        let active = TrainingPlan.phase(phase), dayID = workout["dayId"]?.string ?? ""
        let own = PhaseID(rawValue: workout["phaseId"]?.string ?? "p1").map(TrainingPlan.phase)
        if active.day(dayID) != nil || own?.day(dayID) != nil { return workout }
        guard let name = workout["name"]?.string,
              let day = active.days.first(where: { $0.name == name }) ?? own?.days.first(where: { $0.name == name }) else { return workout }
        var workout = workout
        workout["dayId"] = .string(day.id)
        return workout
    }
}
