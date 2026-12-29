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
        Card {
            VStack(spacing: 20) {
                AdaptiveStack(spacing: 16) {
                    if !definition.bodyweight { weight }
                    amount
                }
                if definition.unit == .seconds, !set.isDone {
                    Button { model.startHold(position) } label: {
                        Label("\(set.amount ?? definition.targetSeconds ?? 30) s starten", systemImage: "timer").frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule).disabled(model.hold != nil || model.rest != nil)
                }
                Divider()
                rpe
            }
        }
        reference
        actions
        if let note = definition.note {
            Text(note.swiss).font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
        }
    }

    // MARK: Kopf

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                Text(catalog.title(definition.name)).font(.title.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                if let url = catalog.videoURL(for: definition.name) {
                    Button("Technikvideo auf YouTube", systemImage: "play.rectangle") { openURL(url) }.accessibilityLabel("Technikvideo auf YouTube")
                }
                if catalog.muscles[definition.name] != nil {
                    Button("Muskelgruppen", systemImage: "figure.arms.open") { sheet = .muscles(definition.name) }.accessibilityLabel("Muskelgruppen")
                }
            }
            .labelStyle(RoundIconStyle()).buttonStyle(.bordered).buttonBorderShape(.circle)
            Text("Satz \(position.set + 1) von \(exercise.sets.count) · Ziel \(target)").foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ForEach(exercise.sets.indices, id: \.self) { index in
                    Button { model.select(SetPosition(exercise: position.exercise, set: index)) } label: {
                        Group {
                            if exercise.sets[index].isDone { Image(systemName: "checkmark") } else { Text("\(index + 1)") }
                        }
                        .accessibilityHidden(true)
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(index == position.set ? AnyShapeStyle(.tint.opacity(0.2)) : AnyShapeStyle(.fill.tertiary), in: .capsule)
                        .overlay { if index == position.set { Capsule().strokeBorder(.tint, lineWidth: 2) } }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Satz \(index + 1)\(exercise.sets[index].isDone ? ", erledigt" : "")")
                    .accessibilityAddTraits(index == position.set ? .isSelected : [])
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
                            .background(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.fill.tertiary), in: .rect(cornerRadius: 14))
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
        VStack(alignment: .leading, spacing: 8) {
            if let last = WorkoutDraft.previousSet(definition.name, index: position.set, history: context.history) {
                Label("Letztes Mal: \(last.text(bodyweight: definition.bodyweight))", systemImage: "clock.arrow.circlepath")
            } else {
                Label("Noch kein früherer Satz", systemImage: "clock.arrow.circlepath").foregroundStyle(.secondary)
            }
            if advice.action == .increase, let suggested = advice.suggestedKg {
                Label {
                    Text("Vorschlag: \(suggested.kg)")
                    Text(advice.reason).font(.footnote).foregroundStyle(.secondary)
                } icon: { Image(systemName: "arrow.up.circle").foregroundStyle(.tint) }
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }

    private var actions: some View {
        let sets = exercise.sets
        let canCopy = sets.lastIndex(where: \.isDone).map { last in sets.indices.contains { $0 > last && !sets[$0].isDone } } ?? false
        return AdaptiveStack(spacing: 8) {
            Button { model.copyLastSet(in: position.exercise) } label: { ActionLabel("Letzter Satz", "doc.on.doc") }
                .disabled(!canCopy).accessibilityLabel("Letzten Satz übernehmen")
            Button { model.addSet(to: position.exercise) } label: { ActionLabel("Satz", "plus") }
                .accessibilityLabel("Satz ergänzen")
            Button { sheet = .swap(position.exercise) } label: { ActionLabel("Tauschen", "arrow.left.arrow.right") }
                .accessibilityLabel("Übung tauschen")
        }
        .buttonStyle(.bordered).buttonBorderShape(.capsule)
    }
}

private struct RoundIconStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.icon.font(.title3).dynamicTypeSize(...DynamicTypeSize.xxxLarge).frame(width: 28, height: 32) }
}

private struct ActionLabel: View {
    let title: String, symbol: String
    init(_ title: String, _ symbol: String) { self.title = title; self.symbol = symbol }
    var body: some View {
        Label(title, systemImage: symbol).font(.subheadline).lineLimit(1).minimumScaleFactor(0.8)
            .labelIconToTitleSpacing(4).frame(maxWidth: .infinity, minHeight: 32)
    }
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
                    Text(value ?? "–").font(.system(size: min(size, 96), weight: .semibold, design: .rounded))
                        .foregroundStyle(value == nil ? .tertiary : .primary).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).contentTransition(.numericText())
                    Text(title).font(.subheadline).foregroundStyle(.secondary)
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
        .buttonStyle(.bordered).buttonBorderShape(.capsule).buttonRepeatBehavior(.enabled)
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
