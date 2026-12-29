import AlexFitCore
import Foundation
import HealthKit

/// Wofür AlexFit Apple Health nutzt. Jede Funktion fragt ihre Erlaubnis erst beim Einschalten.
enum HealthFeature: String, Codable, CaseIterable, Sendable {
    /// Trainings und Gewicht sichern.
    case workouts, body
    /// Tageswerte unter «Heute» und Puls zu Trainings zeigen.
    case daily, pulse
    /// Werte anderer Apps übernehmen, immer von Hand.
    case importWeights, importWorkouts
}

/// Ein Training einer anderen App, das sich mit einem eigenen überschneidet.
struct HealthOverlap: Codable, Hashable, Sendable {
    let name: String
    let source: String
    let start: Date
    let end: Date
}

/// Werte eines Tages. Fehlt einer, gibt es keine lesbaren Daten; mehr verrät Apple nicht.
struct HealthDay: Hashable, Sendable {
    var sleepSeconds: Double?
    var restingHeartRate: Double?
    var steps: Double?
    var activeEnergy: Double?
}

struct HeartRate: Hashable, Sendable {
    let average: Double
    let maximum: Double
}

/// Zugang zu Apple Health. In Tests steht dafür ein Ersatz bereit.
protocol HealthGateway: Sendable {
    var isAvailable: Bool { get }
    /// Nennt immer alle bisher genutzten Funktionen: Fragt man später nur nach dem Lesen eines Werts,
    /// verwirft Apple Health die schon erteilte Schreiberlaubnis dafür. Angezeigt wird nur, was neu ist.
    func requestAccess(for features: Set<HealthFeature>) async throws
    func mayWrite(_ content: HealthItem.Content) -> Bool
    func overlaps(with item: HealthItem) async throws -> [HealthOverlap]
    /// Legt den Eintrag an oder ersetzt die frühere Fassung.
    func save(_ item: HealthItem, version: Int) async throws
    /// Löscht nur Einträge, die AlexFit unter dieser Kennung angelegt hat.
    func delete(id: String) async throws
    func day(_ day: DateInterval, night: DateInterval) async throws -> HealthDay
    func heartRate(from start: Date, to end: Date) async throws -> HeartRate?
    func weights(since: Date) async throws -> [ForeignWeight]
    func workouts(since: Date) async throws -> [ForeignWorkout]
}

struct HealthKitGateway: HealthGateway {
    /// Apple empfiehlt einen einzigen Zugang für die ganze App.
    static let store = HKHealthStore()
    private var store: HKHealthStore { Self.store }
    private static let distances: [CardioType: HKQuantityType] = [
        .walking: HKQuantityType(.distanceWalkingRunning), .jogging: HKQuantityType(.distanceWalkingRunning),
        .cycling: HKQuantityType(.distanceCycling), .rowing: HKQuantityType(.distanceRowing),
    ]
    private static let bpm = HKUnit.count().unitDivided(by: .minute())

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    func requestAccess(for features: Set<HealthFeature>) async throws {
        let types = features.map(Self.types)
        try await store.requestAuthorization(toShare: types.reduce(into: []) { $0.formUnion($1.write) }, read: types.reduce(into: []) { $0.formUnion($1.read) })
    }

    private static func types(for feature: HealthFeature) -> (write: Set<HKSampleType>, read: Set<HKObjectType>) {
        let distances = Set(Self.distances.values.map { $0 as HKSampleType })
        let weight = HKQuantityType(.bodyMass), fat = HKQuantityType(.bodyFatPercentage), pulse = HKQuantityType(.heartRate)
        return switch feature {
        // Trainings werden auch gelesen, um Überschneidungen mit anderen Apps zu erkennen.
        case .workouts: (distances.union([.workoutType()]), [.workoutType()])
        case .body: ([weight, fat], [])
        case .daily: ([], [HKCategoryType(.sleepAnalysis), HKQuantityType(.restingHeartRate), HKQuantityType(.stepCount), HKQuantityType(.activeEnergyBurned)])
        case .pulse: ([], [pulse])
        case .importWeights: ([], [weight, fat])
        case .importWorkouts: ([], Set(distances.map { $0 as HKObjectType }).union([.workoutType(), pulse]))
        }
    }

    func mayWrite(_ content: HealthItem.Content) -> Bool { store.authorizationStatus(for: Self.type(of: content)) == .sharingAuthorized }

    private static func type(of content: HealthItem.Content) -> HKSampleType {
        switch content {
        case .strength, .cardio: .workoutType()
        case .weight: HKQuantityType(.bodyMass)
        case .bodyFat: HKQuantityType(.bodyFatPercentage)
        }
    }

    // MARK: Schreiben

    func overlaps(with item: HealthItem) async throws -> [HealthOverlap] {
        let time = HKQuery.predicateForSamples(withStart: item.start, end: item.end)
        return try await workouts(matching: time).filter { $0.startDate < item.end && $0.endDate > item.start }
            .map { HealthOverlap(name: Self.name($0.workoutActivityType), source: $0.sourceRevision.source.name, start: $0.startDate, end: $0.endDate) }
    }

    func save(_ item: HealthItem, version: Int) async throws {
        let old = try await own(id: item.id)
        func metadata(_ id: String) -> [String: Any] { [HKMetadataKeySyncIdentifier: id, HKMetadataKeySyncVersion: version, Self.entryKey: item.id] }
        func quantity(_ type: HKQuantityTypeIdentifier, _ value: Double, _ unit: HKUnit) -> HKQuantitySample {
            var data = metadata(item.id)
            data[HKMetadataKeyWasUserEntered] = true
            return HKQuantitySample(type: HKQuantityType(type), quantity: HKQuantity(unit: unit, doubleValue: value), start: item.start, end: item.end, metadata: data)
        }
        switch item.content {
        case .weight(let kg): try await store.save(quantity(.bodyMass, kg, .gramUnit(with: .kilo)))
        case .bodyFat(let percent): try await store.save(quantity(.bodyFatPercentage, percent / 100, .percent()))
        case .strength, .cardio:
            let configuration = HKWorkoutConfiguration()
            var data = metadata(item.id), distance: [HKSample] = []
            switch item.content {
            case .cardio(let type, let meters):
                configuration.activityType = type.health
                if let meters, let kind = Self.distances[type], store.authorizationStatus(for: kind) == .sharingAuthorized {
                    let parts = item.activeParts, seconds = parts.reduce(0) { $0 + $1.duration }
                    distance = parts.enumerated().map { index, part in
                        HKQuantitySample(type: kind, quantity: HKQuantity(unit: .meter(), doubleValue: meters * part.duration / seconds), start: part.start, end: part.end,
                                         metadata: metadata("\(item.id)-distance-\(index)"))
                    }
                }
            case .strength(let name):
                configuration.activityType = .traditionalStrengthTraining
                data[HKMetadataKeyWorkoutBrandName] = name
            default: break
            }
            let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: nil)
            do {
                try await builder.beginCollection(at: item.start)
                let events = item.pauses.flatMap {
                    [HKWorkoutEvent(type: .pause, dateInterval: DateInterval(start: $0.start, duration: 0), metadata: nil),
                     HKWorkoutEvent(type: .resume, dateInterval: DateInterval(start: $0.end, duration: 0), metadata: nil)]
                }
                if !events.isEmpty { try await builder.addWorkoutEvents(events) }
                if !distance.isEmpty { try await builder.addSamples(distance) }
                try await builder.addMetadata(data)
                try await builder.endCollection(at: item.end)
                _ = try await builder.finishWorkout()
            } catch {
                builder.discardWorkout()
                throw error
            }
        }
        // Meist hat Apple die alte Fassung schon ersetzt. Was davon noch da ist, wird hier entfernt.
        let left = Set(old.map(\.uuid))
        if !left.isEmpty { try await delete(own(id: item.id).filter { left.contains($0.uuid) }) }
    }

    func delete(id: String) async throws { try await delete(own(id: id)) }
    private func delete(_ samples: [HKSample]) async throws { if !samples.isEmpty { try await store.delete(samples) } }

    /// Kennung des Eintrags in AlexFit. Ein Training und alle Teile seiner Distanz tragen dieselbe.
    private static let entryKey = "AlexFitEntry"

    /// Einträge dieser App unter einer Kennung, beim Training samt Distanz.
    private func own(id: String) async throws -> [HKSample] {
        let types: [HKSampleType] = id.hasPrefix("weight-") ? [HKQuantityType(.bodyMass)] : id.hasPrefix("bodyfat-") ? [HKQuantityType(.bodyFatPercentage)]
            : [.workoutType()] + Set(Self.distances.values).filter { store.authorizationStatus(for: $0) == .sharingAuthorized }
        let mine = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: .default()),
            HKQuery.predicateForObjects(withMetadataKey: Self.entryKey, allowedValues: [id]),
        ])
        return try await HKSampleQueryDescriptor(predicates: types.map { .sample(type: $0, predicate: mine) }, sortDescriptors: []).result(for: store)
    }

    // MARK: Lesen

    func day(_ day: DateInterval, night: DateInterval) async throws -> HealthDay {
        let asleep = HKCategoryValueSleepAnalysis.predicateForSamples(.equalTo, value: .asleepUnspecified)
        let phases = [HKCategoryValueSleepAnalysis.asleepCore, .asleepDeep, .asleepREM].map { HKCategoryValueSleepAnalysis.predicateForSamples(.equalTo, value: $0) }
        let sleep = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: night.start, end: night.end), NSCompoundPredicate(orPredicateWithSubpredicates: phases + [asleep]),
        ])
        let nights = try await HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: sleep)], sortDescriptors: []).result(for: store)
        let time = HKQuery.predicateForSamples(withStart: day.start, end: day.end, options: .strictStartDate)
        let resting = try await HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.restingHeartRate), predicate: time)],
                                                        sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1).result(for: store).first
        return HealthDay(
            sleepSeconds: nights.isEmpty ? nil : DateInterval.covered(nights.map { DateInterval(start: $0.startDate, end: $0.endDate) }, within: night),
            restingHeartRate: resting?.quantity.doubleValue(for: Self.bpm),
            steps: try await statistics(.stepCount, .cumulativeSum, time)?.sumQuantity()?.doubleValue(for: .count()),
            activeEnergy: try await statistics(.activeEnergyBurned, .cumulativeSum, time)?.sumQuantity()?.doubleValue(for: .kilocalorie()))
    }

    func heartRate(from start: Date, to end: Date) async throws -> HeartRate? {
        let result = try await statistics(.heartRate, [.discreteAverage, .discreteMax], HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate))
        guard let average = result?.averageQuantity(), let maximum = result?.maximumQuantity() else { return nil }
        return HeartRate(average: average.doubleValue(for: Self.bpm), maximum: maximum.doubleValue(for: Self.bpm))
    }

    private func statistics(_ type: HKQuantityTypeIdentifier, _ options: HKStatisticsOptions, _ predicate: NSPredicate) async throws -> HKStatistics? {
        do {
            return try await HKStatisticsQueryDescriptor(predicate: .quantitySample(type: HKQuantityType(type), predicate: predicate), options: options).result(for: store)
        } catch let error as HKError where error.code == .errorNoData {
            return nil
        }
    }

    func weights(since: Date) async throws -> [ForeignWeight] {
        let foreign = foreign(HKQuery.predicateForSamples(withStart: since, end: nil))
        func samples(_ type: HKQuantityTypeIdentifier) async throws -> [HKQuantitySample] {
            try await HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(type), predicate: foreign)], sortDescriptors: [SortDescriptor(\.startDate)]).result(for: store)
        }
        let fats = try await samples(.bodyFatPercentage)
        return try await samples(.bodyMass).map { weight in
            // Nur ein Körperfettwert derselben Messung zählt dazu.
            let fat = fats.first { $0.sourceRevision.source == weight.sourceRevision.source && abs($0.startDate.timeIntervalSince(weight.startDate)) <= 300 }
            return ForeignWeight(date: weight.startDate, kg: weight.quantity.doubleValue(for: .gramUnit(with: .kilo)),
                                 bodyFat: fat.map { $0.quantity.doubleValue(for: .percent()) * 100 }, source: weight.sourceRevision.source.name)
        }
    }

    func workouts(since: Date) async throws -> [ForeignWorkout] {
        try await workouts(matching: HKQuery.predicateForSamples(withStart: since, end: nil)).compactMap { workout in
            guard let type = CardioType.allCases.first(where: { $0.health == workout.workoutActivityType }) else { return nil }
            return ForeignWorkout(id: workout.uuid.uuidString, type: type, start: workout.startDate, seconds: workout.duration,
                                  meters: Self.distances[type].flatMap { workout.statistics(for: $0)?.sumQuantity()?.doubleValue(for: .meter()) },
                                  heartRate: workout.statistics(for: HKQuantityType(.heartRate))?.averageQuantity()?.doubleValue(for: Self.bpm),
                                  source: workout.sourceRevision.source.name)
        }
    }

    private func workouts(matching predicate: NSPredicate) async throws -> [HKWorkout] {
        try await HKSampleQueryDescriptor(predicates: [.workout(foreign(predicate))], sortDescriptors: [SortDescriptor(\.startDate)]).result(for: store)
    }
    /// Alles, was nicht von AlexFit stammt.
    private func foreign(_ predicate: NSPredicate) -> NSPredicate {
        NSCompoundPredicate(andPredicateWithSubpredicates: [predicate, NSCompoundPredicate(notPredicateWithSubpredicate: HKQuery.predicateForObjects(from: .default()))])
    }

    private static func name(_ type: HKWorkoutActivityType) -> String {
        if type == .traditionalStrengthTraining || type == .functionalStrengthTraining { return "Krafttraining" }
        return CardioType.allCases.first { $0.health == type }?.title ?? "Training"
    }
}

extension DateInterval {
    /// Zeit, die mindestens ein Abschnitt abdeckt. Uhr und iPhone melden denselben Schlaf oft doppelt.
    static func covered(_ intervals: [DateInterval], within limit: DateInterval) -> Double {
        var total = 0.0, end = limit.start
        for part in intervals.compactMap({ $0.intersection(with: limit) }).sorted() where part.end > end {
            total += part.end.timeIntervalSince(max(end, part.start))
            end = part.end
        }
        return total
    }
}

extension CardioType {
    var health: HKWorkoutActivityType {
        switch self {
        case .walking: .walking
        case .jogging: .running
        case .cycling: .cycling
        case .rowing: .rowing
        case .hiit: .highIntensityIntervalTraining
        }
    }
}
