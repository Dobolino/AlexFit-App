import AlexFitCore
import SwiftUI

/// Alle Übungen und Sätze des laufenden Trainings.
struct WorkoutFlowSheet: View {
    let model: WorkoutModel
    @Environment(\.dismiss) private var dismiss
    @State private var removing: Int?
    @State private var removingExercise: Int?
    @State private var isAdding = false

    var body: some View {
        NavigationStack {
            ThemedList {
                if let draft = model.workout?.draft {
                    ForEach(draft.exercises.indices, id: \.self) { index in
                        let exercise = draft.exercises[index], isBlocked = model.context.blocked.contains(exercise.definition.name)
                        Section {
                            ForEach(exercise.sets.indices, id: \.self) { set in row(exercise, index, set).disabled(isBlocked) }
                            if !isBlocked, exercise.sets.count > 1 {
                                Button("Letzten Satz entfernen", systemImage: "minus.circle") {
                                    if draft.removingLastSetNeedsConfirmation(in: index) { removing = index } else { model.removeLastSet(from: index) }
                                }
                                .font(.subheadline).foregroundStyle(.secondary)
                            }
                            if draft.exercises.count > 1 {
                                Button("Übung entfernen", systemImage: "trash") { removingExercise = index }
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        } header: {
                            Text(ExerciseCatalog.shared.title(exercise.definition.name))
                        } footer: {
                            if isBlocked { Label("Diese Übung ist gesperrt.", systemImage: "nosign") }
                        }
                    }
                    Button("Übung hinzufügen", systemImage: "plus") { isAdding = true }
                }
            }
            .screenBackground()
            .sheet(isPresented: $isAdding) { AddExerciseSheet(model: model).presentationBackground(Color.screen) }
            .alert("Satz mit Werten entfernen?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { index in
                Button("Entfernen", role: .destructive) { model.removeLastSet(from: index) }
                Button("Abbrechen", role: .cancel) {}
            }
            .alert("Übung aus dieser Einheit entfernen?", isPresented: Binding(get: { removingExercise != nil }, set: { if !$0 { removingExercise = nil } }), presenting: removingExercise) { index in
                Button("Entfernen", role: .destructive) { model.removeExercise(at: index) }
                Button("Abbrechen", role: .cancel) {}
            } message: { _ in Text("Erfasste Sätze dieser Übung gehen verloren.") }
            .navigationTitle("Ablauf")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig", role: .confirm) { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ exercise: DraftExercise, _ index: Int, _ set: Int) -> some View {
        let value = exercise.sets[set], position = SetPosition(exercise: index, set: set)
        return Button {
            model.select(position)
            dismiss()
        } label: {
            HStack {
                Image(systemName: value.isDone ? "checkmark.circle.fill" : "circle").foregroundStyle(value.isDone ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)).accessibilityHidden(true)
                Text("Satz \(set + 1)")
                Spacer()
                Text(text(value, exercise.definition)).foregroundStyle(.secondary).monospacedDigit()
                if model.position == position { Image(systemName: "arrowtriangle.left.fill").foregroundStyle(.tint).accessibilityLabel("aktuell") }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(value.isDone ? "erledigt" : "offen")
    }

    private func text(_ set: DraftSet, _ definition: ExerciseDefinition) -> String {
        guard let amount = set.amount else { return "Ziel \(definition.reps ?? "offen")" }
        let count = definition.unit == .seconds ? "\(amount) s" : definition.bodyweight ? "\(amount) Wdh." : "\(set.weight?.kg ?? "–") × \(amount)"
        return set.rpe.map { "\(count) · RPE \(Int($0))" } ?? count
    }
}

/// Alternativen zur aktuellen Übung. Gesperrte Übungen fehlen.
struct SwapSheet: View {
    let model: WorkoutModel
    let index: Int
    @Environment(\.dismiss) private var dismiss
    @State private var candidate: String?

    var body: some View {
        let catalog = ExerciseCatalog.shared
        NavigationStack {
            Group {
                if let draft = model.workout?.draft, draft.exercises.indices.contains(index) {
                    let name = draft.exercises[index].definition.name, options = catalog.alternatives(to: name, blocked: model.context.blocked)
                    if options.isEmpty {
                        ContentUnavailableView("Keine Alternative hinterlegt", systemImage: "arrow.left.arrow.right")
                    } else {
                        ThemedList {
                            Section("Statt \(catalog.title(name))") {
                                ForEach(options, id: \.self) { option in
                                    Button {
                                        if draft.swappingNeedsConfirmation(at: index) { candidate = option } else { swap(to: option) }
                                    } label: {
                                        VStack(alignment: .leading) {
                                            Text(catalog.title(option))
                                            Text(muscles(option)).font(.subheadline).foregroundStyle(.secondary)
                                        }
                                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Übung tauschen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", role: .cancel) { dismiss() } } }
            .alert("Erledigte Sätze gehen verloren", isPresented: Binding(get: { candidate != nil }, set: { if !$0 { candidate = nil } }), presenting: candidate) { option in
                Button("Trotzdem tauschen", role: .destructive) { swap(to: option) }
                Button("Abbrechen", role: .cancel) {}
            } message: { _ in
                Text("Die Sätze dieser Übung werden durch leere ersetzt.")
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func swap(to name: String) {
        model.swap(index, to: name)
        dismiss()
    }
    private func muscles(_ name: String) -> String {
        let catalog = ExerciseCatalog.shared
        return (catalog.muscles[name]?.primary ?? []).compactMap { catalog.muscleLabels[$0] }.joined(separator: ", ").swiss
    }
}

/// Speichern, weitertrainieren oder verwerfen. Texte wie in der Web-App.
struct FinishSheet: View {
    let model: WorkoutModel
    @Binding var ending: WorkoutEnding?
    @Environment(\.dismiss) private var dismiss
    @State private var note = ""
    @State private var confirmsDiscard = false

    var body: some View {
        NavigationStack {
            ThemedForm {
                if let count = model.workout?.draft.completion {
                    Section { Text(description(count)) }
                    if count.done > 0 {
                        Section("Notiz") {
                            TextField("Optional", text: $note, axis: .vertical).lineLimit(2...6)
                        }
                        Section {
                            Button {
                                model.setNote(note)
                                ending = .save
                                dismiss()
                            } label: {
                                Text(count.isComplete ? "Training speichern und beenden" : "\(count.done) \(count.done == 1 ? "Satz" : "Sätze") speichern und beenden").bigLabel()
                            }
                            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                            .disabled(!count.canSave)
                            .listRowInsets(.init()).listRowBackground(Color.clear)
                        }
                    }
                    Section {
                        Button("Training verwerfen", role: .destructive) { confirmsDiscard = true }
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .alert("Dieses Training wirklich verwerfen?", isPresented: $confirmsDiscard) {
                Button("Verwerfen", role: .destructive) {
                    ending = .discard
                    dismiss()
                }
                Button("Abbrechen", role: .cancel) {}
            } message: { Text("Alle Sätze dieser Einheit gehen verloren.") }
            .navigationTitle("Training beenden")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Weitertrainieren") { model.setNote(note); dismiss() } } }
        }
        .onAppear { note = model.workout?.note ?? "" }
    }

    private func description(_ count: WorkoutDraft.Completion) -> String {
        if count.invalid > 0 {
            return "\(count.invalid) abgehakte Sätze enthalten unvollständige Werte. Bitte zuerst korrigieren oder wieder öffnen. Dein Training bleibt erhalten."
        }
        if count.done == 0 { return "Du hast noch keinen Satz abgeschlossen. Du kannst weitertrainieren oder dieses Training verwerfen." }
        return "\(count.done) von \(count.total) Sätzen \(count.done == 1 ? "ist" : "sind") abgeschlossen. Du kannst \(count.isComplete ? "das Training" : count.done == 1 ? "diesen Satz als Teiltraining" : "diese Sätze als Teiltraining") speichern. Offene Sätze werden nicht übernommen."
    }
}

/// Übungen aus der Bibliothek. Bereits enthaltene fehlen, gesperrte sind nicht wählbar.
struct AddExerciseSheet: View {
    let model: WorkoutModel
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var muscle: String?

    var body: some View {
        let catalog = ExerciseCatalog.shared, used = Set(model.workout?.draft.exercises.map(\.definition.name) ?? []), blocked = model.context.blocked
        let groups = Array(Set(catalog.library.compactMap(\.muscle))).sorted()
        let found = catalog.library.filter {
            !used.contains($0.name) && (muscle == nil || $0.muscle == muscle)
                && (search.isEmpty || catalog.title($0.name).localizedStandardContains(search) || $0.name.localizedStandardContains(search))
        }
        NavigationStack {
            ThemedList { ForEach(found, id: \.name) { exercise in
                let isBlocked = blocked.contains(exercise.name)
                Button {
                    model.add(exercise)
                    dismiss()
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(catalog.title(exercise.name))
                            Text("\((exercise.muscle ?? "").swiss) · \(exercise.sets ?? 3) × \(exercise.reps ?? "offen")").font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if isBlocked { Label("Gesperrt", systemImage: "nosign").font(.subheadline).foregroundStyle(.secondary) }
                    }
                    .frame(minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain).disabled(isBlocked)
            } }
            .overlay { if found.isEmpty { ContentUnavailableView.search(text: search) } }
            .screenBackground()
            .searchable(text: $search, prompt: "Übung suchen")
            .navigationTitle("Übung hinzufügen").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Picker("Muskelgruppe", selection: $muscle) {
                            Text("Alle Muskelgruppen").tag(String?.none)
                            ForEach(groups, id: \.self) { Text($0.swiss).tag(String?.some($0)) }
                        }
                    } label: { Label("Muskelgruppe", systemImage: muscle == nil ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill") }
                    .accessibilityValue(muscle?.swiss ?? "Alle")
                }
            }
        }
    }
}
