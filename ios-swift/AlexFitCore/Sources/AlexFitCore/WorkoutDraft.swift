/// Ein Satz im laufenden Training.
public struct DraftSet: Hashable, Codable, Sendable {
    public var weight: Double?
    /// Wiederholungen oder Sekunden, je nach Übung.
    public var amount: Int?
    public var rpe: Double?
    public var isDone: Bool
    public init(weight: Double? = nil, amount: Int? = nil, rpe: Double? = nil, isDone: Bool = false) {
        self.weight = weight; self.amount = amount; self.rpe = rpe; self.isDone = isDone
    }
    var hasValues: Bool { isDone || weight != nil || amount != nil || rpe != nil }
}

public struct DraftExercise: Hashable, Codable, Sendable {
    public var definition: ExerciseDefinition
    public var isAdded: Bool
    public var sets: [DraftSet]
    public init(definition: ExerciseDefinition, isAdded: Bool = false, sets: [DraftSet]) {
        self.definition = definition; self.isAdded = isAdded; self.sets = sets
    }
}

/// Position eines Satzes im Training.
public struct SetPosition: Hashable, Codable, Sendable {
    public var exercise: Int
    public var set: Int
    public init(exercise: Int, set: Int) { self.exercise = exercise; self.set = set }
}

public enum DraftError: String, Error, Sendable {
    case onHold = "Training wegen gemeldeter neurologischer Symptome pausiert."
    case blocked = "Diese Übung ist gesperrt."
    case incomplete = "Zuerst gültige Wiederholungen / Sekunden und Last erfassen."
    case nothingToCopy = "Zuerst einen Satz abschliessen; danach muss ein offener Satz folgen."
    case lastSet = "Mindestens ein Satz bleibt."
    case lastExercise = "Mindestens eine Übung bleibt. Du kannst das Training verwerfen."
    case unknown = "Dieser Satz ist nicht vorhanden."
}

/// Das laufende Krafttraining mit allen Regeln der Web-App, ohne Uhr und ohne Speicher.
public struct WorkoutDraft: Hashable, Codable, Sendable {
    /// Was die Regeln ausser dem Training selbst brauchen.
    public struct Context: Sendable {
        public var phase: PhaseID
        public var history: [WorkoutRecord]
        public var blocked: Set<String>
        public var isOnHold: Bool
        public var catalog: ExerciseCatalog
        public init(
            phase: PhaseID, history: [WorkoutRecord] = [], blocked: Set<String> = [], isOnHold: Bool = false,
            catalog: ExerciseCatalog = .shared
        ) {
            self.phase = phase; self.history = history; self.blocked = blocked
            self.isOnHold = isOnHold; self.catalog = catalog
        }
    }

    public var dayID: String
    public var name: String
    public var phase: PhaseID
    public var exercises: [DraftExercise]
    /// Datum der Einheit, aus der Gewicht und Wiederholungen stammen.
    public var prefilledFrom: Day?

    /// Stellt ein gespeichertes Training wieder her.
    public init(dayID: String, name: String, phase: PhaseID, exercises: [DraftExercise], prefilledFrom: Day? = nil) {
        self.dayID = dayID; self.name = name; self.phase = phase
        self.exercises = exercises; self.prefilledFrom = prefilledFrom
    }

    /// Startet einen Trainingstag. Vorbelegt wird nur aus der letzten gleichen Einheit des laufenden Zyklus.
    /// - Parameter exercises: eigener Standardplan, sonst gilt der Plan der Phase.
    public init(
        day: PlanDay, exercises custom: [ExerciseTemplate]? = nil, cycleStart: Day, today: Day, context: Context
    ) throws(DraftError) {
        if context.isOnHold { throw .onHold }
        dayID = day.id
        name = day.name
        phase = context.phase
        let prior = context.history.filter {
            $0.dayID == day.id && $0.name == day.name && $0.date >= cycleStart && $0.date <= today
        }.sortedByDate().last
        prefilledFrom = prior?.date
        exercises = (custom ?? day.exercises).map { template in
            let definition = ExerciseDefinition(template)
            let saved = prior?.exercise(definition.name)
            let count = template.sets.flatMap { $0 == 0 ? nil : $0 } ?? 3
            return DraftExercise(definition: definition, sets: (0..<count).map { index in
                guard let saved, saved.sets.indices.contains(index), saved.unit == nil || saved.unit == definition.unit else {
                    return DraftSet(weight: definition.bodyweight ? nil : definition.startKg)
                }
                let old = saved.sets[index]
                return DraftSet(
                    weight: definition.bodyweight ? nil : old.weight.positive, amount: (old.seconds ?? old.reps).positive)
            })
        }
    }

    // MARK: Sätze

    private func validate(_ position: SetPosition) throws(DraftError) {
        guard exercises.indices.contains(position.exercise),
              exercises[position.exercise].sets.indices.contains(position.set) else { throw .unknown }
    }

    private func validate(exercise index: Int) throws(DraftError) {
        guard exercises.indices.contains(index) else { throw .unknown }
    }

    /// Der nächste offene Satz einer freigegebenen Übung.
    public func nextOpenSet(blocked: Set<String>) -> SetPosition? {
        for (index, exercise) in exercises.enumerated() where !blocked.contains(exercise.definition.name) {
            if let set = exercise.sets.firstIndex(where: { !$0.isDone }) { return SetPosition(exercise: index, set: set) }
        }
        return nil
    }

    /// Schliesst einen Satz ab oder öffnet ihn wieder. Liefert `true`, wenn er jetzt erledigt ist.
    @discardableResult
    public mutating func toggleSet(_ position: SetPosition, context: Context) throws(DraftError) -> Bool {
        try validate(position)
        let exercise = exercises[position.exercise], set = exercise.sets[position.set]
        if context.isOnHold { throw .onHold }
        if context.blocked.contains(exercise.definition.name) { throw .blocked }
        if !set.isDone, (set.amount ?? 0) <= 0 || (!exercise.definition.bodyweight && (set.weight ?? 0) <= 0) {
            throw .incomplete
        }
        exercises[position.exercise].sets[position.set].isDone.toggle()
        guard !set.isDone else { return false }
        // Der nächste offene Satz derselben Übung übernimmt fehlende Werte. RPE bleibt leer.
        if let next = nextOpenSet(blocked: context.blocked), next.exercise == position.exercise, next.set > position.set {
            var following = exercises[next.exercise].sets[next.set]
            following.weight = following.weight.positive ?? set.weight
            following.amount = following.amount.positive ?? set.amount
            exercises[next.exercise].sets[next.set] = following
        }
        return true
    }

    public mutating func addSet(to index: Int, context: Context) throws(DraftError) {
        try validate(exercise: index)
        let exercise = exercises[index]
        if context.blocked.contains(exercise.definition.name) { throw .blocked }
        let fresh = Self.freshSet(exercise.definition.name, index: exercise.sets.count, context: context)
        exercises[index].sets.append(DraftSet(
            weight: exercise.sets.last?.weight ?? fresh.weight, amount: exercise.sets.last?.amount ?? fresh.amount))
    }

    /// Ob vor dem Entfernen des letzten Satzes nachgefragt werden soll.
    public func removingLastSetNeedsConfirmation(in index: Int) -> Bool {
        exercises.indices.contains(index) && exercises[index].sets.last?.hasValues == true
    }

    public mutating func removeLastSet(from index: Int) throws(DraftError) {
        try validate(exercise: index)
        guard exercises[index].sets.count > 1 else { throw .lastSet }
        exercises[index].sets.removeLast()
    }

    /// Überträgt den letzten erledigten Satz in den nächsten offenen. RPE bleibt leer.
    public mutating func copyLastSet(in index: Int, context: Context) throws(DraftError) {
        try validate(exercise: index)
        if context.blocked.contains(exercises[index].definition.name) { throw .blocked }
        let sets = exercises[index].sets
        guard let source = sets.lastIndex(where: \.isDone),
              let target = sets.indices.first(where: { $0 > source && !sets[$0].isDone }) else { throw .nothingToCopy }
        exercises[index].sets[target] = DraftSet(weight: sets[source].weight, amount: sets[source].amount)
    }

    // MARK: Übungen

    /// Ob beim Tauschen erledigte Sätze verloren gehen.
    public func swappingNeedsConfirmation(at index: Int) -> Bool {
        exercises.indices.contains(index) && exercises[index].sets.contains(where: \.isDone)
    }

    public mutating func swapExercise(at index: Int, to name: String, context: Context) throws(DraftError) {
        try validate(exercise: index)
        if context.blocked.contains(name) { throw .blocked }
        let old = exercises[index]
        exercises[index] = DraftExercise(
            definition: context.catalog.definition(name, in: context.phase), isAdded: old.isAdded,
            sets: old.sets.indices.map { Self.freshSet(name, index: $0, context: context) })
    }

    public mutating func addExercise(_ template: ExerciseTemplate, context: Context) throws(DraftError) {
        if context.blocked.contains(template.name) { throw .blocked }
        let definition = ExerciseDefinition(template)
        exercises.append(DraftExercise(definition: definition, isAdded: true, sets: (0..<(definition.sets ?? 3)).map {
            Self.freshSet(definition.name, index: $0, context: context)
        }))
    }

    /// Werte aus der jüngsten Einheit, in der es diesen Satz gab.
    static func freshSet(_ name: String, index: Int, context: Context) -> DraftSet {
        guard let old = previousSet(name, index: index, history: context.history) else { return DraftSet() }
        let bodyweight = context.catalog.definition(name, in: context.phase).bodyweight
        return DraftSet(weight: bodyweight ? nil : old.weight.positive, amount: old.reps.positive)
    }

    /// Referenz «Letztes Mal» für einen Satz.
    public static func previousSet(_ name: String, index: Int, history: [WorkoutRecord]) -> SetRecord? {
        history.reversed().lazy.compactMap { $0.exercise(name) }.first { $0.sets.indices.contains(index) }?.sets[index]
    }

    /// Nächster Wert der Plus- und Minus-Tasten. `nil`, wenn es keinen gibt.
    public func steppedWeight(at position: SetPosition, up: Bool, steps: DumbbellSteps) -> Double? {
        let current = exercises[position.exercise].sets[position.set].weight ?? 0
        return up ? steps.next(after: current) : steps.previous(before: current)
    }

    /// Ein leeres Feld übernimmt beim ersten Tippen auf Plus das Planziel.
    public func steppedAmount(at position: SetPosition, up: Bool) -> Int? {
        let exercise = exercises[position.exercise]
        guard let current = exercise.sets[position.set].amount.positive else {
            guard up else { return nil }
            if exercise.definition.unit == .seconds { return exercise.definition.targetSeconds ?? 30 }
            return RepRange(exercise.definition.reps).map(\.min).positive ?? 1
        }
        let next = current + (up ? 1 : -1)
        return next > 0 ? next : nil
    }

    // MARK: Abschluss

    public struct Completion: Hashable, Sendable {
        public let done: Int
        public let total: Int
        /// Abgehakte Sätze mit fehlenden Werten.
        public let invalid: Int
        public var isComplete: Bool { total > 0 && done == total }
        public var canSave: Bool { done > 0 && invalid == 0 }
    }

    public var completion: Completion {
        var done = 0, total = 0, invalid = 0
        for exercise in exercises {
            total += exercise.sets.count
            for set in exercise.sets where set.isDone {
                if Performance.isValid(weight: set.weight ?? 0, reps: set.amount ?? 0,
                                       bodyweight: exercise.definition.bodyweight, unit: exercise.definition.unit) {
                    done += 1
                } else {
                    invalid += 1
                }
            }
        }
        return Completion(done: done, total: total, invalid: invalid)
    }

    /// Erledigte Sätze samt neuen Bestwerten. Offene Sätze werden nicht übernommen.
    public func records(context: Context) -> [ExerciseRecord] {
        exercises.compactMap { exercise in
            let definition = exercise.definition, bodyweight = definition.bodyweight
            func eligible(_ basis: WeightBasis?, _ target: String?, _ weight: Double, _ reps: Int, _ unit: MeasureUnit) -> Bool {
                Performance.isEligible(name: definition.name, basis: basis, bodyweight: bodyweight, unit: unit,
                                       target: target ?? context.catalog.definition(definition.name, in: context.phase).reps,
                                       weight: weight, reps: reps)
            }
            var best: (weight: Double, reps: Int)?
            for prior in context.history.flatMap(\.exercises) where prior.name == definition.name {
                let base = context.catalog.definition(prior.name, in: context.phase)
                guard (prior.unit ?? base.unit) == .reps, (prior.bodyweight ?? base.bodyweight) == bodyweight else { continue }
                for set in prior.sets {
                    let value = (weight: set.weight ?? 0, reps: set.reps ?? 0)
                    guard eligible(prior.weightBasis, prior.targetReps ?? definition.reps, value.weight, value.reps, .reps)
                    else { continue }
                    if best.map({ Performance.compare(value, $0, bodyweight: bodyweight) > 0.01 }) ?? true { best = value }
                }
            }
            let sets = exercise.sets.filter(\.isDone).map { set in
                let value = (weight: bodyweight ? 0 : set.weight ?? 0, reps: set.amount ?? 0)
                let counts = eligible(definition.weightBasis, definition.reps, value.weight, value.reps, definition.unit)
                let isRecord = counts && best.map { Performance.compare(value, $0, bodyweight: bodyweight) > 0.01 } == true
                if counts, best == nil || isRecord { best = value }
                return SetRecord(weight: value.weight, reps: value.reps,
                                 seconds: definition.unit == .seconds ? value.reps : nil, rpe: set.rpe, isRecord: isRecord)
            }
            guard !sets.isEmpty else { return nil }
            return ExerciseRecord(
                name: definition.name, plannedSets: exercise.sets.count, targetReps: definition.reps, unit: definition.unit,
                bodyweight: bodyweight, muscle: definition.muscle, weightBasis: definition.weightBasis, sets: sets)
        }
    }
}

extension Optional where Wrapped: Numeric & Comparable {
    /// Behandelt 0 und negative Werte wie «nicht erfasst».
    var positive: Wrapped? { flatMap { $0 > 0 ? $0 : nil } }
}
