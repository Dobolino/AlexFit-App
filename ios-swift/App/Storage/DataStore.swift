import AlexFitCore
import Foundation
import Observation
import SwiftData

/// Einziger Zugang zu den gespeicherten Daten. Jede Änderung liegt sofort auf dem iPhone.
@MainActor
@Observable
final class DataStore {
    private(set) var data: AppData
    @ObservationIgnored private let context: ModelContext
    /// Läuft nach jeder gespeicherten Änderung, auch wenn kein Bildschirm offen ist.
    @ObservationIgnored var didChange: () -> Void = {}

    /// Öffnet den Speicher. Bei einem Fehler wird nichts gelöscht oder überschrieben.
    init(url: URL, today: Day = Day(.now)) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let container = try ModelContainer(for: StoredRecord.self, StoredValue.self, configurations: ModelConfiguration(url: url, cloudKitDatabase: .none))
        context = ModelContext(container)
        context.autosaveEnabled = false

        var values: [String: JSONValue] = [:]
        for value in try context.fetch(FetchDescriptor<StoredValue>()) { values[value.key] = try JSONValue(data: value.payload) }
        guard !values.isEmpty else {
            data = AppData(values: [:])
            try update { $0 = AppData(startingOn: today) }
            return
        }
        for kind in RecordKind.allCases {
            values[kind.rawValue] = .array(try Self.records(kind, in: context).map { try JSONValue(data: $0.payload) })
        }
        data = AppData(values: values)
    }

    static var defaultURL: URL { URL.applicationSupportDirectory.appending(path: "AlexFit/AlexFit.store") }

    /// Ändert die Daten und speichert sie in einem Schritt. Bei einem Fehler bleibt alles beim Alten.
    func update(_ change: (inout AppData) throws -> Void) throws {
        var new = data
        try change(&new)
        do {
            for key in Set(new.values.keys).union(data.values.keys) where new.values[key] != data.values[key] {
                if let kind = RecordKind(rawValue: key) {
                    try write(new[kind], old: data[kind], kind: kind)
                } else {
                    try write(new.values[key], key: key)
                }
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        data = new
        didChange()
    }

    private static func records(_ kind: RecordKind, in context: ModelContext) throws -> [StoredRecord] {
        let name = kind.rawValue
        return try context.fetch(FetchDescriptor(predicate: #Predicate { $0.kind == name }, sortBy: [SortDescriptor(\.position)]))
    }

    private func write(_ entries: [JSONValue], old: [JSONValue], kind: RecordKind) throws {
        let stored = try Self.records(kind, in: context)
        for (index, entry) in entries.enumerated() {
            if index < stored.count {
                guard index >= old.count || old[index] != entry else { continue }
                stored[index].date = entry["date"]?.string
                stored[index].payload = try entry.data()
            } else {
                context.insert(StoredRecord(kind: kind.rawValue, position: index, date: entry["date"]?.string, payload: try entry.data()))
            }
        }
        for surplus in stored.dropFirst(entries.count) { context.delete(surplus) }
    }

    private func write(_ value: JSONValue?, key: String) throws {
        let stored = try context.fetch(FetchDescriptor<StoredValue>(predicate: #Predicate { $0.key == key })).first
        switch (value, stored) {
        case (let value?, let stored?): stored.payload = try value.data()
        case (let value?, nil): context.insert(StoredValue(key: key, payload: try value.data()))
        case (nil, let stored?): context.delete(stored)
        case (nil, nil): break
        }
    }
}
