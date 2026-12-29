import AlexFitCore
import SwiftUI

struct CurrentSetView: View {
    let model: WorkoutModel
    let workout: ActiveWorkout
    let position: SetPosition
    @Binding var sheet: WorkoutSheet?
    @Environment(\.openURL) private var openURL

    private var exercise: DraftExercise { workout.draft.exercises[position.exercise] }
    private var definition: ExerciseDefinition { exercise.definition }
    private var set: DraftSet { exercise.sets[position.set] }
    private var data: AppData { model.store.data }
    private var catalog: ExerciseCatalog { .shared }

    var body: some View {
        header
        reference
        AdaptiveStack(spacing: 12) {
            if !definition.bodyweight { Card { weight } }
            Card { amount }
        }
        if definition.unit == .seconds, !set.isDone {
            Button { model.startHold(position) } label: {
                Label("\(set.amount ?? definition.targetSeconds ?? 30) s starten", systemImage: "timer").frame(maxWidth: .infinity, minHeight: 40)
            }
            .buttonStyle(.bordered).buttonBorderShape(.roundedRectangle(radius: 14)).disabled(model.hold != nil || model.rest != nil)
        }
        Card { rpe }
        if let note = definition.note {
            Text(note.swiss).font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
        }
        upNext
    }

    // MARK: Kopf

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Satz \(position.set + 1) von \(exercise.sets.count)").caps().foregroundStyle(.tint)
            HStack(alignment: .top) {
                Text(catalog.title(definition.name)).font(.display(.largeTitle)).accessibilityAddTraits(.isHeader)
                Spacer()
                if catalog.muscles[definition.name] != nil {
                    Button("Muskelgruppen", systemImage: "figure.arms.open") { sheet = .muscles(definition.name) }.accessibilityLabel("Muskelgruppen")
                }
                if let url = catalog.videoURL(for: definition.name) {
                    Button("Technikvideo auf YouTube", systemImage: "play.rectangle") { openURL(url) }.accessibilityLabel("Technikvideo auf YouTube")
                }
            }
            .labelStyle(RoundIconStyle()).buttonStyle(.bordered).buttonBorderShape(.roundedRectangle(radius: 14))
            FlowLayout {
                Chip("Ziel \(target)")
                Chip("Pause \(Duration.seconds(definition.restSeconds ?? data.meta["defaultRestTime"]?.integer ?? TrainingPlan.defaultRestSeconds).formatted(.time(pattern: .minuteSecond)))", symbol: "timer", isAccent: true)
                ForEach((catalog.muscles[definition.name]?.primary ?? []).compactMap { catalog.muscleLabels[$0] }, id: \.self) { Chip($0.swiss) }
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 8) {
                ForEach(exercise.sets.indices, id: \.self) { index in
                    let isDone = exercise.sets[index].isDone, isCurrent = index == position.set
                    Button { model.select(SetPosition(exercise: position.exercise, set: index)) } label: {
                        HStack(spacing: 5) {
                            if isDone { Image(systemName: "checkmark") }
                            Text(exercise.sets.count > 4 || isDone ? "\(index + 1)" : "\(index + 1) · \(isCurrent ? "jetzt" : "offen")")
                        }
                        .accessibilityHidden(true)
                        .font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(isDone ? AnyShapeStyle(Color.done) : isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(isCurrent ? AnyShapeStyle(.tint.opacity(0.12)) : AnyShapeStyle(Color.card), in: .rect(cornerRadius: 14))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14).strokeBorder(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.line), style: StrokeStyle(lineWidth: isCurrent ? 2 : 1, dash: isCurrent && !isDone ? [5, 3] : []))
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Satz \(index + 1)\(isDone ? ", erledigt" : "")")
                    .accessibilityAddTraits(isCurrent ? .isSelected : [])
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var target: String {
        var text = definition.reps ?? "saubere Ausführung"
        if definition.perSide, !text.contains("je Seite") { text += " je Seite" }
        return text
    }

    // MARK: Werte

    private var weight: some View {
        let steps = data.dumbbells
        return ValueField(
            title: definition.weightBasis == .perHand ? "kg pro Hantel" : "kg", name: "Gewicht",
            value: set.weight.map { $0.formatted(.number.precision(.fractionLength(0...2))) },
            down: workout.draft.steppedWeight(at: position, up: false, steps: steps).map { value in { model.updateSet(position) { $0.weight = value } } },
            up: workout.draft.steppedWeight(at: position, up: true, steps: steps).map { value in { model.updateSet(position) { $0.weight = value } } }
        ) {
            Picker("Gewicht", selection: Binding(get: { set.weight }, set: { value in model.updateSet(position) { $0.weight = value } })) {
                ForEach(steps.choices(including: set.weight), id: \.self) { Text($0.kg).tag(Double?.some($0)) }
            }
        }
    }

    private var amount: some View {
        let seconds = definition.unit == .seconds
        let choices = seconds ? Array(stride(from: 5, through: 180, by: 5)) : Array(1...50)
        return ValueField(
            title: seconds ? "Sekunden" : "Wiederholungen", name: seconds ? "Sekunden" : "Wiederholungen", value: set.amount.map(String.init),
            down: workout.draft.steppedAmount(at: position, up: false).map { value in { model.updateSet(position) { $0.amount = value } } },
            up: workout.draft.steppedAmount(at: position, up: true).map { value in { model.updateSet(position) { $0.amount = value } } }
        ) {
            Picker("Anzahl", selection: Binding(get: { set.amount }, set: { value in model.updateSet(position) { $0.amount = value } })) {
                ForEach(Array(Set(choices + [set.amount].compactMap { $0 })).sorted(), id: \.self) { Text("\($0)").tag(Int?.some($0)) }
            }
        }
    }

    private var rpe: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Anstrengung (RPE)").font(.subheadline.weight(.semibold))
                Spacer()
                Text("optional").font(.subheadline).foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                ForEach(5...10, id: \.self) { value in
                    let isSelected = set.rpe == Double(value)
                    Button { model.updateSet(position) { $0.rpe = isSelected ? nil : Double(value) } } label: {
                        Text("\(value)").font(.headline).monospacedDigit()
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                            .background(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.inset), in: .rect(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("RPE \(value)")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            Text("RPE 8 ≈ 2 saubere Wiederholungen Reserve.").font(.footnote).foregroundStyle(.secondary)
        }
    }

    // MARK: Referenz und Aktionen

    @ViewBuilder private var reference: some View {
        let context = model.context
        let advice = Progression.advice(
            for: definition, history: context.history, steps: data.dumbbells, isBlocked: context.blocked.contains(definition.name),
            hasPain: Safety.hasPain(definition.name, reports: data.painReports, today: Day(.now)))
        let sets = exercise.sets
        let source = sets.lastIndex(where: \.isDone).flatMap { last in sets.indices.contains { $0 > last && !sets[$0].isDone } ? last : nil }
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                if let last = WorkoutDraft.previousSet(definition.name, index: position.set, history: context.history) {
                    Label("Letztes Mal: \(last.text(bodyweight: definition.bodyweight))", systemImage: "clock.arrow.circlepath").font(.subheadline.weight(.semibold))
                } else {
                    Label("Noch kein früherer Satz", systemImage: "clock.arrow.circlepath").font(.subheadline).foregroundStyle(.secondary)
                }
                if advice.action == .increase, let suggested = advice.suggestedKg {
                    Text("Vorschlag: \(suggested.kg). \(advice.reason)").font(.footnote).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if let source {
                Button("Wie Satz \(source + 1)") { model.copyLastSet(in: position.exercise) }
                    .font(.subheadline).buttonStyle(.bordered).accessibilityLabel("Letzten Satz übernehmen")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(.inset)
    }

    @ViewBuilder private var upNext: some View {
        let next = workout.draft.exercises.indices.filter { $0 != position.exercise && workout.draft.exercises[$0].sets.contains { !$0.isDone } }
        if !next.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Als Nächstes").caps().foregroundStyle(.secondary).padding(.top, 6)
                ForEach(next, id: \.self) { index in
                    let other = workout.draft.exercises[index], isBlocked = model.context.blocked.contains(other.definition.name)
                    Button { model.select(SetPosition(exercise: index, set: other.sets.firstIndex { !$0.isDone } ?? 0)) } label: {
                        HStack(spacing: 14) {
                            Text("\(index + 1)").font(.display(.headline)).foregroundStyle(.secondary)
                            Text(catalog.title(other.definition.name)).font(.headline).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Text(isBlocked ? "gesperrt" : "\(other.sets.count) × \(other.definition.reps ?? "offen")").font(.subheadline).foregroundStyle(.secondary)
                        }
                        .padding(14).surface(radius: 14).contentShape(.rect)
                    }
                    .buttonStyle(.plain).disabled(isBlocked)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct RoundIconStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.icon.font(.title3).dynamicTypeSize(...DynamicTypeSize.xxxLarge).frame(width: 28, height: 32) }
}

/// Grosse Zahl mit Plus und Minus. Tippen auf die Zahl öffnet die Auswahl.
private struct ValueField<Choices: View>: View {
    let title: String, name: String
    let value: String?
    let down: (() -> Void)?
    let up: (() -> Void)?
    @ViewBuilder let choices: Choices
    @ScaledMetric(relativeTo: .largeTitle) private var size = 56.0

    var body: some View {
        VStack(spacing: 8) {
            Menu { choices } label: {
                VStack(spacing: 0) {
                    Text(value ?? "–").font(.system(size: min(size, 96), weight: .black).width(.condensed))
                        .foregroundStyle(value == nil ? .tertiary : .primary).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).contentTransition(.numericText())
                    HStack(spacing: 4) {
                        Text(title)
                        Image(systemName: "chevron.up.chevron.down").font(.caption2)
                    }
                    .font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            HStack(spacing: 10) {
                step("minus", down, "\(name) verringern")
                step("plus", up, "\(name) erhöhen")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(name)
        .accessibilityValue(value ?? "nicht erfasst")
        .accessibilityAdjustableAction { $0 == .increment ? up?() : down?() }
    }

    private func step(_ symbol: String, _ action: (() -> Void)?, _ label: String) -> some View {
        Button { action?() } label: {
            Image(systemName: symbol).font(.title2.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 46)
        }
        .buttonStyle(.bordered).buttonBorderShape(.roundedRectangle(radius: 14)).buttonRepeatBehavior(.enabled)
        .disabled(action == nil).accessibilityLabel(label)
    }
}

extension SetRecord {
    func text(bodyweight: Bool) -> String {
        if let seconds { return "\(seconds) s" }
        let reps = reps ?? 0
        guard !bodyweight, let weight, weight > 0 else { return reps == 1 ? "1 Wiederholung" : "\(reps) Wiederholungen" }
        return "\(weight.kg) × \(reps)"
    }
}
