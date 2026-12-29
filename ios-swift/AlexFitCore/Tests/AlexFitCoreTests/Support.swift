import Foundation
import Testing
@testable import AlexFitCore

/// Fester Zufall: jeder Testlauf prüft dieselben Fälle.
struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func chance(_ p: Double) -> Bool { Double.random(in: 0..<1, using: &self) < p }
    mutating func pick<T>(_ list: [T]) -> T { list.randomElement(using: &self)! }
}

func day(_ iso: String) -> Day { Day(iso)! }

/// Ergebnisse der echten Web-App, erzeugt mit `ios-swift/Tools/generate-fixtures.cjs`.
struct WebRules: Decodable {
    static let shared: WebRules = {
        let url = Bundle.module.url(forResource: "web-rules", withExtension: "json")!
        return try! JSONDecoder().decode(WebRules.self, from: Data(contentsOf: url))
    }()

    struct Shift: Decodable {
        struct Result: Decodable { let count: Int?; let error: String? }
        let today: Day, phase: PhaseID, history: [WorkoutRecord], weekPlans: [PlannedSession]
        let from: Day, to: Day, all: Bool, result: Result, after: [PlannedSession], changes: [ScheduleChange]
    }
    struct Consistent: Decodable {
        struct DayState: Decodable { let date: Day, type: String, canSkip: Bool, left: Int }
        struct Workout: Decodable { let date: Day, dayId: String, status: WorkoutRecord.Status? }
        let today: Day, phase: PhaseID, history: [Workout], cardio: [CardioRecord], weekPlans: [PlannedSession]
        let skips: [String: [Day]], paused: Bool, frozen: Int, weekGoal: Int, streak: Int, week: String, days: [DayState]
    }
    struct Records: Decodable {
        struct Record: Decodable { let name: String, weight: Double, reps: Int, isBW: Bool }
        struct Advice: Decodable { let name: String, result: WebAdvice }
        let today: Day, phase: PhaseID, history: [WorkoutRecord], records: [Record], top: [String], progression: [Advice]
    }
    struct Draft: Decodable, Equatable {
        struct Values: Decodable, Equatable { let weight: Double?, reps: Int?, done: Bool, rpe: Double? }
        let name: String, unit: MeasureUnit, bw: Bool, reps: String?, restTimer: Int?, weightBasis: String
        let perSide: Bool, targetSeconds: Int?, added: Bool, sets: [Values]
    }
    struct Workout: Decodable {
        struct Step: Decodable {
            let op: String, ei: Int, si: Int, weight: Double?, reps: Int?, rpe: Double?, name: String?
            let count: Int, after: Draft
        }
        struct Completion: Decodable { let done: Int, total: Int, invalid: Int, completed: Bool }
        let today: Day, phase: PhaseID, dayId: String, history: [WorkoutRecord], cycleStart: Day, blocked: [String]
        let prefillDate: Day?, started: [Draft], steps: [Step], completion: Completion
        let exercises: [ExerciseRecord], volume: Double
    }
    struct Pain: Decodable { let today: Day, painLog: [PainReport], hold: Bool, pain: [Bool] }
    struct Review: Decodable {
        struct Gain: Decodable { let name: String, before: Double, after: Double }
        let today: Day, history: [WorkoutRecord], cardio: [CardioRecord], changes: [ScheduleChange]
        let workouts: Int, minutes: Double, cardioCount: Int, moved: Int, gains: [Gain]
    }
    struct Cardio: Decodable {
        struct Options: Decodable { let type: CardioType, mode: CardioSession.Mode, workSeconds: Int, restSeconds: Int, rounds: Int }
        struct State: Decodable, Equatable {
            let mode: CardioSession.Mode, status: CardioSession.Status, phase: CardioSession.Phase
            let round: Int, rounds: Int, elapsedMs: Int, remainingMs: Int, completedRounds: Int, skippedPhases: Int, complete: Bool
        }
        struct Step: Decodable { let op: String, at: Int, state: State }
        let options: Options, steps: [Step]
    }
    struct Stepper: Decodable { let field: String, value: Double?, direction: Int, result: Double? }
    struct Phase: Decodable { let today: Day, phase: PhaseID, programEnd: Day, next: PhaseID? }
    struct Sick: Decodable { let today: Day, start: Day, existing: [Day], programEnd: Day, sickDays: [Day], newEnd: Day }
    struct Recovery: Decodable { let sleep: Int, energy: Int, stress: Int, score: Double }
    struct Maximum: Decodable { let weight: Double, reps: Int, value: Double }

    let hashes: [String: String]
    let shift: [Shift], consistency: [Consistent], records: [Records], workouts: [Workout], safety: [Pain]
    let review: [Review], cardio: [Cardio], steppers: [Stepper], phases: [Phase], sick: [Sick]
    let recovery: [Recovery], oneRepMax: [Maximum]
}

struct WebAdvice: Decodable {
    let action: String, currentW: Double?, suggestedW: Double?, reason: String
    func expectSame(_ mine: ProgressionAdvice, _ context: String) {
        #expect(mine.action.rawValue == action && mine.reason == reason && mine.currentKg == currentW
            && mine.suggestedKg == suggestedW, "\(context): \(mine) statt \(self)")
    }
}
