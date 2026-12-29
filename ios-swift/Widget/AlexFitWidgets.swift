import SwiftUI
import WidgetKit

@main
struct AlexFitWidgets: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        TrainingActivityWidget()
    }
}

// MARK: Heutige Einheit

struct TodayEntry: TimelineEntry {
    let date: Date
    /// Heute und die nächsten zwei Tage. Leer, solange AlexFit noch nichts geschrieben hat.
    let days: [WidgetSnapshot.Entry]
}

struct TodayProvider: TimelineProvider {
    private static let sample = [
        WidgetSnapshot.Entry(day: "", title: "Oberkörper", detail: "6 Übungen", symbol: "dumbbell.fill", color: nil, state: "planned"),
        WidgetSnapshot.Entry(day: "", title: "Ruhetag", detail: "Erholung eingeplant", symbol: "moon.zzz.fill", color: nil, state: "rest"),
        WidgetSnapshot.Entry(day: "", title: "Beine", detail: "6 Übungen", symbol: "dumbbell.fill", color: nil, state: "planned"),
    ]
    func placeholder(in context: Context) -> TodayEntry { TodayEntry(date: .now, days: Self.sample) }
    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        let entry = Self.entry(at: .now, WidgetSnapshot.load())
        completion(context.isPreview && entry.days.isEmpty ? placeholder(in: context) : entry)
    }
    /// Ein Eintrag pro Tag. So stimmt das Widget auch, wenn AlexFit tagelang nicht offen war.
    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let snapshot = WidgetSnapshot.load(), calendar = Calendar.current, midnight = calendar.startOfDay(for: .now)
        let entries = (0..<14).compactMap { offset -> TodayEntry? in
            guard let day = calendar.date(byAdding: .day, value: offset, to: midnight) else { return nil }
            return Self.entry(at: offset == 0 ? .now : day, snapshot)
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
    private static func entry(at date: Date, _ snapshot: WidgetSnapshot?) -> TodayEntry {
        let days = (0..<3).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: date) }.map { snapshot?.entry(on: $0) }
        return TodayEntry(date: date, days: days.first == .some(nil) ? [] : days.compactMap(\.self))
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.kind, provider: TodayProvider()) { TodayWidgetView(entry: $0) }
            .configurationDisplayName("Heute")
            .description("Dein Training für heute.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct TodayWidgetView: View {
    let entry: TodayEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let today = entry.days.first {
                if family == .systemMedium {
                    HStack(spacing: 16) {
                        main(today)
                        Rectangle().fill(Color.line).frame(width: 1)
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(Array(entry.days.dropFirst().enumerated()), id: \.offset) { offset, day in row(day, offset: offset + 1) }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    }
                } else { main(today) }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: "arrow.up.forward.app").font(.title2).foregroundStyle(.secondary)
                    Text("AlexFit öffnen").font(.headline)
                    Text("Danach steht hier dein Plan.").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .widgetURL(URL(string: "alexfit://today"))
        .containerBackground(Color.card, for: .widget)
    }

    private func main(_ day: WidgetSnapshot.Entry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Heute").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Image(systemName: day.state == "done" ? "checkmark.circle.fill" : day.symbol)
                    .font(.title3).foregroundStyle(color(day)).widgetAccentable()
            }
            Spacer(minLength: 4)
            Text(day.title).font(.system(.title2).weight(.heavy).width(.condensed)).lineLimit(3).minimumScaleFactor(0.7)
            Text(day.detail).font(.footnote).foregroundStyle(day.state == "done" ? AnyShapeStyle(Color.done) : AnyShapeStyle(.secondary)).lineLimit(2).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func row(_ day: WidgetSnapshot.Entry, offset: Int) -> some View {
        let date = Calendar.current.date(byAdding: .day, value: offset, to: entry.date) ?? entry.date
        return HStack(spacing: 8) {
            Image(systemName: day.symbol).font(.footnote).foregroundStyle(color(day)).frame(width: 20).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(offset == 1 ? "Morgen" : date.formatted(.dateTime.weekday(.wide))).font(.caption).foregroundStyle(.secondary)
                Text(day.title).font(.subheadline.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.7)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func color(_ day: WidgetSnapshot.Entry) -> Color {
        switch day.state {
        case "done": .done
        case "rest", "skipped", "paused": .secondary
        default: day.color.map { Color(hex: $0) } ?? (day.symbol == "dumbbell.fill" ? .violet : .sea)
        }
    }
}
