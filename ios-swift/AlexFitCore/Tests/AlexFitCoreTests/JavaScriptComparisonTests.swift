#if os(macOS)
import CryptoKit
import Foundation
import JavaScriptCore
import Testing
@testable import AlexFitCore

/// Führt `coach-core.js` und `training-plans.js` direkt aus und vergleicht sie mit dem Swift-Paket.
@Suite struct JavaScriptComparisonTests {
    static let repository = URL(filePath: #filePath).appending(path: "../../../../..").standardizedFileURL
    let js: JSContext

    init() throws {
        js = try #require(JSContext())
        for file in ["coach-core.js", "training-plans.js"] {
            js.evaluateScript(try String(contentsOf: Self.repository.appending(path: file), encoding: .utf8))
        }
        try #require(js.exception == nil)
        js.evaluateScript("function run(name, args) { return JSON.stringify(AlexFitCore[name](...JSON.parse(args))); }")
    }

    private struct Arguments: Encodable {
        let values: [any Encodable]
        func encode(to encoder: any Encoder) throws {
            var list = encoder.unkeyedContainer()
            for value in values { try list.encode(value) }
        }
    }

    private func call<T: Decodable>(_ name: String, _ values: any Encodable...) throws -> T {
        let arguments = String(decoding: try JSONEncoder().encode(Arguments(values: values)), as: UTF8.self)
        let result = js.objectForKeyedSubscript("run").call(withArguments: [name, arguments])?.toString() ?? ""
        try #require(js.exception == nil, "\(js.exception?.toString() ?? "")")
        return try JSONDecoder().decode(T.self, from: Data(result.utf8))
    }

    /// Schlägt an, wenn sich die Web-App ändert. Dann `Tools/generate-fixtures.cjs` neu ausführen.
    @Test func fixturesMatchCurrentWebApp() throws {
        for (file, expected) in WebRules.shared.hashes {
            let digest = SHA256.hash(data: try Data(contentsOf: Self.repository.appending(path: file)))
            #expect(digest.map { String(format: "%02x", $0) }.joined() == expected, "\(file) hat sich geändert")
        }
    }

    @Test func trainingPlan() throws {
        struct Exercise: Decodable { let id: String }
        struct PlanDayJS: Decodable {
            let id: String, label: String, name: String, color: String, muscles: [String], duration: String
            let flexibleCardio: Bool?, note: String?, exercises: [ExerciseTemplate]
        }
        struct PhaseJS: Decodable {
            let label: String, subtitle: String, weeks: Int, color: String, rir: String, guidance: String
            let version: String, restTimer: Int, schedule: [String: String], days: [PlanDayJS]
        }
        let json = try #require(js.evaluateScript("JSON.stringify(AlexFitTraining.buildPlans())")?.toString())
        let plans = try JSONDecoder().decode([String: PhaseJS].self, from: Data(json.utf8))
        #expect(Set(plans.keys) == Set(TrainingPlan.phases.map(\.id.rawValue)))
        #expect(TrainingPlan.phases.reduce(0) { $0 + $1.weeks } == TrainingPlan.cycleWeeks)
        for mine in TrainingPlan.phases {
            let web = try #require(plans[mine.id.rawValue])
            #expect(web.version == TrainingPlan.version && web.restTimer == TrainingPlan.defaultRestSeconds)
            #expect(mine.label == web.label && mine.subtitle == web.subtitle && mine.weeks == web.weeks)
            #expect(mine.color == web.color && mine.reserve == web.rir && mine.guidance == web.guidance)
            #expect(web.schedule == Dictionary(uniqueKeysWithValues: TrainingPlan.schedule.map { (String($0), $1) }))
            #expect(mine.days.map(\.id) == web.days.map(\.id))
            for (a, b) in zip(mine.days, web.days) {
                #expect(a.label == b.label && a.name == b.name && a.color == b.color && a.muscles == b.muscles)
                #expect(a.duration == b.duration && a.isFlexibleCardio == (b.flexibleCardio ?? false) && a.note == b.note)
                #expect(a.exercises.count == b.exercises.count)
                for (x, y) in zip(a.exercises, b.exercises) {
                    // `false` und «nicht angegeben» bedeuten dasselbe.
                    func plain(_ e: ExerciseTemplate) -> ExerciseTemplate {
                        var e = e
                        if e.isMain == false { e.isMain = nil }
                        if e.bodyweight == false { e.bodyweight = nil }
                        if e.unit == .reps { e.unit = nil }
                        return e
                    }
                    #expect(plain(x) == plain(y), "\(mine.id) \(a.id)")
                    #expect(ExerciseDefinition(x) == ExerciseDefinition(y))
                }
            }
        }
    }

    @Test func dates() throws {
        // Jeder Tag von 1999 bis 2101: Monats- und Jahreswechsel, Schaltjahre.
        struct Row: Decodable, Equatable { let d: String, m: String, p: String }
        let start = day("1999-12-25"), count = start.days(to: day("2101-03-02"))
        let json = try #require(js.evaluateScript("""
            JSON.stringify(Array.from({length: \(count)}, (_, i) => { const C = AlexFitCore, d = C.addDays('\(start.iso)', i);
            return {d, m: C.monday(d), p: C.addDays(d, -45)}; }))
            """)?.toString())
        let web = try JSONDecoder().decode([Row].self, from: Data(json.utf8))
        let mine = (0..<count).map { i in
            let d = start + i
            return Row(d: d.iso, m: d.monday.iso, p: (d + -45).iso)
        }
        #expect(web.count == count && web == mine)
        #expect(mine.allSatisfy { Day($0.d)?.iso == $0.d })

        for text in ["2026-02-29", "2028-02-29", "2100-02-29", "2026-13-01", "2026-00-10", "2026-04-31", "2026-1-01", "", "abc", "2026-12-29T10:00", " 2026-12-29"] {
            let valid = js.evaluateScript("!!AlexFitCore.isoDate(\(String(reflecting: text)))")?.toBool()
            #expect((Day(text) != nil) == valid, "\(text)")
        }
        #expect(try call("daysBetween", "2026-12-29", "2027-03-29") as Int == day("2026-12-29").days(to: day("2027-03-29")))
    }

    @Test func roundingAndRepRanges() throws {
        var random = SeededRandom(state: 7)
        let values = [0, 0.5, -0.5, 1.005, 2.675, -2.5, 1.45, 82.345] + (0..<2000).map { _ in Double.random(in: -300...300, using: &random) }
        for value in values {
            for digits in 0...2 { #expect(round(value, digits: digits) == (try call("round", value, digits) as Double), "\(value)") }
        }
        struct Range: Decodable { let min: Int, max: Int }
        for text in ["8–12", "8-12", "8 – 12 je Seite", "10", "20–30 s je Seite", "", "max", "AMRAP 8", "12–", "5 Min"] {
            let web: Range? = try call("repRange", text)
            let mine = RepRange(text)
            #expect(mine?.min == web?.min && mine?.max == web?.max, "\(text)")
        }
    }

    @Test func exerciseDefinitions() throws {
        struct Definition: Decodable {
            let unit: MeasureUnit, targetSeconds: Int?, restTimer: Int?, weightBasis: String, perSide: Bool
        }
        let catalog = ExerciseCatalog.shared
        var cases = catalog.library + catalog.archived + TrainingPlan.phases.flatMap(\.days).flatMap(\.exercises)
        for name in ["Plank", "side plank", "Wall Sit", "Dead Hang", "Farmer’s Walk", "Farmer's Walk (Dumbbells)", "Rowing Intervals",
                     "Rowing Steady State", "WalkingPad Warm-up", "Concentration Curls", "Kniebeuge je Seite", "Unbekannt"] {
            for reps in [nil, "", "30", "20–30 s", "45 s", "3 Min", "10-15 Min", "20–30 s je Seite", "8–12"] {
                for unit in [nil, MeasureUnit.reps, .seconds] {
                    cases.append(ExerciseTemplate(name: name, reps: reps, restSeconds: 90, unit: unit, targetSeconds: unit == nil ? nil : 25))
                }
            }
        }
        for template in cases {
            let web: Definition = try call("definition", template.name, template)
            let mine = ExerciseDefinition(template)
            #expect(mine.unit == web.unit && mine.targetSeconds == web.targetSeconds && mine.restSeconds == web.restTimer
                && mine.weightBasis.rawValue == web.weightBasis && mine.perSide == web.perSide, "\(template)")
        }
    }

    @Test func dumbbellStepsAndBlockedDefaults() throws {
        #expect(Set(try JSONDecoder().decode([String].self, from: Data(js.evaluateScript("JSON.stringify(AlexFitCore.DEFAULT_BLOCKED)").toString().utf8))) == Safety.defaultBlocked)
        #expect(try JSONDecoder().decode([Double].self, from: Data(js.evaluateScript("JSON.stringify(AlexFitCore.DEFAULT_DUMBBELL_WEIGHTS)").toString().utf8)) == DumbbellSteps.standard.weights)
        struct State: Codable { struct Profile: Codable { let dumbbellWeights: [Double] }; let profile: Profile }
        for list in [[], [24, 2.5, 2.5, 0, -4, 100, 100.5], [10, 9, 8]] as [[Double]] {
            let web: State = try call("normalizeState", State(profile: .init(dumbbellWeights: list)))
            #expect(DumbbellSteps(list).weights == web.profile.dumbbellWeights)
        }
    }

    @Test func progression() throws {
        struct Input: Encodable {
            let name: String, history: [WorkoutRecord], definition: ExerciseTemplate, weights: [Double], blocked: Bool, pain: Bool
        }
        var random = SeededRandom(state: 2026), reasons: [String: Int] = [:], increases = 0
        for i in 0..<3000 {
            let name = random.chance(0.97) ? "Dumbbell Bench Press" : "Side Plank"
            let template = ExerciseTemplate(name: name, sets: random.pick([nil, 0, 2, 3, 3]), reps: random.pick(["8–12", "8–12", "8–12", "10–15 je Seite", "10", nil]),
                                            bodyweight: random.chance(0.03) ? true : nil)
            let base = random.pick([16, 20.5, 20.5, 22.5, 22.5, 24, 30, 0]), clean = random.chance(0.6)
            let history = (0..<random.pick([1, 2, 2, 3, 4])).map { n in
                let sets = random.pick([2, 3, 3, 4]), target = random.pick([nil, nil, "8–10", "8–12"])
                return WorkoutRecord(
                    date: day("2026-12-20") + random.pick([n, n, 0, -n]), dayID: "d1", status: random.pick([nil, .completed, .completed, .partial]),
                    exercises: random.chance(0.06) ? [] : [ExerciseRecord(name: name, plannedSets: random.pick([nil, 0, 2, 3]), targetReps: target, sets: (0..<sets).map { _ in
                        SetRecord(weight: clean || random.chance(0.8) ? base : random.pick([nil, 18, 24]),
                                  reps: clean || random.chance(0.7) ? 15 : random.pick([0, 7, 10, 12]),
                                  rpe: random.chance(clean ? 0.95 : 0.7) ? random.pick([7, 8, 8]) : random.pick([nil, 8.5, 9]))
                    })])
            }
            let steps = random.chance(0.8) ? DumbbellSteps.standard : DumbbellSteps([10, 22, 24, 26])
            let blocked = random.chance(0.03), pain = random.chance(0.03)
            let web: WebAdvice = try call("progression", Input(name: name, history: history, definition: template, weights: steps.weights, blocked: blocked, pain: pain))
            web.expectSame(Progression.advice(for: ExerciseDefinition(template), history: history, steps: steps, isBlocked: blocked, hasPain: pain), "Fall \(i)")
            reasons[web.reason, default: 0] += 1
            if web.action == "increase" { increases += 1 }
        }
        #expect(reasons.count == 10 && increases > 50, "Jede Begründung muss vorkommen: \(reasons)")
    }

    @Test func weightTrendAndCheckIn() throws {
        struct Trend: Decodable { let current: Double?, previous: Double?, currentCount: Int, previousCount: Int, ready: Bool, change: Double? }
        struct Check: Encodable { let date: Day }
        struct State: Encodable { let checkins: [Check] }
        struct Due: Decodable { let due: Bool }
        var random = SeededRandom(state: 5)
        for i in 0..<600 {
            let end = day(random.pick(["2027-01-05", "2027-03-29", "2026-10-26", "2028-03-04"]))
            let entries = (0..<Int.random(in: 0...16, using: &random)).map { _ in
                WeightEntry(date: end + Int.random(in: -17...2, using: &random),
                            kg: random.chance(0.05) ? random.pick([29.9, 30, 300, 300.1]) : Double(Int.random(in: 700...900, using: &random)) / 10)
            }
            let web: Trend = try call("weightTrend", entries, end), mine = WeightTrend(entries, until: end)
            #expect(mine.current == web.current && mine.previous == web.previous && mine.change == web.change, "Fall \(i)")
            #expect(mine.currentCount == web.currentCount && mine.previousCount == web.previousCount && mine.isReady == web.ready, "Fall \(i)")
            let checks = (0..<Int.random(in: 0...2, using: &random)).map { _ in end + random.pick([-30, -15, -14, -13, 0]) }
            let due: Due = try call("checkin", State(checkins: checks.map(Check.init)), entries, end)
            #expect(ProgressCheck.isDue(lastChecks: checks, today: end) == due.due, "Fall \(i)")
        }
    }

    @Test func safetyMessages() throws {
        for (score, neurological) in [(0.0, false), (3, false), (0, true), (8, true)] {
            let report = PainReport(date: day("2026-12-29"), score: score, neurological: neurological)
            #expect(Safety.message(for: report) == (try call("safetyMessage", report) as String))
        }
        #expect(Safety.message(for: nil) == js.evaluateScript("AlexFitCore.safetyMessage()")?.toString())
    }
}
#endif
