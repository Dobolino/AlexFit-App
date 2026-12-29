import AlexFitCore
import SwiftUI

/// Ruhige Fläche für Inhalte, bewusst ohne Glas.
struct Card<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 24))
            .contentShape(.rect)
    }
}

/// Nebeneinander, bei sehr grosser Schrift untereinander.
struct AdaptiveStack<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var size
    var spacing: CGFloat = 12
    @ViewBuilder let content: Content
    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: spacing)) : AnyLayout(HStackLayout(spacing: spacing))
        layout { content }.fixedSize(horizontal: false, vertical: true)
    }
}

extension View {
    /// Beschriftung für die wichtigsten Tasten, zusammen mindestens 60 Punkte hoch.
    func bigLabel() -> some View {
        font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 48)
    }
}

extension Day {
    /// Mittag in der Zeitzone des iPhones, nur für die Anzeige.
    func text(_ format: Date.FormatStyle) -> String {
        let parts = iso.split(separator: "-").compactMap { Int($0) }
        let date = Calendar(identifier: .gregorian).date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
        return date?.formatted(format) ?? iso
    }
}

extension String {
    /// Texte aus der Web-App in Schweizer Schreibweise.
    var swiss: String { replacing("ß", with: "ss") }
}

extension ExerciseCatalog {
    func title(_ name: String) -> String { displayName(name).swiss }
}

extension Double {
    var kg: String { "\(formatted(.number.precision(.fractionLength(0...2)))) kg" }
}
