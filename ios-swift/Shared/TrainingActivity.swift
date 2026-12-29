import ActivityKit
import AppIntents
import Foundation

/// Tasten in der Live-Aktivität.
enum ActivityAction: String, Codable, Hashable, Sendable {
    case completeSet, extendRest, skipRest, pauseCardio, resumeCardio

    var title: String {
        switch self {
        case .completeSet: "Satz erledigt"
        case .extendRest: "+30 s"
        case .skipRest: "Weiter"
        case .pauseCardio: "Pause"
        case .resumeCardio: "Fortsetzen"
        }
    }
    var symbol: String? {
        switch self {
        case .completeSet: "checkmark"
        case .extendRest: nil
        case .skipRest: "forward.end.fill"
        case .pauseCardio: "pause.fill"
        case .resumeCardio: "play.fill"
        }
    }
}

/// Laufendes Training auf Sperrbildschirm und Dynamic Island.
struct TrainingActivity: ActivityAttributes {
    enum Kind: String, Codable, Hashable, Sendable { case strength, cardio }
    enum Clock: Codable, Hashable, Sendable {
        case down(ClosedRange<Date>), up(Date), still(String)
    }
    /// Ein vollständiges Bild der Anzeige.
    struct Face: Codable, Hashable, Sendable {
        var label: String
        var title: String
        var detail: String
        var clock: Clock
        var actions: [ActivityAction] = []
        /// Pause oder Erholung, mit eigener Farbe.
        var isRest = false
    }
    struct ContentState: Codable, Hashable, Sendable {
        var now: Face
        /// Gilt nach dem Ende der Restzeit, auch wenn die App nicht läuft.
        var later: Face?
        var changesAt: Date?
    }

    /// Kennung der Einheit
    let id: String
    let kind: Kind
    let symbol: String
}

/// Führt eine Taste der Live-Aktivität in der App aus.
struct ActivityActionIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Taste der Live-Aktivität"
    static let isDiscoverable = false

    /// Setzt die App beim Start. Im Widget bleibt sie leer.
    @MainActor static var perform: @MainActor @Sendable (ActivityAction) async -> Void = { _ in }

    @Parameter(title: "Taste") var action: String
    init() {}
    init(_ action: ActivityAction) { self.action = action.rawValue }

    func perform() async throws -> some IntentResult {
        if let action = ActivityAction(rawValue: action) { await Self.perform(action) }
        return .result()
    }
}
