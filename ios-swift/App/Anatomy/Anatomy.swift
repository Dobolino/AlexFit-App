import AlexFitCore
import SwiftUI

/// Muskelumrisse aus «Body Muscles» (Apache-2.0), übernommen aus der Web-App.
struct Anatomy: Decodable {
    let front: [[String]]
    let back: [[String]]
    /// Muskelgruppe → Flächen
    let regions: [String: [String]]

    static let shared: Anatomy? = Bundle.main.url(forResource: "anatomy", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Anatomy.self, from: $0) }
    static let license = Bundle.main.url(forResource: "BodyMuscles-LICENSE", withExtension: "txt")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "Lizenztext nicht gefunden."
}

struct MuscleSheet: View {
    let name: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let catalog = ExerciseCatalog.shared, muscles = catalog.muscles[name]
        let primary = muscles?.primary ?? [], secondary = (muscles?.secondary ?? []).filter { !primary.contains($0) }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let anatomy = Anatomy.shared {
                        BodyFigures(anatomy: anatomy, primary: primary, secondary: secondary)
                    }
                    legend("Hauptmuskeln", primary, opacity: 1)
                    legend("Unterstützend", secondary, opacity: 0.35)
                    if let tip = catalog.info[name]?.tip { Text(tip.swiss) }
                    NavigationLink("Umrisse: Body Muscles, © 2024 Ivan Vulović, Apache-2.0") {
                        ScrollView { Text(Anatomy.license).font(.footnote).padding() }.navigationTitle("Lizenz")
                    }
                    .font(.footnote)
                }
                .padding()
            }
            .navigationTitle(catalog.title(name))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig", role: .confirm) { dismiss() } } }
        }
        .presentationDetents([.large])
    }

    @ViewBuilder private func legend(_ title: String, _ keys: [String], opacity: Double) -> some View {
        let labels = keys.compactMap { ExerciseCatalog.shared.muscleLabels[$0] }
        if !labels.isEmpty {
            Label {
                Text("\(Text(title).fontWeight(.semibold)) · \(labels.joined(separator: ", ").swiss)")
            } icon: {
                Image(systemName: opacity == 1 ? "circle.fill" : "circle.lefthalf.striped.horizontal").foregroundStyle(.tint)
            }
        }
    }
}

/// Vorder- und Rückseite mit markierten Muskeln.
struct BodyFigures: View {
    let anatomy: Anatomy
    let primary: [String]
    var secondary: [String] = []
    var height: CGFloat = 340
    var showsTitles = true

    var body: some View {
        HStack(spacing: showsTitles ? 24 : 6) {
            BodyFigure(title: showsTitles ? "Vorne" : nil, shapes: anatomy.front, originX: 0, height: height, primary: ids(primary), secondary: ids(secondary))
            BodyFigure(title: showsTitles ? "Hinten" : nil, shapes: anatomy.back, originX: 37, height: height, primary: ids(primary), secondary: ids(secondary))
        }
        .frame(maxWidth: .infinity)
    }
    private func ids(_ keys: [String]) -> Set<String> { Set(keys.flatMap { anatomy.regions[$0] ?? [] }) }
}

extension PlanDay {
    /// Hauptmuskeln aller Übungen.
    static func muscles(of names: [String]) -> [String] {
        Array(Set(names.flatMap { ExerciseCatalog.shared.muscles[$0]?.primary ?? [] })).sorted()
    }
}

private struct BodyFigure: View {
    let title: String?
    let shapes: [[String]]
    let originX: CGFloat
    let height: CGFloat
    let primary: Set<String>
    let secondary: Set<String>

    var body: some View {
        VStack {
            Canvas { context, size in
                let scale = min(size.width / 35, size.height / 93)
                context.translateBy(x: (size.width - 35 * scale) / 2, y: 0)
                context.scaleBy(x: scale, y: scale)
                context.translateBy(x: -originX, y: 0)
                for shape in shapes where shape.count == 2 {
                    let path = Path(svg: shape[1])
                    if primary.contains(shape[0]) {
                        context.fill(path, with: .style(.tint))
                    } else if secondary.contains(shape[0]) {
                        context.fill(path, with: .style(.tint.opacity(0.35)))
                    } else {
                        context.fill(path, with: .color(Color(.systemGray4)))
                    }
                    context.stroke(path, with: .color(Color.screen), lineWidth: 0.15)
                }
            }
            .frame(height: height)
            if let title { Text(title).font(.caption).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }
}

extension Path {
    /// Liest die in den Umrissen verwendeten SVG-Befehle: M, L, H, V, C und Z, absolut und relativ.
    init(svg: String) {
        self.init()
        let tokens = svg.matches(of: /[MmLlHhVvCcZz]|[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?/).map { String($0.output) }
        var index = 0, command: Character = "M", current = CGPoint.zero, start = CGPoint.zero
        func number() -> CGFloat? {
            guard index < tokens.count, let value = Double(tokens[index]) else { return nil }
            index += 1
            return value
        }
        while index < tokens.count {
            if tokens[index].count == 1, let letter = tokens[index].first, letter.isLetter {
                command = letter
                index += 1
                if command == "Z" || command == "z" {
                    closeSubpath()
                    current = start
                    continue
                }
            }
            let base = command.isLowercase ? current : .zero
            func point() -> CGPoint? {
                guard let x = number(), let y = number() else { return nil }
                return CGPoint(x: base.x + x, y: base.y + y)
            }
            switch command.lowercased() {
            case "m":
                guard let target = point() else { return }
                move(to: target)
                (current, start) = (target, target)
                command = command == "m" ? "l" : "L"
            case "l":
                guard let target = point() else { return }
                addLine(to: target)
                current = target
            case "h":
                guard let x = number() else { return }
                current.x = base.x + x
                addLine(to: current)
            case "v":
                guard let y = number() else { return }
                current.y = base.y + y
                addLine(to: current)
            case "c":
                guard let first = point(), let second = point(), let target = point() else { return }
                addCurve(to: target, control1: first, control2: second)
                current = target
            default:
                return
            }
        }
    }
}
