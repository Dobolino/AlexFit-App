import AlexFitCore
import SwiftUI

/// Monatskalender. Vergangene Tage ohne Training bleiben neutral.
struct CalendarCard: View {
    let state: AppState
    let today: Day
    @Binding var tab: AppTab
    @State private var month: Day?
    @State private var selected: Day?
    @State private var opened: LogEntry?

    private var phase: PhaseID { state.store.data.program(today: today).phase }

    var body: some View {
        let data = state.store.data, first = (month ?? today).firstOfMonth, days = data.calendarMonth(of: first, today: today), totals = data.totals(inMonthOf: first)
        let current = days.first { $0.day == selected } ?? days.first { $0.day == today }
        let count = totals.strength + totals.cardio
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 4) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(first.text(.dateTime.month(.wide).year())).font(.display(.title2))
                        Text("\(count) \(count == 1 ? "Training" : "Trainings") · \(Int(totals.minutes.rounded())) Min.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 0)
                    arrow("Vorheriger Monat", "chevron.left", first.month(adding: -1))
                    arrow("Nächster Monat", "chevron.right", first.month(adding: 1))
                }
                grid(days, current)
                if let current { detail(current, data) } else {
                    Button("Zurück zu heute") { select(today) }.font(.subheadline)
                }
                legend(days)
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        }
        .sheet(item: $opened) { entry in
            NavigationStack {
                LogDetailScreen(state: state, entry: entry)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button(role: .confirm) { opened = nil } label: { Text("Fertig").onBright() } } }
            }
        }
    }

    private func arrow(_ title: String, _ symbol: String, _ target: Day) -> some View {
        Button(title, systemImage: symbol) { month = target; selected = nil }.labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
    }
    private func select(_ day: Day) { month = day.firstOfMonth; selected = day }

    private func grid(_ days: [CalendarDay], _ current: CalendarDay?) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 7), spacing: 5) {
            ForEach(["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"], id: \.self) { Text($0).caps().foregroundStyle(.secondary).accessibilityHidden(true) }
            // Leere Felder bis zum ersten Wochentag.
            ForEach(0..<days[0].day.monday.days(to: days[0].day), id: \.self) { Color.clear.frame(height: 1).id("leer-\($0)").accessibilityHidden(true) }
            ForEach(days) { cell($0, isSelected: $0.day == current?.day) }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func cell(_ item: CalendarDay, isSelected: Bool) -> some View {
        let color = color(item), isDone = switch item.state { case .strength, .cardio: true; default: false }
        let hasBoth = item.hasCardio && isDone && item.state != .cardio
        return Button { selected = item.day } label: {
            VStack(spacing: 4) {
                Text("\(Int(item.day.iso.suffix(2)) ?? 0)").font(.headline.weight(isDone || item.day == today ? .bold : .regular)).foregroundStyle(isDone || item.day == today ? .primary : .secondary)
                HStack(spacing: 3) {
                    Capsule().fill(color ?? .clear).frame(width: hasBoth ? 9 : 18, height: 4)
                    if hasBoth { Capsule().fill(Color.sea).frame(width: 9, height: 4) }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(isDone ? (color ?? .clear).opacity(0.2) : .clear, in: .rect(cornerRadius: 12))
            .overlay {
                if item.state == .planned { RoundedRectangle(cornerRadius: 12).strokeBorder(.secondary.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 3])) }
                if item.day == today { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.flame, lineWidth: 2) }
                if isSelected { RoundedRectangle(cornerRadius: 14).strokeBorder(.primary, lineWidth: 2).padding(-2.5) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(item.day.text(.dateTime.weekday(.wide).day().month(.wide))), \(stateText(item))")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func color(_ item: CalendarDay) -> Color? {
        switch item.state {
        case .strength(let id): id.flatMap { TrainingPlan.phase(phase).day($0) }.map { Color(hex: $0.color) } ?? .violet
        case .cardio: .sea
        case .planned: TrainingPlan.phase(phase).day(item.planned).flatMap { $0.isFlexibleCardio ? nil : Color(hex: $0.color) } ?? .sea
        case .skipped, .open: nil
        }
    }
    private func stateText(_ item: CalendarDay) -> String {
        switch item.state {
        case .strength(let id): "Trainiert" + (id.flatMap { TrainingPlan.phase(phase).day($0) }.map { ": \($0.name.swiss)" } ?? "") + (item.hasCardio ? ", dazu Cardio" : "")
        case .cardio: "Cardio erledigt"
        case .skipped: "Übersprungen"
        case .planned: "Geplant: \(TrainingPlan.title(item.planned, in: phase).swiss)"
        case .open: "Kein Eintrag"
        }
    }

    private func detail(_ item: CalendarDay, _ data: AppData) -> some View {
        let entries = data.trainingLog(today: today).filter { $0.date == item.day }
        let weight = data.weights.last { $0.date == item.day }, waist = data.waists.last { $0.date == item.day }, recovery = data.recovery.last { $0.date == item.day }
        let values = [weight.map { "Gewicht \($0.kg.kg)" }, waist.map { "Bauchumfang \(BodyMeasure.waist.text($0.cm))" }, recovery.map { "Erholung \($0.score.formatted()) von 5" }].compactMap { $0 }
        return VStack(alignment: .leading, spacing: 10) {
            DayRow(caption: item.day.text(.dateTime.weekday(.wide).day().month(.wide)), title: stateText(item), detail: values.joined(separator: " · "), color: color(item) ?? .line) {
                if item.day == today { Button("Heute") { tab = .today }.buttonStyle(.borderedProminent).tint(.blue) }
            }
            ForEach(entries) { entry in
                Divider()
                Button { opened = entry } label: { LogRow(entry: entry, showsDate: false) }.buttonStyle(.plain)
            }
        }
        .padding(12).background(Color.inset, in: .rect(cornerRadius: 16))
    }

    private func legend(_ days: [CalendarDay]) -> some View {
        FlowLayout(spacing: 12) {
            ForEach(TrainingPlan.phase(phase).days.filter { !$0.isFlexibleCardio }, id: \.id) { swatch($0.name.swiss, Color(hex: $0.color)) }
            swatch("Cardio", .sea)
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 3).strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1, dash: [3, 2])).frame(width: 12, height: 12)
                Text("Geplant")
            }
        }
        .font(.footnote).foregroundStyle(.secondary).accessibilityHidden(true)
    }
    private func swatch(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 6) { RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 12, height: 12); Text(title) }
    }
}
