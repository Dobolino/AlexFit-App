import AlexFitCore
import SwiftUI

/// Alle Einstellungen zu Apple Health. Jeder Schalter fragt nur die Erlaubnis, die er braucht.
struct HealthScreen: View {
    let state: AppState
    private var health: HealthSync { state.health }

    var body: some View {
        @Bindable var health = state.health
        ThemedForm {
            if health.gateway.isAvailable {
                if !health.openQuestions.isEmpty {
                    Section("Bitte entscheiden") { HealthQuestions(isPlain: true) }
                }
                Section {
                    toggle(.workouts, "Trainings sichern", "figure.strengthtraining.traditional")
                    toggle(.body, "Gewicht und Körperfett sichern", "scalemass")
                    if let problem = health.problem { Label(problem, systemImage: "exclamationmark.triangle").font(.footnote) }
                } header: { Text("In Apple Health sichern") } footer: {
                    Text("Gilt ab dem Einschalten und nur für Einträge mit bekannter Uhrzeit. Ältere Trainings kannst du im Trainingsverlauf einzeln sichern. AlexFit ändert und löscht nur eigene Einträge.")
                }
                Section {
                    toggle(.daily, "Tageswerte unter «Heute»", "heart.text.square")
                    toggle(.pulse, "Puls zu Trainings", "waveform.path.ecg")
                } header: { Text("Aus Apple Health anzeigen") } footer: {
                    Text("Schlaf, Ruhepuls, Schritte, aktive Energie und Puls werden nur angezeigt, nicht gespeichert.")
                }
                Section {
                    NavigationLink { WeightImportScreen(state: state) } label: { Label("Gewicht übernehmen", systemImage: "square.and.arrow.down") }
                    NavigationLink { WorkoutImportScreen(state: state) } label: { Label("Cardio übernehmen", systemImage: "square.and.arrow.down") }
                } header: { Text("Aus Apple Health übernehmen") } footer: {
                    Text("Du wählst aus, was dazukommt. Eigene Werte werden nie ersetzt."
                        + (health.isOn(.workouts) || health.isOn(.body) ? " Fragt Apple dabei nochmals nach dem Schreiben, schalte es wieder ein. Sonst sichert AlexFit nichts mehr." : ""))
                }
                Section("Erlaubnis ändern") {
                    Text("Tippe in der App «Health» auf dein Profil, dann auf «Apps» und «AlexFit». Apple verrät nicht, ob das Lesen erlaubt ist. Darum steht bei fehlenden Werten nur «Keine Daten».").font(.footnote).foregroundStyle(.secondary)
                }
            } else {
                ContentUnavailableView("Apple Health ist hier nicht verfügbar", systemImage: "heart.slash", description: Text("Alles andere funktioniert ohne Einschränkung."))
            }
        }
        .navigationTitle("Apple Health")
        .problemAlert("Apple Health", $health.message)
    }

    @ViewBuilder private func toggle(_ feature: HealthFeature, _ title: String, _ symbol: String) -> some View {
        Toggle(isOn: Binding(get: { health.isOn(feature) }, set: { isOn in if isOn { Task { await health.turnOn(feature) } } else { health.turnOff(feature) } })) {
            Label { Text(title) } icon: {
                if health.asking == feature { ProgressView().accessibilityLabel("Apple Health wird gefragt") } else { Image(systemName: symbol) }
            }
        }
        .disabled(health.asking != nil)
        if health.lacksPermission(feature) {
            Label("Das Schreiben ist nicht erlaubt. AlexFit sichert deshalb nichts in Apple Health.", systemImage: "exclamationmark.triangle").font(.footnote)
        }
    }
}

/// Fragt vor dem Sichern, wenn eine andere App zur selben Zeit ein Training hat.
struct HealthQuestions: View {
    /// Ohne eigene Karte, für Listen.
    var isPlain = false
    @Environment(HealthSync.self) private var health

    var body: some View {
        ForEach(health.openQuestions, id: \.item.id) { item, overlaps in
            if isPlain { content(item, overlaps) } else { Card { content(item, overlaps) } }
        }
    }

    private func content(_ item: HealthItem, _ overlaps: [HealthOverlap]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Doppelt in Apple Health?", systemImage: "heart.text.square").font(.headline)
            Text("\(item.title), \(Self.time(item.start, item.end)). Zur selben Zeit gibt es dort schon:").font(.subheadline)
            ForEach(overlaps, id: \.self) { Text("\($0.name) von \($0.source), \(Self.hours($0.start, $0.end))").font(.subheadline.weight(.semibold)) }
            AdaptiveStack(spacing: 10) {
                Button { Task { await health.answer(item.id, saves: false) } } label: { Text("Nicht sichern").frame(maxWidth: .infinity, minHeight: 32) }
                Button { Task { await health.answer(item.id, saves: true) } } label: { Text("Trotzdem sichern").frame(maxWidth: .infinity, minHeight: 32) }
            }
            .buttonStyle(.bordered)
            Text("In AlexFit ist dein Training auf jeden Fall gespeichert.").font(.footnote).foregroundStyle(.secondary)
        }
    }
    static func hours(_ start: Date, _ end: Date) -> String { "\(start.formatted(date: .omitted, time: .shortened)) bis \(end.formatted(date: .omitted, time: .shortened))" }
    static func time(_ start: Date, _ end: Date) -> String { "\(start.formatted(.dateTime.day().month(.wide))), \(hours(start, end))" }
}

extension HealthItem {
    var title: String {
        switch content {
        case .strength(let name): name.swiss
        case .cardio(let type, _): type.title
        case .weight: "Gewicht"
        case .bodyFat: "Körperfett"
        }
    }
}

/// Tageswerte für «Heute». Fehlende Werte bleiben sichtbar leer.
struct HealthDayCard: View {
    let day: HealthDay?

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Text("Apple Health heute").caps().foregroundStyle(.secondary)
                AdaptiveStack(spacing: 12) {
                    value("Schlaf", "bed.double", day?.sleepSeconds.map { Duration.seconds(($0 / 60).rounded() * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow)) })
                    value("Ruhepuls", "heart", day?.restingHeartRate.map { "\(Int($0.rounded())) bpm" })
                }
                AdaptiveStack(spacing: 12) {
                    value("Schritte", "shoeprints.fill", day?.steps.map { Int($0.rounded()).formatted() })
                    value("Aktive Energie", "flame", day?.activeEnergy.map { "\(Int($0.rounded()).formatted()) kcal" })
                }
            }
        }
    }
    private func value(_ title: String, _ symbol: String, _ text: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(title, systemImage: symbol).font(.footnote).foregroundStyle(.secondary)
            Text(text ?? "Keine Daten").font(text == nil ? .subheadline : .display(.title3)).foregroundStyle(text == nil ? .secondary : .primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Stand in Apple Health und Puls zu einer gespeicherten Einheit.
struct HealthEntryCard: View {
    let raw: JSONValue
    let source: RecordKind
    @Environment(HealthSync.self) private var health
    @State private var pulse: HeartRate?
    @State private var hasLooked = false

    var body: some View {
        let status = health.status(of: raw, from: source), item = try? HealthItem.workout(raw, from: source).get()
        if status != .off || (health.isOn(.pulse) && item != nil) {
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Apple Health").caps().foregroundStyle(.secondary)
                    if health.isOn(.pulse), item != nil {
                        Label(pulse.map { "Puls im Mittel \(Int($0.average.rounded())), höchstens \(Int($0.maximum.rounded())) bpm" } ?? (hasLooked ? "Puls: Keine Daten" : "Puls wird gelesen …"), systemImage: "waveform.path.ecg").font(.subheadline)
                    }
                    switch status {
                    case .off: EmptyView()
                    case .saved: Label("Gesichert", systemImage: "checkmark.circle.fill").font(.subheadline)
                    case .waiting: Label(health.lacksPermission(.workouts) ? "Nicht gesichert, das Schreiben ist nicht erlaubt" : "Wird noch gesichert", systemImage: "clock").font(.subheadline)
                    case .question: HealthQuestionHint()
                    case .declined, .available:
                        if let item { Button("In Apple Health sichern", systemImage: "heart.text.square") { Task { await health.add(item) } }.buttonStyle(.bordered) }
                    case .impossible(let gap): Text(raw.healthSource.map { "Übernommen von «\($0)»." } ?? "Nicht gesichert. \(gap.rawValue)").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
            .task(id: health.isOn(.pulse)) {
                if let item { pulse = await health.heartRate(for: item) }
                hasLooked = true
            }
        }
    }
}

private struct HealthQuestionHint: View {
    var body: some View { Label("Zur selben Zeit gibt es dort ein anderes Training. Entscheide unter «Heute».", systemImage: "questionmark.circle").font(.subheadline) }
}

// MARK: Übernehmen

struct WeightImportScreen: View {
    let state: AppState
    @State private var found: [ForeignWeight]?
    @State private var chosen: Set<Date> = []
    @State private var problem: String?

    var body: some View {
        ImportList(items: found, chosen: $chosen, preselected: { _ in true }, load: { found = await state.health.findWeights() ?? [] },
                   nothing: "Gesucht wurde bis vor einem Jahr, an Tagen ohne eigenes Gewicht.") { weight in
            VStack(alignment: .leading, spacing: 2) {
                Text(BodyMeasure.weight.text((weight.kg * 100).rounded() / 100) + (weight.bodyFat.map { " · \(BodyMeasure.bodyFat.text(($0 * 10).rounded() / 10)) Körperfett" } ?? "")).font(.headline)
                Text("\(weight.date.formatted(.dateTime.weekday().day().month().year().hour().minute())) · \(weight.source)").font(.subheadline).foregroundStyle(.secondary)
            }
        } adopt: {
            let selected = (found ?? []).filter { chosen.contains($0.id) }
            problem = state.change { data in for weight in selected { try data.adopt(weight) } }
            if problem == nil { found = state.store.data.newWeights(found ?? []) }
            return problem == nil
        }
        .navigationTitle("Gewicht übernehmen")
        .problemAlert("Nicht übernommen", $problem)
    }
}

struct WorkoutImportScreen: View {
    let state: AppState
    private struct Item: Identifiable { let workout: ForeignWorkout; let isKnown: Bool; var id: String { workout.id } }
    @State private var found: [Item]?
    @State private var chosen: Set<String> = []
    @State private var problem: String?

    var body: some View {
        ImportList(items: found, chosen: $chosen, preselected: { !$0.isKnown }, load: { found = (await state.health.findWorkouts() ?? []).map { Item(workout: $0.workout, isKnown: $0.isKnown) } },
                   nothing: "Gesucht wurden Gehen, Joggen, Radfahren, Rudern und HIIT der letzten 90 Tage.") { item in
            let workout = item.workout
            HStack(spacing: 12) {
                Image(systemName: workout.type.symbol).foregroundStyle(Color.sea).frame(width: 30).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(workout.type.title) · \(clock(Int(workout.seconds.rounded())))\(distance(workout))").font(.headline)
                    Text("\(workout.start.formatted(.dateTime.weekday().day().month().hour().minute())) · \(workout.source)").font(.subheadline).foregroundStyle(.secondary)
                    if item.isKnown { Label("An diesem Tag hast du diese Sportart schon erfasst.", systemImage: "exclamationmark.triangle").font(.footnote) }
                }
            }
        } adopt: {
            let selected = (found ?? []).filter { chosen.contains($0.id) }
            problem = state.change { data in for item in selected { data.adopt(item.workout) } }
            if problem == nil { found = state.store.data.newWorkouts((found ?? []).map(\.workout)).map { Item(workout: $0.workout, isKnown: $0.isKnown) } }
            return problem == nil
        }
        .navigationTitle("Cardio übernehmen")
        .problemAlert("Nicht übernommen", $problem)
    }

    private func distance(_ workout: ForeignWorkout) -> String {
        guard let meters = workout.meters, meters > 0 else { return "" }
        return workout.type == .rowing ? " · \(Int(meters.rounded())) m" : " · \((meters / 1000).formatted(.number.precision(.fractionLength(0...2)))) km"
    }
}

/// Auswahlliste mit einer Taste zum Übernehmen.
private struct ImportList<Item: Identifiable, Row: View>: View {
    let items: [Item]?
    @Binding var chosen: Set<Item.ID>
    let preselected: (Item) -> Bool
    let load: () async -> Void
    let nothing: String
    @ViewBuilder let row: (Item) -> Row
    /// Liefert, ob das Übernehmen geklappt hat.
    let adopt: () -> Bool
    @State private var adopted = 0

    var body: some View {
        ThemedList {
            if let items, !items.isEmpty {
                ForEach(items) { item in
                    let isChosen = chosen.contains(item.id)
                    Button { chosen.formSymmetricDifference([item.id]) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: isChosen ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(isChosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)).accessibilityHidden(true)
                            row(item)
                            Spacer(minLength: 0)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
                }
            }
        }
        .overlay {
            if items == nil { ProgressView("Apple Health wird gelesen …") } else if items?.isEmpty == true, adopted > 0 {
                ContentUnavailableView(adopted == 1 ? "1 Eintrag übernommen" : "\(adopted) Einträge übernommen", systemImage: "checkmark.circle", description: Text("Du findest sie bei deinen eigenen Einträgen."))
            } else if items?.isEmpty == true {
                ContentUnavailableView("Nichts Neues gefunden", systemImage: "heart.text.square", description: Text("\(nothing) Fehlt etwas, prüfe in der App «Health», ob AlexFit lesen darf und wie weit zurück."))
            }
        }
        .actionBar(isHidden: items?.isEmpty != false) {
            Button { if adopt() { adopted += chosen.count; chosen = [] } } label: { Text(chosen.isEmpty ? "Nichts ausgewählt" : "\(chosen.count) übernehmen").bigLabel() }
                .buttonStyle(.borderedProminent).disabled(chosen.isEmpty)
        }
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard items == nil else { return }
            await load()
        }
        .onChange(of: items == nil) { chosen = Set((items ?? []).filter(preselected).map(\.id)) }
    }
}
