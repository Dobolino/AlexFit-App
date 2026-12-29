import AlexFitCore
import SwiftUI

struct WorkoutSummaryView: View {
    let model: WorkoutModel
    let summary: WorkoutSummary
    @State private var isStandard = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                head
                HealthQuestions()
                tiles
                records
                planOffer
                outlook
                ForEach(Array(summary.exercises.enumerated()), id: \.offset) { _, exercise in sets(exercise) }
                if summary.volume > 0 {
                    Text("Volumen = eingegebene Last × Wiederholungen. Angaben pro Hantel werden nicht verdoppelt; Körpergewicht und Zeitsätze zählen nicht mit.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding()
        }
        .screenBackground()
        .actionBar {
            Button { model.isPresented = false } label: { Text("Fertig").bigLabel() }
                .buttonStyle(.borderedProminent)
        }
    }

    private var head: some View {
        VStack(spacing: 10) {
            Image(systemName: summary.isPartial ? "square.and.arrow.down.fill" : "checkmark").font(.system(size: 40, weight: .heavy)).foregroundStyle(Color.card)
                .frame(width: 96, height: 96).background(Color.done, in: .circle)
                .padding(10).background(Color.done.opacity(0.18), in: .circle).padding(10).background(Color.done.opacity(0.08), in: .circle)
                .accessibilityHidden(true)
            Text(summary.isPartial ? "Teiltraining gespeichert" : "Training geschafft!").font(.display(.largeTitle)).accessibilityAddTraits(.isHeader)
            Text(summary.isPartial ? "\(summary.name). Der geplante Trainingstag gilt damit noch nicht als vollständig erledigt." : "\(summary.name) ist erledigt und gespeichert.")
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
    }

    private var tiles: some View {
        AdaptiveStack(spacing: 10) {
            tile(Duration.seconds(summary.seconds).formatted(.time(pattern: summary.seconds >= 3600 ? .hourMinute : .minuteSecond)), summary.seconds >= 3600 ? "Stunden" : "Minuten")
            tile(summary.isPartial ? "\(summary.done)/\(summary.total)" : "\(summary.done)", "Sätze")
            if let change = summary.volumeChange {
                tile(change.formatted(.percent.precision(.fractionLength(0)).sign(strategy: .always(includingZero: false))), "Volumen zum letzten Mal", color: change > 0 ? .done : .primary)
            } else if summary.volume > 0 {
                tile(summary.volume.formatted(.number.precision(.fractionLength(0))), "kg Volumen")
            }
        }
    }
    private func tile(_ value: String, _ title: String, color: Color? = nil) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.display(.title)).foregroundStyle(color.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.tint)).lineLimit(1).minimumScaleFactor(0.6)
            Text(title).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity).surface(radius: 20)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var records: some View {
        let improved = summary.exercises.filter { $0.unit != .seconds && $0.hasRecord }
        if !improved.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(improved.count == 1 ? "1 neuer Rekord" : "\(improved.count) neue Rekorde").caps().foregroundStyle(Color.gold)
                ForEach(improved, id: \.name) { exercise in
                    let bodyweight = exercise.bodyweight ?? false
                    HStack(spacing: 14) {
                        Image(systemName: "trophy").font(.title3).foregroundStyle(Color.gold).frame(width: 44, height: 44).background(Color.gold.opacity(0.16), in: .rect(cornerRadius: 12)).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ExerciseCatalog.shared.title(exercise.name)).font(.display(.headline))
                            if let old = summary.previousBests[exercise.name] {
                                Text("vorher \(SetRecord(weight: old.weight, reps: old.reps).short(bodyweight: bodyweight))").font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                        // Der letzte Rekordsatz ist der beste, denn jeder muss den vorherigen übertreffen.
                        if let best = exercise.sets.last(where: { $0.isRecord == true }) {
                            Text(best.short(bodyweight: bodyweight)).font(.display(.title3)).foregroundStyle(Color.gold)
                        }
                    }
                    .padding(14).surface(radius: 20, border: Color.gold.opacity(0.4))
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var planOffer: some View {
        if let changed = summary.changedPlan {
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Text(isStandard ? "Neuer Standard gespeichert" : "Du hast den Plan verändert").font(.display(.title3))
                    Text(isStandard ? "Beim nächsten Mal startet \(changed.name) mit diesen Übungen. Zurücksetzen kannst du das bei den Vorlagen."
                        : "Diese \(changed.exercises.count) Übungen als Standard für \(changed.name) speichern?").font(.subheadline).foregroundStyle(.secondary)
                    if !isStandard {
                        Button("Als Standard speichern") { isStandard = model.saveAsStandard(changed) }.buttonStyle(.bordered)
                    }
                }
            }
        }
    }

    @ViewBuilder private var outlook: some View {
        let data = model.store.data, today = Day(.now), consistency = data.consistency(today: today), streak = consistency.streak
        Card {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Serie: \(streak) \(streak == 1 ? "Tag" : "Tage")").font(.headline)
                    Text("Diese Woche \(consistency.sessionsThisWeek) von \(Consistency.weeklyGoal(data.meta["weekGoal"]?.integer)) Einheiten").font(.subheadline).foregroundStyle(.secondary)
                }
            } icon: { Image(systemName: "flame").foregroundStyle(Color.flame) }
        }
        if let next = data.nextTraining(after: today) {
            let day = TrainingPlan.phase(data.program(today: today).phase).day(next.type)
            Card {
                DayRow(caption: "Nächstes Training · \(next.day == today + 1 ? "morgen" : next.day.text(.dateTime.weekday(.wide)))", title: next.title, detail: "",
                       color: day.map { Color(hex: $0.color) } ?? AppTab.cardio.color) {}
            }
        }
    }

    private func sets(_ exercise: ExerciseRecord) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Text(ExerciseCatalog.shared.title(exercise.name)).font(.display(.headline))
                ForEach(Array(exercise.sets.enumerated()), id: \.offset) { index, set in
                    HStack {
                        Text("\(index + 1).").foregroundStyle(.secondary)
                        Text(set.text(bodyweight: exercise.bodyweight ?? false))
                        if set.isRecord == true { Image(systemName: "trophy.fill").foregroundStyle(Color.gold).accessibilityLabel("Rekord") }
                        Spacer()
                        if let rpe = set.rpe { Text("RPE \(Int(rpe))").foregroundStyle(.secondary) }
                    }
                    .font(.subheadline).accessibilityElement(children: .combine)
                }
            }
        }
    }
}

extension SetRecord {
    /// Kurzform für enge Stellen: «24 kg × 9» oder «12 Wdh.»
    func short(bodyweight: Bool) -> String {
        !bodyweight && (weight ?? 0) > 0 ? "\(weight!.kg) × \(reps ?? 0)" : "\(reps ?? 0) Wdh."
    }
}
