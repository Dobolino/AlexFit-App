import AlexFitCore
import CryptoKit
import Foundation
import Observation

/// Import, Rückgängig und Export.
@MainActor
@Observable
final class BackupCenter {
    /// Stand vor dem letzten Import.
    struct UndoPoint: Codable, Sendable {
        let importedAt: Date
        /// Prüfsumme des Bestands direkt nach dem Import
        let fingerprint: String
        /// Vollständige Sicherung vor dem Import
        let backup: JSONValue
    }

    private(set) var undoPoint: UndoPoint?
    @ObservationIgnored let store: DataStore
    /// Läuft direkt nach einem Import und nach dem Rückgängigmachen.
    @ObservationIgnored var didReplaceData: () -> Void = {}
    @ObservationIgnored private let undoURL: URL

    init(store: DataStore, directory: URL) {
        self.store = store
        undoURL = directory.appending(path: "VorImport.json")
        undoPoint = try? JSONDecoder().decode(UndoPoint.self, from: Data(contentsOf: undoURL))
    }

    /// Liest und prüft eine ausgewählte Datei. Gespeichert wird dabei nichts.
    nonisolated static func read(_ url: URL) async throws -> Backup {
        try await Task.detached {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            return try Backup(file: Data(contentsOf: url))
        }.value
    }

    func plan(_ backup: Backup, mode: ImportMode, today: Day = Day(.now)) -> ImportPlan {
        ImportPlan(backup, into: store.data, mode: mode, today: today)
    }

    /// Legt zuerst den bisherigen Stand ab und speichert dann den Import.
    func apply(_ plan: ImportPlan, now: Date = .now) throws {
        let point = UndoPoint(importedAt: now, fingerprint: try Self.fingerprint(plan.result),
                              backup: .object(store.data.values))
        let previous = try? Data(contentsOf: undoURL)
        try JSONEncoder().encode(point).write(to: undoURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        do {
            try store.update { $0 = plan.result }
        } catch {
            if let previous { try? previous.write(to: undoURL, options: .atomic) } else { try? FileManager.default.removeItem(at: undoURL) }
            throw error
        }
        undoPoint = point
        didReplaceData()
    }

    /// Ob seit dem Import etwas geändert wurde, das beim Rückgängigmachen verloren ginge.
    var hasChangesSinceImport: Bool {
        guard let undoPoint else { return false }
        return (try? Self.fingerprint(store.data)) != undoPoint.fingerprint
    }

    /// Stellt genau den Stand vor dem Import wieder her.
    func undo() throws {
        guard let undoPoint, let values = undoPoint.backup.object else { return }
        try store.update { $0 = AppData(values: values) }
        try? FileManager.default.removeItem(at: undoURL)
        self.undoPoint = nil
        didReplaceData()
    }

    func exportFile(now: Date = .now) throws -> Data { try Backup.file(for: store.data, exportedAt: now) }

    static func fileName(for day: Day) -> String { "AlexFit_Backup_\(day.iso).json" }

    /// Merkt sich das Datum, sobald die Datei wirklich gesichert ist.
    func markExported(on day: Day = Day(.now)) throws {
        try store.update { $0.meta["lastBackup"] = .string(day.iso) }
    }

    private static func fingerprint(_ data: AppData) throws -> String {
        var data = data
        data.meta["lastBackup"] = nil
        return SHA256.hash(data: try JSONValue.object(data.values).data()).map { String(format: "%02x", $0) }.joined()
    }
}
