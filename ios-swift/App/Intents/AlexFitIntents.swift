import AlexFitCore
import AppIntents
import Foundation

/// Grund, warum ein Kurzbefehl nicht ging. Siri liest den Text vor.
struct IntentProblem: Error, CustomLocalizedStringResourceConvertible {
    let text: String
    var localizedStringResource: LocalizedStringResource { "\(text)" }
}

struct StartWorkoutIntent: AppIntent {
    static let title: LocalizedStringResource = "Training starten"
    static let description = IntentDescription("Startet das Training, das heute geplant ist, oder öffnet das laufende.")
    static let supportedModes: IntentModes = .foreground

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let state = AppState.current else { throw IntentProblem(text: "Deine Daten sind gerade nicht lesbar.") }
        return .result(dialog: "\(try Self.start(state, today: Day(.now)))")
    }

    /// Gleiche Regeln wie der Knopf unter «Heute», samt Sperren bei Beschwerden.
    @MainActor static func start(_ state: AppState, today: Day) throws -> String {
        let focus = state.store.data.todayFocus(on: today)
        switch focus.state {
        case .workoutRunning:
            state.workout.isPresented = true
            return "Dein Training läuft schon."
        case .cardioRunning:
            state.navigation.tab = .cardio
            return "Deine Cardioeinheit läuft schon."
        case .cardioPlanned:
            state.navigation.tab = .cardio
            return "Heute steht \(focus.title) auf dem Plan. Wähle die Einstellungen und starte."
        case .rest:
            state.navigation.tab = .today
            return "Heute ist Ruhetag."
        case .done:
            state.navigation.tab = .today
            return "Dein Training von heute ist schon erledigt."
        case .ready(let dayID):
            if let problem = state.workout.start(dayID: dayID, today: today) {
                state.navigation.tab = .today
                throw IntentProblem(text: problem)
            }
            return "\(focus.title) gestartet."
        }
    }
}

struct LogWeightIntent: AppIntent {
    static let title: LocalizedStringResource = "Gewicht eintragen"
    static let description = IntentDescription("Speichert dein Körpergewicht für heute in AlexFit.")
    /// Körperdaten nur bei entsperrtem iPhone.
    static let authenticationPolicy = IntentAuthenticationPolicy.requiresAuthentication

    // Bewusst eine Zahl: Mit Einheit schlägt «Kurzbefehle» Gramm vor.
    @Parameter(title: "Gewicht", requestValueDialog: "Wie viele Kilogramm wiegst du?")
    var weight: Double

    static var parameterSummary: some ParameterSummary { Summary("Trage \(\.$weight) kg für heute ein") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let state = AppState.current else { throw IntentProblem(text: "Deine Daten sind gerade nicht lesbar.") }
        let kg = Self.rounded(weight), today = Day(.now)
        try Self.check(kg)
        if let old = state.store.data.weights.last(where: { $0.date == today }), old.kg != kg {
            try await requestConfirmation(dialog: "Für heute stehen schon \(old.kg.kg). Durch \(kg.kg) ersetzen?")
        }
        try Self.save(kg, in: state, today: today, now: .now)
        return .result(dialog: "\(kg.kg) für heute eingetragen.")
    }

    static func rounded(_ kg: Double) -> Double { (kg * 100).rounded() / 100 }
    static func check(_ kg: Double) throws {
        guard WeightEntry.validKg.contains(kg) else { throw IntentProblem(text: BodyError.weight.rawValue) }
    }
    /// Körperfett und Notiz von heute bleiben erhalten.
    @MainActor static func save(_ kg: Double, in state: AppState, today: Day, now: Date) throws {
        try check(kg)
        let data = state.store.data, old = data.weights.last { $0.date == today }
        if let problem = state.change({ try $0.saveWeight(WeightEntry(date: today, kg: kg, bodyFat: old?.bodyFat), note: data.weightNote(on: today), at: now) }) {
            throw IntentProblem(text: problem)
        }
    }
}

struct AlexFitShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartWorkoutIntent(), phrases: [
            "Starte mein Training mit \(.applicationName)",
            "Training starten mit \(.applicationName)",
            "Starte \(.applicationName)-Training",
        ], shortTitle: "Training starten", systemImageName: "dumbbell.fill")
        AppShortcut(intent: LogWeightIntent(), phrases: [
            "Trage mein Gewicht in \(.applicationName) ein",
            "Gewicht eintragen mit \(.applicationName)",
            "Neues Gewicht in \(.applicationName)",
        ], shortTitle: "Gewicht eintragen", systemImageName: "scalemass.fill")
    }
}
