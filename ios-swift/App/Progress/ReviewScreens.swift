import AlexFitCore
import SwiftUI

struct WeeklyReviewScreen: View {
    let data: AppData
    let today: Day
    @State private var offset = 0

    var body: some View {
        let monday = today.monday + offset * 7
        let review = WeeklyReview(weekOf: monday, history: data.workouts, cardio: data.cardio, changes: data.schedule.changes)
        ScrollView {
            VStack(spacing: 14) {
                HStack {
                    Button("Vorherige Woche", systemImage: "chevron.left") { offset -= 1 }
                    Spacer()
                    VStack(spacing: 2) {
                        Text(offset == 0 ? "Diese Woche" : offset == -1 ? "Letzte Woche" : "Woche vom").caps().foregroundStyle(.secondary)
                        Text("\(monday.text(.dateTime.day().month())) – \((monday + 6).text(.dateTime.day().month().year()))").font(.headline)
                    }
                    .accessibilityElement(children: .combine)
                    Spacer()
                    Button("Nächste Woche", systemImage: "chevron.right") { offset += 1 }.disabled(offset == 0)
                }
                .labelStyle(.iconOnly).buttonStyle(.bordered).buttonBorderShape(.circle).controlSize(.large)
                AdaptiveStack(spacing: 10) {
                    Tile(value: "\(review.workouts)", title: "Krafttraining")
                    Tile(value: "\(review.cardioEntries)", title: "Cardio")
                }
                AdaptiveStack(spacing: 10) {
                    Tile(value: "\(Int(review.minutes.rounded()))", title: "Kraftminuten", detail: "Aufgezeichnet, ohne Cardio")
                    Tile(value: "\(review.moves)", title: "Verschoben", detail: "Kein Misserfolg")
                }
                Card {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Mehr Gewicht als in der Vorwoche").caps().foregroundStyle(.secondary)
                        if review.gains.isEmpty {
                            Text("Keine vergleichbare Laststeigerung zur Vorwoche erfasst. Technik, Wiederholungen und Erholung zählen ebenfalls.")
                        } else {
                            ForEach(review.gains, id: \.exercise) { gain in
                                HStack(alignment: .firstTextBaseline) {
                                    Text(ExerciseCatalog.shared.title(gain.exercise))
                                    Spacer(minLength: 12)
                                    Text("\(gain.before.formatted()) → \(gain.after.kg)").fontWeight(.semibold)
                                }
                                .accessibilityElement(children: .combine)
                            }
                            Text("Ein höheres Gewicht allein ist noch kein Beleg für bessere Ausführung oder eine Empfehlung zur weiteren Steigerung.").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding()
        }
        .screenBackground()
        .navigationTitle("Wochenrückblick").navigationBarTitleDisplayMode(.inline)
    }
}

/// Alle 14 Tage: Trend festhalten und bei Bedarf einen Bericht teilen.
struct CheckInScreen: View {
    let state: AppState
    let today: Day
    @State private var form: BodyFormTarget?
    @State private var problem: String?

    var body: some View {
        let data = state.store.data, trend = WeightTrend(data.weights, until: today), last = data.checkInDays.max(), isDue = data.isCheckInDue(today: today)
        ScrollView {
            VStack(spacing: 14) {
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(isDue ? "Dein Check ist fällig" : "Check erledigt").font(.display(.title2))
                        Text(last.map { "Zuletzt am \($0.short)" + (isDue ? "." : ". Der nächste ist am \(($0 + ProgressCheck.intervalDays).short) fällig.") } ?? "Noch kein Check festgehalten.").foregroundStyle(.secondary)
                    }
                }
                Card {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Gewichtstrend").caps().foregroundStyle(.secondary)
                        row("Letzte 7 Tage", trend.current, trend.currentCount)
                        Divider()
                        row("7 Tage davor", trend.previous, trend.previousCount)
                        if trend.isReady, let change = trend.change {
                            Divider()
                            LabeledContent("Veränderung") { Text("\(BodyMeasure.weight.signed(change)) pro Woche").fontWeight(.semibold).foregroundStyle(.primary) }
                        }
                        Text(trend.isReady ? "Gewichtstrend gemeinsam mit Bauchumfang, Kraft und Erholung beurteilen. Einzelwerte sind keine Bewertung deines Trainings."
                             : BodyError.tooFewWeights.rawValue).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Card {
                    VStack(spacing: 0) {
                        Button { form = .init(measure: .weight, day: today) } label: { LinkRow(title: "Gewicht eintragen", detail: "", symbol: "scalemass", color: .flame) }
                        Divider()
                        Button { form = .init(measure: .waist, day: today) } label: {
                            LinkRow(title: "Bauchumfang eintragen", detail: data.waists.last.map { "Zuletzt \(BodyMeasure.waist.text($0.cm)) am \($0.date.text(.dateTime.day().month()))" } ?? "Noch keine Messung", symbol: "ruler", color: .flame)
                        }
                        Divider()
                        ShareLink(item: data.coachReport(today: today) { ExerciseCatalog.shared.title($0) }) {
                            LinkRow(title: "Bericht teilen", detail: "Text mit Trends, Training, Erholung und Beschwerden", symbol: "square.and.arrow.up", color: .flame)
                        }
                    }
                    .buttonStyle(.plain)
                }
                Text("Der Bericht enthält Gesundheitsangaben. Er verlässt das iPhone nur, wenn du ihn selbst teilst.").font(.footnote).foregroundStyle(.secondary)
            }
            .padding()
        }
        .screenBackground()
        .navigationTitle("Fortschrittscheck").navigationBarTitleDisplayMode(.inline)
        .actionBar {
            Button { problem = state.change { try $0.completeCheckIn(today: today) } } label: { Label(last == today ? "Heute festgehalten" : "Check festhalten", systemImage: "checkmark").bigLabel().onBright() }
                .buttonStyle(.borderedProminent).tint(.flame).disabled(!trend.isReady || last == today)
        }
        .sheet(item: $form) { BodyForm(state: state, target: $0) }
        .problemAlert("Nicht gespeichert", $problem)
    }

    private func row(_ title: String, _ value: Double?, _ count: Int) -> some View {
        LabeledContent(title) {
            VStack(alignment: .trailing) {
                Text(value.map(BodyMeasure.weight.text) ?? "Keine Messung").fontWeight(.semibold).foregroundStyle(.primary)
                Text("\(count) \(count == 1 ? "Messtag" : "Messtage")").font(.footnote)
            }
        }
    }
}
