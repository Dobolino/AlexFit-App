import AlexFitCore
import SwiftUI

/// Das laufende Training im Vollbild. Der aktuelle Satz steht im Mittelpunkt, die Haupttaste unten beim Daumen.
struct WorkoutScreen: View {
    let state: AppState
    @Bindable var model: WorkoutModel
    @State private var sheet: WorkoutSheet?
    /// Speichern oder Verwerfen folgt erst, wenn das Blatt geschlossen ist. So sieht man auch Fehlermeldungen.
    @State private var ending: WorkoutEnding?
    @State private var templateName: String?

    var body: some View {
        NavigationStack {
            if let summary = model.summary {
                WorkoutSummaryView(model: model, summary: summary)
            } else if let workout = model.workout {
                training(workout)
            }
        }
        .sensoryFeedback(.success, trigger: model.finishedSets)
        .sensoryFeedback(.success, trigger: model.finishedHolds)
        .task(id: model.hold) { await model.waitForHoldEnd() }
        .alert("Hinweis", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK") {}
        } message: {
            Text(model.message ?? "")
        }
    }

    private var asksForName: Binding<Bool> { Binding(get: { templateName != nil }, set: { if !$0 { templateName = nil } }) }

    private func training(_ workout: ActiveWorkout) -> some View {
        let count = workout.draft.completion
        return ScrollView {
            VStack(spacing: 16) {
                HStack(spacing: 4) {
                    ForEach(0..<count.total, id: \.self) { Capsule().fill($0 < count.done ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.line)) }
                }
                .frame(height: 6)
                .accessibilityElement()
                    .accessibilityLabel("Fortschritt")
                    .accessibilityValue("\(count.done) von \(count.total) Sätzen erledigt")
                if let position = model.position {
                    CurrentSetView(model: model, workout: workout, position: position, sheet: $sheet)
                } else {
                    ContentUnavailableView("Alle Sätze erledigt", systemImage: "checkmark.circle.fill",
                                           description: Text("Deine erfassten Sätze findest du im Ablauf."))
                        .padding(.top, 60)
                }
            }
            .padding(.horizontal)
            .padding(.bottom)
        }
        .screenBackground()
        .actionBar { bottomBar(workout) }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Verkleinern", systemImage: "chevron.down") { model.isPresented = false }
            }
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text(workout.draft.name).font(.display(.headline))
                    WorkoutClock(workout: workout).font(.subheadline).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Ablauf", systemImage: "list.bullet") { sheet = .flow }
                Menu("Mehr", systemImage: "ellipsis") {
                    Button(workout.runningSince == nil ? "Uhr fortsetzen" : "Uhr anhalten",
                           systemImage: workout.runningSince == nil ? "play" : "pause", action: model.toggleClock)
                    Button("Beschwerden melden", systemImage: "cross.case") { sheet = .pain }
                    Button("Als Vorlage speichern", systemImage: "square.and.arrow.down") { templateName = "\(workout.draft.name) (eigene)" }
                    Button("Training beenden", systemImage: "stop.fill") { sheet = .finish }
                }
            }
        }
        .alert("Als Vorlage speichern", isPresented: asksForName) {
            TextField("Name", text: Binding(get: { templateName ?? "" }, set: { templateName = $0 }))
            Button("Speichern") { model.saveTemplate(named: templateName ?? "") }
            Button("Abbrechen", role: .cancel) {}
        } message: { Text("Übungen, Sätze und Ziele, ohne Gewichte.") }
        .sheet(item: $sheet, onDismiss: {
            switch ending {
            case .save: model.finish()
            case .discard: model.discard()
            case nil: break
            }
            ending = nil
        }) { sheet in
            Group {
                switch sheet {
                case .flow: WorkoutFlowSheet(model: model)
                case .swap(let index): SwapSheet(model: model, index: index)
                case .muscles(let name): MuscleSheet(name: name)
                case .add: AddExerciseSheet(model: model)
                case .pain:
                    NavigationStack {
                        PainScreen(state: state, today: Day(.now), exercise: model.position.map { workout.draft.exercises[$0.exercise].definition.name } ?? "")
                            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schliessen", role: .close) { self.sheet = nil } } }
                    }
                case .finish: FinishSheet(model: model, ending: $ending)
                }
            }
            // Deckend, damit die farbige Haupttaste nicht durchscheint.
            .presentationBackground(Color.screen)
        }
    }

    @ViewBuilder private func bottomBar(_ workout: ActiveWorkout) -> some View {
        VStack(spacing: 10) {
            if let rest = model.rest {
                CountdownPanel(title: "Pause", range: rest) {
                    Button(action: model.extendRest) { Text("+30 s").bigLabel() }.buttonStyle(.bordered).accessibilityLabel("30 Sekunden länger")
                    Button(action: model.skipRest) { Text("Weiter").bigLabel() }.buttonStyle(.borderedProminent)
                }
                RestSignalOffer(signals: state.signals)
            } else if let hold = model.hold {
                CountdownPanel(title: "Halten", range: hold) {
                    Button(action: model.stopHold) { Text("Stopp").bigLabel() }.buttonStyle(.bordered)
                }
            } else if let position = model.position {
                let isDone = workout.draft.exercises[position.exercise].sets[position.set].isDone
                Button { model.toggleSet(position) } label: {
                    Label(isDone ? "Satz \(position.set + 1) wieder öffnen" : "Satz \(position.set + 1) abschliessen", systemImage: isDone ? "arrow.uturn.backward" : "checkmark").bigLabel()
                }
                .buttonStyle(.borderedProminent)
                HStack(spacing: 10) {
                    Button { model.addSet(to: position.exercise) } label: { Text("+ Satz").frame(maxWidth: .infinity, minHeight: 34) }.accessibilityLabel("Satz ergänzen")
                    Button { sheet = .swap(position.exercise) } label: { Text("Übung tauschen").frame(maxWidth: .infinity, minHeight: 34) }
                }
                .font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7).buttonStyle(.bordered)
            } else {
                Button { sheet = .finish } label: { Label("Training abschliessen", systemImage: "flag.checkered").bigLabel() }
                    .buttonStyle(.borderedProminent)
            }
        }
    }
}

enum WorkoutSheet: Identifiable, Hashable {
    case flow, add, pain, finish, swap(Int), muscles(String)
    var id: Self { self }
}

enum WorkoutEnding { case save, discard }

/// Trainingszeit nach der echten Uhr.
struct WorkoutClock: View {
    let workout: ActiveWorkout
    var body: some View {
        if let start = workout.runningSince {
            Text(timerInterval: Date(milliseconds: start)...Date.distantFuture, countsDown: false).monospacedDigit().fixedSize()
        } else {
            Label(Duration.seconds(workout.elapsedSeconds).formatted(.time(pattern: .minuteSecond)), systemImage: "pause.fill")
                .labelStyle(.titleAndIcon).monospacedDigit().accessibilityLabel("Uhr angehalten")
        }
    }
}

private struct CountdownPanel<Buttons: View>: View {
    let title: String
    let range: ClosedRange<Date>
    @ViewBuilder let buttons: Buttons
    @ScaledMetric(relativeTo: .largeTitle) private var size = 60.0

    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 0) {
                Text(title).caps().foregroundStyle(.secondary)
                Text(timerInterval: range, countsDown: true)
                    .font(.system(size: min(size, 100), weight: .black).width(.condensed))
                    .monospacedDigit()
                    .multilineTextAlignment(.center)
            }
            .accessibilityElement(children: .combine)
            ProgressView(timerInterval: range, countsDown: true) {} currentValueLabel: {}
                .accessibilityHidden(true)
            HStack(spacing: 12) { buttons }
        }
        .padding(.top, 8)
    }
}
