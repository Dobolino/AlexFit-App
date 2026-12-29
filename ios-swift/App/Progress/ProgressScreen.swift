import AlexFitCore
import SwiftUI

enum ProgressDestination: Hashable { case strength(String?), body(BodyMeasure), review, check, log, photos }

struct ProgressScreen: View {
    let state: AppState
    let today: Day
    @Binding var tab: AppTab
    @State private var form: BodyFormTarget?
    @State private var showsGoal = false

    var body: some View {
        let data = state.store.data, program = data.program(today: today), phase = TrainingPlan.phase(program.phase)
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    WeightCard(data: data, setGoal: { showsGoal = true }, add: { form = .init(measure: .weight, day: today) })
                    CalendarCard(state: state, today: today, tab: $tab)
                    tiles(data)
                    links(data)
                }
                .padding(.horizontal).padding(.bottom)
            }
            .screenBackground()
            .navigationTitle("Dein Fortschritt")
            .navigationSubtitle("\(phase.label) · Woche \(min(phase.weeks, max(1, program.phaseStart.days(to: today) / 7 + 1))) von \(phase.weeks)")
            .toolbar {
                Menu("Eintragen", systemImage: "plus") {
                    Button("Gewicht", systemImage: "scalemass") { form = .init(measure: .weight, day: today) }
                    Button("Bauchumfang", systemImage: "ruler") { form = .init(measure: .waist, day: today) }
                    Button("Gewichtsziel", systemImage: "target") { showsGoal = true }
                }
            }
            .navigationDestination(for: ProgressDestination.self) { target in
                switch target {
                case .strength(let name): StrengthProgressScreen(data: state.store.data, today: today, selected: name)
                case .body(let measure): BodyScreen(state: state, today: today, measure: measure)
                case .review: WeeklyReviewScreen(data: state.store.data, today: today)
                case .check: CheckInScreen(state: state, today: today)
                case .log: TrainingLogScreen(state: state, today: today)
                case .photos: PhotosScreen(state: state, today: today)
                }
            }
        }
        .sheet(item: $form) { BodyForm(state: state, target: $0) }
        .sheet(isPresented: $showsGoal) { GoalForm(state: state) }
    }

    @ViewBuilder private func tiles(_ data: AppData) -> some View {
        let waists = data.waists, fat = data.weights.filter { $0.bodyFat != nil }.sorted { $0.date < $1.date }
        AdaptiveStack(spacing: 14) {
            NavigationLink(value: ProgressDestination.body(.waist)) {
                Tile(value: waists.last.map { BodyMeasure.waist.text($0.cm) } ?? "–", title: "Bauchumfang",
                     detail: change(waists.map { ($0.date, $0.cm) }, BodyMeasure.waist) ?? "Noch keine Messung")
            }
            NavigationLink(value: ProgressDestination.body(.bodyFat)) {
                Tile(value: fat.last.map { BodyMeasure.bodyFat.text($0.bodyFat ?? 0) } ?? "–", title: "Körperfett",
                     detail: change(fat.map { ($0.date, $0.bodyFat ?? 0) }, BodyMeasure.bodyFat) ?? "Noch keine Messung")
            }
        }
        .buttonStyle(.plain)
        let lifts = data.exerciseSeries(today: today).filter { $0.measure == .weight && $0.points.count >= 2 }.sorted { $0.points.count > $1.points.count }.prefix(2)
        if lifts.count == 2 {
            AdaptiveStack(spacing: 14) {
                ForEach(lifts) { lift in
                    let gain = lift.points.last!.value - lift.points.first!.value
                    NavigationLink(value: ProgressDestination.strength(lift.name)) {
                        Tile(value: lift.points.last!.value.kg, title: ExerciseCatalog.shared.title(lift.name),
                             detail: gain == 0 ? "Unverändert seit \(lift.points.first!.day.text(.dateTime.day().month()))" : "\(gain > 0 ? "+" : "−")\(abs(gain).kg) seit \(lift.points.first!.day.text(.dateTime.day().month()))")
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func change(_ values: [(Day, Double)], _ measure: BodyMeasure) -> String? {
        guard let first = values.first, let last = values.last else { return nil }
        guard values.count > 1 else { return "Gemessen am \(last.0.text(.dateTime.day().month()))" }
        let difference = last.1 - first.1
        return difference == 0 ? "Unverändert seit \(first.0.text(.dateTime.day().month()))" : "\(measure.signed(difference)) seit \(first.0.text(.dateTime.day().month()))"
    }

    private func links(_ data: AppData) -> some View {
        let isDue = data.isCheckInDue(today: today), photos = data[.photos].count
        return Card {
            VStack(spacing: 0) {
                link(.strength(nil), "Kraftverlauf", "Bestwerte und Sätze pro Muskelgruppe", "dumbbell")
                Divider()
                link(.body(.weight), "Körperwerte", "Gewicht, Bauchumfang, Körperfett", "scalemass")
                Divider()
                link(.review, "Wochenrückblick", "Einheiten, Minuten und Steigerungen", "calendar")
                Divider()
                link(.check, "Fortschrittscheck", isDue ? "Jetzt fällig" : "Alle 14 Tage", "checklist")
                Divider()
                link(.log, "Trainingsverlauf", "Alle Einheiten durchsuchen", "clock.arrow.circlepath")
                Divider()
                link(.photos, "Fotos", photos == 0 ? "Noch keine Fotos" : "\(photos) \(photos == 1 ? "Foto" : "Fotos")", "photo.on.rectangle")
            }
            .buttonStyle(.plain)
        }
    }
    private func link(_ target: ProgressDestination, _ title: String, _ detail: String, _ symbol: String) -> some View {
        NavigationLink(value: target) { LinkRow(title: title, detail: detail, symbol: symbol, color: .flame) }
    }
}

// MARK: Gewicht

private struct WeightCard: View {
    let data: AppData
    let setGoal: () -> Void
    let add: () -> Void

    var body: some View {
        let last = data.weights.max { $0.date < $1.date }, goal = data.weightGoal
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Gewicht").caps().foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    if let last, let goal {
                        let change = last.kg - goal.start, isCloser = abs(last.kg - goal.goal) < abs(goal.start - goal.goal)
                        Text("\(BodyMeasure.weight.signed(change)) seit Start").font(.subheadline.weight(.semibold)).foregroundStyle(isCloser ? Color.done : .secondary)
                    }
                }
                if let last {
                    NavigationLink(value: ProgressDestination.body(.weight)) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(last.kg.formatted(.number.precision(.fractionLength(1...2)))).font(.system(size: 60, weight: .black).width(.condensed)).minimumScaleFactor(0.6)
                                Text(goal.map { "kg · Ziel \($0.goal.kg)" } ?? "kg").font(.title3).foregroundStyle(.secondary)
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
                            }
                            Text("Gemessen am \(last.date.short)").font(.footnote).foregroundStyle(.secondary)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    if let goal {
                        if let fraction = goal.fraction(at: last.kg) { bar(goal, fraction) }
                    } else {
                        Button("Ziel festlegen", systemImage: "target", action: setGoal).buttonStyle(.bordered).tint(.flame)
                    }
                } else {
                    Text("Noch kein Gewicht erfasst").font(.display(.title2))
                    Button("Gewicht eintragen", systemImage: "plus", action: add).buttonStyle(.bordered).tint(.flame)
                }
            }
        }
    }

    private func bar(_ goal: WeightGoal, _ fraction: Double) -> some View {
        VStack(spacing: 8) {
            Capsule().fill(Color.inset).frame(height: 12)
                .overlay(alignment: .leading) { GeometryReader { Capsule().fill(Color.orange).frame(width: fraction == 0 ? 0 : max(12, $0.size.width * fraction)) } }
            AdaptiveStack {
                Text("Start \(goal.start.kg)")
                Spacer(minLength: 0)
                Text("\(Int((fraction * 100).rounded())) % geschafft")
                Spacer(minLength: 0)
                Text("Ziel \(goal.goal.kg)")
            }
            .font(.footnote).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
