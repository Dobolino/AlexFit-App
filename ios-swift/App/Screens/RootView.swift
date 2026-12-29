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
        case .cardio: .teal
        case .progress: .orange
        }
    }
}

extension Color {
    /// Das Systemviolett wirkt fast wie Magenta. Dieses ist klar violett und in beiden Darstellungen gut lesbar.
    static let violet = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.58, green: 0.42, blue: 1, alpha: 1) : UIColor(red: 0.43, green: 0.24, blue: 0.92, alpha: 1) })
}

struct RootView: View {
    let state: AppState
    @State private var tab = AppTab.today
    @State private var today = Day(.now)
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var workout = state.workout
        TabView(selection: $tab) {
            Tab(AppTab.today.title, systemImage: AppTab.today.symbol, value: .today) {
                TodayScreen(state: state, today: today, tab: $tab)
            }
            ForEach([AppTab.strength, .cardio, .progress], id: \.self) { tab in
                Tab(tab.title, systemImage: tab.symbol, value: tab) { UpcomingScreen(tab: tab) }
            }
        }
        .tint(tab.color)
        .workoutAccessory(state.workout)
        .fullScreenCover(isPresented: $workout.isPresented, onDismiss: state.workout.dismissed) {
            WorkoutScreen(model: state.workout).tint(AppTab.strength.color)
        }
        .sensoryFeedback(.warning, trigger: state.workout.finishedRests)
        .task(id: state.workout.workout?.restEndsAt) { await state.workout.waitForRestEnd() }
        .onChange(of: scenePhase) { today = Day(.now) }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in today = Day(.now) }
    }
}

/// Platzhalter bis zur jeweiligen Phase.
private struct UpcomingScreen: View {
    let tab: AppTab
    var body: some View {
        NavigationStack {
            ContentUnavailableView("Noch nicht gebaut", systemImage: tab.symbol, description: Text("«\(tab.title)» folgt nach deinem OK."))
                .navigationTitle(tab.title)
        }
    }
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
