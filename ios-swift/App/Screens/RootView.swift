import AlexFitCore
import SwiftUI

enum AppTab: String, CaseIterable {
    case today, strength, cardio, progress

    var title: String {
        switch self {
        case .today: "Heute"
        case .strength: "Krafttraining"
        case .cardio: "Cardio"
        case .progress: "Fortschritt"
        }
    }
    var symbol: String {
        switch self {
        case .today: "sun.max"
        case .strength: "dumbbell"
        case .cardio: "figure.run"
        case .progress: "chart.line.uptrend.xyaxis"
        }
    }
    var color: Color {
        switch self {
        case .today: .blue
        case .strength: .violet
        case .cardio: .sea
        case .progress: .orange
        }
    }
}

struct RootView: View {
    let state: AppState
    @State private var today = Day(.now)
    @Environment(\.scenePhase) private var scenePhase

    private var tab: AppTab { state.navigation.tab }

    var body: some View {
        @Bindable var workout = state.workout
        @Bindable var navigation = state.navigation
        TabView(selection: $navigation.tab) {
            Tab(AppTab.today.title, systemImage: AppTab.today.symbol, value: .today) {
                TodayScreen(state: state, today: today, tab: $navigation.tab)
            }
            Tab(AppTab.strength.title, systemImage: AppTab.strength.symbol, value: .strength) {
                StrengthScreen(state: state, today: today, tab: $navigation.tab)
            }
            Tab(AppTab.cardio.title, systemImage: AppTab.cardio.symbol, value: .cardio) {
                CardioScreen(state: state, today: today)
            }
            Tab(AppTab.progress.title, systemImage: AppTab.progress.symbol, value: .progress) {
                ProgressScreen(state: state, today: today, tab: $navigation.tab)
            }
        }
        .tint(tab.color)
        .environment(state.health)
        .workoutAccessory(state.workout)
        .fullScreenCover(isPresented: $workout.isPresented, onDismiss: state.workout.dismissed) {
            WorkoutScreen(state: state, model: state.workout).tint(AppTab.strength.color).environment(state.health)
        }
        .sensoryFeedback(.warning, trigger: state.workout.finishedRests)
        .task(id: state.workout.workout?.restEndsAt) { await state.workout.waitForRestEnd() }
        .sensoryFeedback(.impact(weight: .heavy), trigger: state.cardio.phaseChanges)
        .sensoryFeedback(.success, trigger: state.cardio.completions)
        .task(id: CardioTick(session: state.cardio.session, isWaiting: state.cardio.asksToContinue)) { await state.cardio.waitForChange() }
        // Ohne Signal bei gesperrtem Bildschirm soll man Wechsel wenigstens sehen können.
        .onChange(of: state.cardio.isRunning && tab == .cardio, initial: true) { _, isActive in UIApplication.shared.isIdleTimerDisabled = isActive }
        .onChange(of: scenePhase) {
            today = Day(.now)
            state.signals.setActive(scenePhase == .active)
            if scenePhase != .active { state.cardio.sync() } else { Task { await state.health.sync(); await state.health.refreshToday() } }
        }
        .task { state.signals.refresh(); await state.signals.checkPermissions() }
        .onOpenURL { url in
            switch url.host() {
            case "strength": if workout.workout != nil { workout.isPresented = true }
            case "cardio": workout.isPresented = false; navigation.tab = .cardio
            default: navigation.tab = .today
            }
        }
        // Neue, geänderte und gelöschte Einträge gleich mit Apple Health abgleichen.
        .task(id: HealthTrigger(entries: [state.store.data[.history], state.store.data[.cardio], state.store.data[.weights]])) { await state.health.sync() }
        .onChange(of: today) { try? state.store.update { $0.extendPhaseForSickness(today: today) } }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in today = Day(.now); state.signals.refresh() }
    }
}

private struct HealthTrigger: Equatable { let entries: [[JSONValue]] }

/// Löst nach jeder Änderung das Warten auf den nächsten Wechsel neu aus.
private struct CardioTick: Equatable {
    let session: CardioSession?
    let isWaiting: Bool
}

private extension View {
    /// Zeigt das verkleinerte Training über der Tableiste.
    @ViewBuilder func workoutAccessory(_ model: WorkoutModel) -> some View {
        if #available(iOS 26.1, *) {
            tabViewBottomAccessory(isEnabled: model.workout != nil) { WorkoutAccessory(model: model) }
        } else if model.workout != nil {
            tabViewBottomAccessory { WorkoutAccessory(model: model) }
        } else {
            self
        }
    }
}

private struct WorkoutAccessory: View {
    let model: WorkoutModel
    var body: some View {
        if let workout = model.workout {
            Button { model.isPresented = true } label: {
                HStack {
                    Image(systemName: "dumbbell.fill").foregroundStyle(AppTab.strength.color)
                    Text(workout.draft.name).fontWeight(.semibold).lineLimit(1)
                    Spacer()
                    if let rest = model.rest {
                        Text("Pause").foregroundStyle(.secondary)
                        Text(timerInterval: rest, countsDown: true).monospacedDigit().fixedSize()
                    } else {
                        WorkoutClock(workout: workout).foregroundStyle(.secondary)
                    }
                    Image(systemName: "chevron.up").foregroundStyle(.secondary)
                }
                .font(.subheadline)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .padding(.horizontal)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Öffnet das laufende Training")
        }
    }
}
