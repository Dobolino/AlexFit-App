import AlexFitCore
import SwiftUI

extension Color {
    /// Farben für helle und dunkle Darstellung.
    private init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { UIColor(rgb: $0.userInterfaceStyle == .dark ? dark : light) })
    }
    init(hex: String) { self.init(uiColor: UIColor(rgb: UInt32(hex.dropFirst(), radix: 16) ?? 0x3B82F6)) }

    static let screen = Color(light: 0xF2F2F7, dark: 0x080B10)
    static let card = Color(light: 0xFFFFFF, dark: 0x0F1219)
    static let inset = Color(light: 0xE8E9F0, dark: 0x151B27)
    static let line = Color(light: 0xE2E4EA, dark: 0x252D3D)
    static let gold = Color(light: 0x946200, dark: 0xFBBF24)
    static let flame = Color(light: 0xC2410C, dark: 0xFB923C)
    static let done = Color(light: 0x15803D, dark: 0x4ADE80)
    static let onBright = Color(light: 0xFFFFFF, dark: 0x080B10)
    /// Kräftiges Türkis, auch als Text und Linie gut lesbar.
    static let sea = Color(light: 0x0F766E, dark: 0x2DD4BF)
    /// Das Systemviolett wirkt fast wie Magenta. Dieses ist klar violett und in beiden Darstellungen gut lesbar.
    static let violet = Color(light: 0x6E3DEB, dark: 0x946BFF)
}

private extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(red: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
}

extension Font {
    /// Schmale, kräftige Titel und Zahlen.
    static func display(_ style: Font.TextStyle) -> Font { .system(style).weight(.heavy).width(.condensed) }
}

/// Listen und Formulare in den Farben der Karten.
private struct OnBright: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    func body(content: Content) -> some View {
        if isEnabled { content.foregroundStyle(Color.onBright) } else { content }
    }
}

struct ThemedForm<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View { Form { Group { content }.listRowBackground(Color.card) }.screenBackground() }
}
struct ThemedList<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View { List { Group { content }.listRowBackground(Color.card) }.screenBackground() }
}

struct Chip: View {
    let text: String
    var symbol: String?
    var isAccent = false
    init(_ text: String, symbol: String? = nil, isAccent: Bool = false) { self.text = text; self.symbol = symbol; self.isAccent = isAccent }
    var body: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
            Text(text)
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(isAccent ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(isAccent ? AnyShapeStyle(.tint.opacity(0.14)) : AnyShapeStyle(Color.inset), in: .rect(cornerRadius: 10))
    }
}

/// Bricht Kinder in mehrere Zeilen um.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? rows.map(\.frame.maxX).max() ?? 0, height: rows.map(\.frame.maxY).max() ?? 0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for item in arrange(subviews, width: bounds.width) {
            subviews[item.index].place(at: CGPoint(x: bounds.minX + item.frame.minX, y: bounds.minY + item.frame.minY), proposal: ProposedViewSize(item.frame.size))
        }
    }
    private func arrange(_ subviews: Subviews, width: CGFloat) -> [(index: Int, frame: CGRect)] {
        var result: [(Int, CGRect)] = [], x: CGFloat = 0, y: CGFloat = 0, height: CGFloat = 0
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + size.width > width { (x, y, height) = (0, y + height + spacing, 0) }
            result.append((index, CGRect(origin: CGPoint(x: x, y: y), size: size)))
            x += size.width + spacing
            height = max(height, size.height)
        }
        return result
    }
}

/// Zeile mit farbigem Streifen für einen Trainingstag.
struct DayRow<Trailing: View>: View {
    let caption: String, title: String, detail: String
    let color: Color
    @ViewBuilder let trailing: Trailing
    var body: some View {
        HStack(spacing: 12) {
            Capsule().fill(color).frame(width: 5).padding(.vertical, 2).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(caption).caps().foregroundStyle(.secondary)
                Text(title).font(.display(.title3))
                if !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            trailing
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Zeile, die einen weiteren Bildschirm öffnet.
struct LinkRow: View {
    let title: String, detail: String, symbol: String
    var color: Color = .accentColor
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.title3).foregroundStyle(color).frame(minWidth: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                if !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
        }
        .padding(.vertical, 10)
        .contentShape(.rect)
    }
}

/// Fläche für Inhalte.
struct Card<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .surface(radius: 24)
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
        font(.title3.weight(.bold).width(.condensed)).frame(maxWidth: .infinity, minHeight: 48)
    }
    /// Schrift auf Türkis und Orange: hell weiss, dunkel fast schwarz. Weiss wäre auf den hellen Tönen kaum lesbar.
    func onBright() -> some View { modifier(OnBright()) }
    /// Fläche mit feinem Rand, bewusst ohne Glas.
    func surface(_ color: Color = .card, radius: CGFloat = 16, border: Color = .line) -> some View {
        background(color, in: .rect(cornerRadius: radius))
            .overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(border) }
    }
    /// Ruhiger Hintergrund eines Bildschirms, auch hinter Listen.
    func screenBackground() -> some View { scrollContentBackground(.hidden).background(Color.screen.ignoresSafeArea()) }
    /// Feste Leiste für die Haupttasten. Deckend, damit kein Text durch die Tasten scheint.
    func actionBar(isHidden: Bool = false, @ViewBuilder _ content: () -> some View) -> some View {
        let content = content()
        return safeAreaInset(edge: .bottom, spacing: 0) {
            if !isHidden {
                content
                    .buttonBorderShape(.roundedRectangle(radius: 18))
                    .padding(.horizontal).padding(.top, 12).padding(.bottom, 8)
                    .frame(maxWidth: .infinity)
                    .background(Color.screen.ignoresSafeArea())
                    .overlay(alignment: .top) { Rectangle().fill(Color.line).frame(height: 1) }
            }
        }
    }
    /// Kleine Überschrift in Grossbuchstaben.
    func caps() -> some View {
        font(.footnote.weight(.heavy).width(.condensed)).tracking(1.2).textCase(.uppercase)
    }
    func problemAlert(_ title: String, _ problem: Binding<String?>) -> some View {
        alert(title, isPresented: Binding(get: { problem.wrappedValue != nil }, set: { if !$0 { problem.wrappedValue = nil } })) {
            Button("OK") {}
        } message: { Text(problem.wrappedValue ?? "") }
    }
}

extension Day {
    /// Mittag in der Zeitzone des iPhones, nur für Anzeige und Datumswahl.
    var noon: Date {
        let parts = iso.split(separator: "-").compactMap { Int($0) }
        return Calendar(identifier: .gregorian).date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)) ?? .now
    }
    func text(_ format: Date.FormatStyle) -> String { noon.formatted(format) }
    /// «Di, 5. Januar»
    var short: String { text(.dateTime.weekday(.abbreviated).day().month(.wide)) }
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
