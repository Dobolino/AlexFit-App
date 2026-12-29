import Foundation
import SwiftData

/// Ein Eintrag einer Liste, zum Beispiel ein Training oder eine Messung.
/// `payload` enthält den vollständigen Eintrag im Format der Sicherung.
@Model
final class StoredRecord {
    #Index<StoredRecord>([\.kind, \.position], [\.kind, \.date])
    var kind: String
    /// Reihenfolge innerhalb der Liste
    var position: Int
    var date: String?
    @Attribute(.externalStorage) var payload: Data

    init(kind: String, position: Int, date: String?, payload: Data) {
        self.kind = kind
        self.position = position
        self.date = date
        self.payload = payload
    }
}

/// Ein ganzer Bereich, zum Beispiel Einstellungen, Plan oder die laufende Einheit.
@Model
final class StoredValue {
    @Attribute(.unique) var key: String
    var payload: Data

    init(key: String, payload: Data) {
        self.key = key
        self.payload = payload
    }
}
