import Foundation

/// Der Plan der nächsten Tage für das Widget. Enthält keine Gewichte und keine Körperdaten.
struct WidgetSnapshot: Codable, Equatable, Sendable {
    struct Entry: Codable, Equatable, Sendable {
        /// «2027-01-31»
        let day: String
        let title: String
        let detail: String
        let symbol: String
        let color: String?
        /// Geplant, läuft und so weiter, wie im Rechenpaket.
        let state: String
    }
    let days: [Entry]

    static let kind = "Heute"
    /// Gemeinsamer Ordner von App und Widget. Fehlt die Berechtigung dafür, gibt es keinen.
    static var url: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appending(path: "Widget.json")
    }
    static func load() -> WidgetSnapshot? {
        url.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Self.self, from: $0) }
    }
    func save() throws {
        guard let url = Self.url else { return }
        try JSONEncoder().encode(self).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    func entry(on date: Date, calendar: Calendar = .current) -> Entry? {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let day = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        return days.first { $0.day == day }
    }
}
