import Foundation

/// Ein Kalendertag ohne Uhrzeit und Zeitzone, geschrieben als `YYYY-MM-DD`.
public struct Day: Hashable, Comparable, Sendable {
    /// Tage seit dem 1. Januar 1970.
    public let number: Int

    public init(number: Int) { self.number = number }

    public init?(_ iso: String) {
        let bytes = Array(iso.utf8)
        guard bytes.count == 10, bytes[4] == 45, bytes[7] == 45 else { return nil }
        func value(_ range: Range<Int>) -> Int? {
            bytes[range].reduce(Optional(0)) { sum, byte in
                guard let sum, (48...57).contains(byte) else { return nil }
                return sum * 10 + Int(byte) - 48
            }
        }
        guard let year = value(0..<4), let month = value(5..<7), let day = value(8..<10),
              (1...12).contains(month), day >= 1, day <= Self.length(month: month, year: year)
        else { return nil }
        number = Self.number(year: year, month: month, day: day)
    }

    /// Der Tag, der gerade in der angegebenen Zeitzone gilt.
    public init(_ date: Date, timeZone: TimeZone = .current) {
        let seconds = date.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: date))
        number = Int((seconds / 86_400).rounded(.down))
    }

    public var iso: String {
        let (year, month, day) = components
        func pad(_ value: Int, _ width: Int) -> String {
            let text = String(value)
            return String(repeating: "0", count: max(0, width - text.count)) + text
        }
        return "\(pad(year, 4))-\(pad(month, 2))-\(pad(day, 2))"
    }

    /// 0 = Sonntag … 6 = Samstag, wie in der Web-App.
    public var weekday: Int { ((number + 4) % 7 + 7) % 7 }
    public var monday: Day { self + -((weekday + 6) % 7) }
    /// `YYYY-MM`
    public var monthKey: String { String(iso.prefix(7)) }

    public var firstOfMonth: Day { self + (1 - components.day) }
    public var daysInMonth: Int { Self.length(month: components.month, year: components.year) }
    /// Der Erste eines früheren oder späteren Monats.
    public func month(adding months: Int) -> Day {
        let parts = components, index = parts.year * 12 + parts.month - 1 + months
        return Day(number: Self.number(year: index / 12, month: index % 12 + 1, day: 1))
    }

    public static func + (day: Day, days: Int) -> Day { Day(number: day.number + days) }
    public static func < (lhs: Day, rhs: Day) -> Bool { lhs.number < rhs.number }
    /// Anzahl Tage von `self` bis `other`.
    public func days(to other: Day) -> Int { other.number - number }

    // Gregorianischer Kalender ohne Foundation, damit Zeitzone und Sommerzeit keine Rolle spielen.
    private static func length(month: Int, year: Int) -> Int {
        switch month {
        case 2: year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }

    private static func number(year: Int, month: Int, day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        return era * 146_097 + yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear - 719_468
    }

    private var components: (year: Int, month: Int, day: Int) {
        let z = number + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let dayOfEra = z - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let shifted = (5 * dayOfYear + 2) / 153
        let month = shifted < 10 ? shifted + 3 : shifted - 9
        return (yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month, dayOfYear - (153 * shifted + 2) / 5 + 1)
    }
}

extension Day: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let day = Day(text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Ungültiges Datum: \(text)")
        }
        self = day
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(iso)
    }
}
