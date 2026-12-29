import AlexFitCore
import SwiftUI

struct TodayScreen: View {
    let state: AppState
    let today: Day
    @Binding var tab: AppTab
    @State private var showsData = false
    @State private var startError: String?

    private var data: AppData { state.store.data }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    FocusCard(focus: data.todayFocus(on: today), isOnHold: Safety.isTrainingOnHold(reports: data.painReports),
                              lowRecovery: data.recovery.last { $0.date == today }?.isLow == true, action: perform)
                    WeekCard(week: data.weekOverview(today: today), today: today)
                    goals
                    phase
                    if let reminder = data.backupReminder(today: today) {
                        Button { showsData = true } label: {
                            Card {
                                Label { Text(reminder); Text("Jetzt sichern").foregroundStyle(.tint) } icon: {
                                    Image(systemName: "externaldrive.badge.timemachine").foregroundStyle(.orange)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Heute")
            .navigationSubtitle(today.text(.dateTime.weekday(.wide).day().month(.wide)))
            .toolbar {
                Button("Daten und Sicherung", systemImage: "gearshape") { showsData = true }
            }
        }
        .sheet(isPresented: $showsData) {
            NavigationStack {
                DataScreen(center: state.backups)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig", role: .confirm) { showsData = false } } }
            }
        }
        .alert("Training nicht gestartet", isPresented: Binding(get: { startError != nil }, set: { if !$0 { startError = nil } })) {
            Button("OK") {}
        } message: {
            Text(startError ?? "")
        }
    }

    private var goals: some View {
        let consistency = data.consistency(today: today)
        let goal = Consistency.weeklyGoal(data.meta["weekGoal"]?.integer), done = consistency.sessionsThisWeek, streak = consistency.streak
        let isPaused = consistency.frozenStreak != nil
        return AdaptiveStack {
            Tile(title: "Wochenziel", value: "\(done) von \(goal)", detail: "Einheiten, Kraft und Cardio", symbol: "target") {
                ProgressView(value: Double(min(done, goal)), total: Double(goal))
            }
            Tile(title: "Planserie", value: streak == 1 ? "1 Tag" : "\(streak) Tage",
                 detail: isPaused ? "Serie pausiert" : "Ruhetage unterbrechen sie nicht", symbol: isPaused ? "pause.circle" : "flame") {}
        }
    }

    private var phase: some View {
        let program = data.program(today: today), phase = TrainingPlan.phase(program.phase)
        let week = min(phase.weeks, max(1, program.phaseStart.days(to: today) / 7 + 1))
        return Card {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(phase.label) · \(phase.subtitle)").font(.headline)
                Text("Woche \(week) von \(phase.weeks) · Reserve \(phase.reserve) Wiederholungen").foregroundStyle(.secondary)
            }
            .font(.subheadline)
        }
        .accessibilityElement(children: .combine)
    }

    private func perform(_ focus: TodayFocus) {
        switch focus.state {
        case .ready(let dayID): startError = state.workout.start(dayID: dayID, today: today)
        case .workoutRunning: state.workout.isPresented = true
        case .cardioRunning, .cardioPlanned: tab = .cardio
        case .done: tab = .progress
        case .rest: tab = .strength
        }
    }
}

private struct FocusCard: View {
    let focus: TodayFocus
    let isOnHold: Bool
    let lowRecovery: Bool
    let action: (TodayFocus) -> Void

    private var button: (title: String, symbol: String)? {
        switch focus.state {
        case .ready: ("Training starten", "play.fill")
        case .workoutRunning: ("Training fortsetzen", "play.fill")
        case .cardioRunning(let finished): (finished ? "Zur Auswertung" : "Zur Cardioeinheit", "figure.run")
        case .cardioPlanned: ("Cardio öffnen", "figure.run")
        case .rest, .done: nil
        }
    }
    private var symbol: String {
        switch focus.state {
        case .rest: "moon.zzz"
        case .done: "checkmark.circle.fill"
        case .cardioRunning, .cardioPlanned: "figure.run"
        case .ready, .workoutRunning: "dumbbell"
        }
    }
    private var isBlocked: Bool { if case .ready = focus.state { isOnHold } else { false } }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(focus.title).font(.largeTitle.bold())
                        Text(details).foregroundStyle(.secondary)
                        if let day = focus.day, !day.isFlexibleCardio {
                            Text(day.muscles.joined(separator: " · ").swiss).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: symbol).font(.title).foregroundStyle(.tint).accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
                if lowRecovery {
                    Label("Erholung heute niedrig. Prüfe den geplanten Umfang vor dem Start.", systemImage: "battery.25percent").font(.subheadline)
                }
                if isBlocked {
                    Label("Training pausiert: gemeldete neurologische Symptome medizinisch abklären.", systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                }
                if let button {
                    Button { action(focus) } label: {
                        Label(button.title, systemImage: button.symbol).bigLabel()
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .disabled(isBlocked)
                }
            }
        }
    }

    private var details: String {
        guard case .ready = focus.state, let duration = focus.day?.duration else { return focus.detail }
        return "\(focus.detail) · \(duration)"
    }
}

private struct WeekCard: View {
    let week: [WeekDayStatus]
    let today: Day

    var body: some View {
        Card {
            HStack(spacing: 0) {
                ForEach(week) { entry in
                    VStack(spacing: 8) {
                        Text(entry.day.text(.dateTime.weekday(.short)).replacing(".", with: ""))
                            .font(.caption).fontWeight(entry.day == today ? .bold : .regular)
                            .foregroundStyle(entry.day == today ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        Image(systemName: symbol(entry.state))
                            .font(.title3)
                            .foregroundStyle(entry.state == .done || entry.day == today && entry.state == .planned ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement()
                    .accessibilityLabel("\(entry.day.text(.dateTime.weekday(.wide))), \(entry.title), \(text(entry.state))")
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
    }

    private func symbol(_ state: WeekDayStatus.State) -> String {
        switch state {
        case .done: "checkmark.circle.fill"
        case .skipped: "forward.circle"
        case .missed: "circle.dotted"
        case .planned: "circle"
        case .rest: "moon"
        }
    }
    private func text(_ state: WeekDayStatus.State) -> String {
        switch state {
        case .done: "erledigt"
        case .skipped: "übersprungen"
        case .missed: "nicht erledigt"
        case .planned: "geplant"
        case .rest: "frei"
        }
    }
}

private struct Tile<Extra: View>: View {
    let title: String, value: String, detail: String, symbol: String
    @ViewBuilder let extra: Extra
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                Label(title, systemImage: symbol).font(.subheadline).foregroundStyle(.secondary)
                Text(value).font(.title2.bold()).monospacedDigit()
                extra
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .accessibilityElement(children: .combine)
    }
}
