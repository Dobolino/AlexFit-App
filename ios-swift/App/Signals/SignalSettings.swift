import Foundation

/// Einstellungen für Mitteilungen. Sie gelten nur für dieses iPhone und stehen nicht in der Sicherung.
struct SignalSettings: Codable, Equatable {
    enum Rest: String, Codable, CaseIterable, Sendable {
        case off, notification, alarm
        var title: String {
            switch self {
            case .off: "Aus"
            case .notification: "Mitteilung"
            case .alarm: "Wecker"
            }
        }
    }
    /// Minuten seit Mitternacht pro Wochentag, 0 = Sonntag. Fehlt ein Tag, ist die Erinnerung aus.
    var reminders: [Int: Int] = [:]
    /// Zuletzt gewählte Zeit, auch wenn der Tag gerade aus ist.
    var times: [Int: Int] = [:]
    var rest = Rest.off
    /// Ob über das Signal für die Satzpause schon entschieden wurde.
    var hasChosenRest = false
    var intervals = false
    var showsActivity = true
    /// Trainingssitzung, damit die Live-Aktivität auch gesperrt weiterschaltet.
    var staysAwake = false

    /// Vorschlag der Web-App
    static let defaultMinute = 18 * 60
    func time(on weekday: Int) -> Int { times[weekday] ?? Self.defaultMinute }
}
