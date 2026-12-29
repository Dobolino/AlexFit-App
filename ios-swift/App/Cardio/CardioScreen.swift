import AlexFitCore
import SwiftUI

struct CardioScreen: View {
    let state: AppState
    let today: Day
    @State private var form: CardioFormTarget?

    var body: some View {
        @Bindable var model = state.cardio
        NavigationStack {
            Group {
                switch model.session?.status {
                case nil: CardioSetup(state: state, today: today, form: $form)
                case .running where model.asksToContinue: CardioRestart(model: model)
                case .running, .paused: CardioLive(model: model, signals: state.signals)
                case .finished: CardioSummary(model: model)
                }
            }
            .screenBackground()
            .navigationDestination(for: CardioDestination.self) { _ in CardioHistoryScreen(state: state, today: today) }
        }
        .sheet(item: $form) { CardioForm(state: state, target: $0) }
        // Nach dem Ändern oder Löschen stimmte die Meldung «gespeichert» nicht mehr.
        .onChange(of: form == nil) { model.dismissSaved() }
        .problemAlert("Nicht gespeichert", $model.message)
    }
}

enum CardioDestination: Hashable { case history }

// MARK: Vorbereitung

private struct CardioSetup: View {
    let state: AppState
    let today: Day
    @Binding var form: CardioFormTarget?
    // Nur die letzte Auswahl, keine Trainingsdaten.
    @AppStorage("cardioType") private var type = CardioType.rowing
    @AppStorage("cardioIsFree") private var isFree = false
    @AppStorage("cardioWork") private var work = 60
    @AppStorage("cardioRest") private var rest = 60
    @AppStorage("cardioRounds") private var rounds = 8

    private var intervals: CardioSession.Intervals? { .init(workSeconds: work, restSeconds: rest, rounds: rounds) }

    var body: some View {
        let data = state.store.data
        ScrollView {
            VStack(spacing: 14) {
                if let saved = state.cardio.saved { savedCard(saved) }
                HealthQuestions()
                if let plan = plan(data) { Card { Label(plan, systemImage: "calendar").font(.subheadline) } }
                Card {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Sportart").caps().foregroundStyle(.secondary)
                        FlowLayout { ForEach(CardioType.allCases, id: \.self, content: typeButton) }
                        Picker("Trainingsform", selection: $isFree) {
                            Text("Intervalle").tag(false)
                            Text("Freies Training").tag(true)
                        }
                        .pickerStyle(.segmented)
                        if isFree {
                            Text("Die Zeit läuft, bis du pausierst oder beendest.").font(.subheadline).foregroundStyle(.secondary)
                        } else {
                            VStack(spacing: 10) {
                                NumberStepper(title: "Belastung", unit: "s", value: $work, range: 1...3600, step: 5)
                                Divider()
                                NumberStepper(title: "Erholung", unit: "s", value: $rest, range: 0...3600, step: 5)
                                Divider()
                                NumberStepper(title: "Intervalle", unit: "×", value: $rounds, range: 1...100, step: 1)
                            }
                            if let intervals {
                                Text("Dauert \(clock(intervals.rounds * intervals.workSeconds + (intervals.rounds - 1) * intervals.restSeconds)), nach dem letzten Intervall ist Schluss.").font(.subheadline).foregroundStyle(.secondary)
                                Divider()
                                Toggle(isOn: Binding(get: { state.signals.settings.intervals }, set: { isOn in Task { await state.signals.setIntervals(isOn) } })) {
                                    Text("Wechsel melden, wenn das iPhone gesperrt ist").font(.subheadline)
                                }
                                .tint(.sea).disabled(state.signals.isAsking)
                            } else {
                                Text("Belastung 1–3600 s, Erholung 0–3600 s, 1–100 Intervalle.").font(.subheadline).foregroundStyle(Color.flame)
                            }
                        }
                    }
                }
                Button { state.cardio.start(type, intervals: isFree ? nil : intervals) } label: { Label("Training starten", systemImage: "play.fill").bigLabel().onBright() }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: 18)).tint(.sea)
                    .disabled(!isFree && intervals == nil)
                recent(data)
            }
            .padding(.horizontal).padding(.bottom)
        }
        .scrollDismissesKeyboard(.interactively)
        .keyboardDone()
        .navigationTitle("Cardio")
        .toolbar { Button("Nachtragen", systemImage: "plus") { form = .new(type, today) } }
    }

    private func typeButton(_ value: CardioType) -> some View {
        let isSelected = value == type
        return Button { type = value } label: {
            Label(value.title, systemImage: value.symbol).font(.subheadline.weight(.semibold))
                .foregroundStyle(isSelected ? AnyShapeStyle(Color.card) : AnyShapeStyle(.primary))
                .padding(.horizontal, 14).frame(minHeight: 44)
                .background(isSelected ? Color.sea : Color.inset, in: .rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func plan(_ data: AppData) -> String? {
        let focus = data.todayFocus(on: today), phase = data.program(today: today).phase
        guard focus.state == .cardioPlanned else { return nil }
        let bike = data.schedule.bike(on: today), primary = data.schedule.primary(on: today)
        let minutes = data.schedule.activity(on: today, phase: phase) == primary?.type ? primary?.minutes : bike?.minutes
        return "Heute geplant: \(focus.title)" + ((minutes ?? 0) > 0 ? " · \(minutes!) Min." : "")
    }

    private func savedCard(_ entry: CardioEntry) -> some View {
        Card {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(Color.done).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(entry.type.title) gespeichert").font(.display(.title3))
                    Text(entry.details).font(.subheadline).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                Button("Schliessen", systemImage: "xmark") { state.cardio.dismissSaved() }.labelStyle(.iconOnly).buttonStyle(.bordered).buttonBorderShape(.circle)
            }
        }
    }

    @ViewBuilder private func recent(_ data: AppData) -> some View {
        let entries = data[.cardio].suffix(3).reversed()
        Card {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(entries.enumerated()), id: \.offset) { _, raw in
                    if let entry = CardioEntry(json: raw) {
                        Button { form = .edit(raw, entry) } label: { CardioRow(entry: entry) }
                        Divider()
                    }
                }
                NavigationLink(value: CardioDestination.history) {
                    LinkRow(title: "Verlauf und Auswertung", detail: data[.cardio].isEmpty ? "Noch keine Einträge" : "Tempo, Dauer und alle Einträge", symbol: "chart.xyaxis.line", color: .sea)
                }
            }
            .buttonStyle(.plain)
        }
    }
}

/// Eine Cardio-Einheit in einer Liste.
struct CardioRow: View {
    let entry: CardioEntry
    var body: some View { LinkRow(title: "\(entry.type.title) · \(entry.date.short)", detail: entry.details, symbol: entry.type.symbol, color: .sea) }
}

/// Zahl zum Tippen oder mit Plus und Minus.
private struct NumberStepper: View {
    let title: String, unit: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    let step: Int
    var body: some View {
        HStack(spacing: 10) {
            Text(title)
            Spacer(minLength: 0)
            TextField(title, value: $value, format: .number.grouping(.never)).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                .font(.display(.title2)).frame(minWidth: 60, maxWidth: 90)
            Text(unit).foregroundStyle(.secondary).accessibilityHidden(true)
            Stepper(title, onIncrement: { set(value + step) }, onDecrement: { set(value - step) }).labelsHidden()
        }
    }
    private func set(_ new: Int) { value = min(range.upperBound, max(range.lowerBound, step > 1 ? new / step * step : new)) }
}

// MARK: Nach einem Neustart

/// Die App wurde während der Einheit beendet. Bis zur Antwort bleibt der letzte Stand unverändert.
private struct CardioRestart: View {
    let model: CardioModel
    var body: some View {
        if let session = model.session {
            ScrollView {
                Card {
                    VStack(alignment: .leading, spacing: 14) {
                        Label(session.type.title, systemImage: session.type.symbol).font(.display(.title))
                        Text("Diese Einheit lief noch, als die App beendet wurde. Soll die Zeit seither zählen?").font(.title3)
                        LabeledContent("Gestartet", value: Date(milliseconds: Double(session.startedAt)).formatted(.dateTime.weekday(.abbreviated).day().month().hour().minute()))
                        LabeledContent("Gespeicherter Stand", value: clock(ms: session.elapsedMs))
                    }
                }
                .padding()
            }
            .navigationTitle("Cardio läuft noch").navigationBarTitleDisplayMode(.inline)
            .actionBar {
                VStack(spacing: 10) {
                    Button(action: model.continueRunning) { Label("Zeit zählen und fortsetzen", systemImage: "play.fill").bigLabel().onBright() }.buttonStyle(.borderedProminent)
                    Button(action: model.returnToLastState) { Text("Zeit nicht zählen, pausieren").frame(maxWidth: .infinity, minHeight: 36) }.buttonStyle(.bordered)
                    Button(action: model.finishAfterRestart) { Text("Beenden, Zeit nicht zählen").frame(maxWidth: .infinity, minHeight: 36) }.buttonStyle(.bordered)
                }
                .tint(.sea)
            }
        }
    }
}

// MARK: Laufende Einheit

private struct CardioLive: View {
    let model: CardioModel
    let signals: SignalCenter
    @State private var asksToFinish = false
    @State private var wasRunning = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { context in
            if let session = model.state(at: context.date) { content(session) }
        }
        .navigationTitle(model.session?.type.title ?? "Cardio").navigationBarTitleDisplayMode(.inline)
        .actionBar {
            VStack(spacing: 10) {
                Button { model.isRunning ? model.pause() : model.resume() } label: {
                    Label(model.isRunning ? "Pause" : "Fortsetzen", systemImage: model.isRunning ? "pause.fill" : "play.fill").bigLabel().onBright()
                }
                .buttonStyle(.borderedProminent).tint(.sea)
                HStack(spacing: 10) {
                    if model.session?.mode == .intervals {
                        Button { model.skip() } label: { Label("Überspringen", systemImage: "forward.end.fill").frame(maxWidth: .infinity, minHeight: 36) }
                    }
                    Button { wasRunning = model.isRunning; model.pause(); asksToFinish = true } label: { Label("Beenden", systemImage: "stop.fill").frame(maxWidth: .infinity, minHeight: 36) }
                }
                .buttonStyle(.bordered)
            }
        }
        .alert("Training beenden?", isPresented: $asksToFinish) {
            Button("Beenden") { model.finish() }
            Button("Weiter trainieren", role: .cancel) { if wasRunning { model.resume() } }
        } message: { Text("Danach siehst du die Zusammenfassung und kannst speichern.") }
    }

    private func content(_ session: CardioSession) -> some View {
        let isFree = session.mode == .free, isPaused = session.status == .paused
        let seconds = isFree ? session.elapsedMs / 1000 : (session.remainingMs + 999) / 1000
        let length = (session.phase == .rest ? session.intervals.restSeconds : session.intervals.workSeconds) * 1000
        let phase = isPaused ? "Pausiert" : isFree ? "Läuft" : session.phase == .rest ? "Erholung" : "Belastung"
        let color: Color = isPaused ? .secondary : session.phase == .rest ? .blue : .sea
        return ScrollView {
            VStack(spacing: 18) {
                Text(isFree ? "Freies Training" : "Intervall \(session.round) von \(session.intervals.rounds)").caps().foregroundStyle(.secondary)
                ZStack {
                    Circle().stroke(Color.line, lineWidth: 18)
                    Circle().trim(from: 0, to: isFree ? 1 : max(0, min(1, Double(session.remainingMs) / Double(max(1, length)))))
                        .stroke(color, style: StrokeStyle(lineWidth: 18, lineCap: .round)).rotationEffect(.degrees(-90))
                    VStack(spacing: 4) {
                        Text(phase).font(.display(.title2)).foregroundStyle(color)
                        Text(clock(seconds)).font(.system(size: 76, weight: .heavy).width(.condensed).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.4)
                        Text(isFree ? "Gesamtzeit" : "verbleibend").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(34)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                }
                .frame(maxWidth: 300).aspectRatio(1, contentMode: .fit).padding(9)
                .accessibilityElement()
                .accessibilityLabel("\(phase), \(isFree ? "Gesamtzeit" : "noch") \(Duration.seconds(seconds).formatted(.units(width: .wide)))")
                .accessibilityAddTraits(.updatesFrequently)
                if !isFree {
                    Text(next(session)).font(.headline).multilineTextAlignment(.center)
                    AdaptiveStack(spacing: 10) {
                        Tile(value: clock(ms: session.elapsedMs), title: "Gesamtzeit")
                        Tile(value: "\(session.intervals.rounds - session.round)", title: "Weitere Intervalle")
                    }
                }
                Text("Solange dieser Bildschirm offen ist, bleibt das iPhone wach. Gesperrt läuft die Zeit weiter"
                    + (isFree ? "." : signals.settings.intervals ? ", und jeder Wechsel kommt als Mitteilung." : ", aber ohne Signal."))
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
    }

    private func next(_ session: CardioSession) -> String {
        let plan = session.intervals
        if session.phase == .rest { return "Danach: \(plan.workSeconds) s Belastung" }
        if session.round == plan.rounds { return "Danach: geschafft" }
        return plan.restSeconds > 0 ? "Danach: \(plan.restSeconds) s Erholung" : "Danach: nächstes Intervall"
    }
}

/// Kennzahl auf einer kleinen Karte.
struct Tile: View {
    let value: String, title: String
    var detail: String?
    var color: Color = .primary
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).caps().foregroundStyle(.secondary)
            Text(value).font(.display(.title)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6)
            if let detail { Text(detail).font(.footnote).foregroundStyle(.secondary) }
        }
        .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).surface(radius: 20)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Zusammenfassung

private struct CardioSummary: View {
    let model: CardioModel
    @State private var intensity: CardioEntry.Intensity?
    @State private var distance = ""
    @State private var note = ""
    @State private var asksToDiscard = false
    @FocusState private var isEditing: Bool

    var body: some View {
        if let session = model.session {
            let value = decimal(distance).flatMap { $0 > 0 ? $0 : nil }, isRowing = session.type == .rowing
            ThemedForm {
                Section {
                    VStack(spacing: 8) {
                        Image(systemName: "checkmark").font(.title.weight(.heavy)).foregroundStyle(Color.card).frame(width: 64, height: 64).background(Color.done, in: .circle).accessibilityHidden(true)
                        Text(session.isComplete ? "Alle Intervalle geschafft" : "Einheit beendet").font(.display(.title))
                        Text(clock(ms: session.elapsedMs)).font(.system(size: 56, weight: .heavy).width(.condensed).monospacedDigit())
                        Text(session.mode == .free ? "\(session.type.title), ohne Pausen" : "\(session.type.title), mit Erholung, ohne Pausen").font(.subheadline).foregroundStyle(.secondary)
                        if session.mode == .intervals {
                            Text("\(session.completedRounds) von \(session.intervals.rounds) Intervallen vollständig").font(.headline)
                            if session.skippedPhases > 0 { Text("\(session.skippedPhases) \(session.skippedPhases == 1 ? "Phase" : "Phasen") übersprungen").font(.subheadline).foregroundStyle(.secondary) }
                        }
                    }
                    .frame(maxWidth: .infinity).multilineTextAlignment(.center).padding(.vertical, 8)
                    .accessibilityElement(children: .combine)
                }
                Section("Angaben, alle freiwillig") {
                    IntensityPicker(selection: $intensity)
                    if let unit = session.type.distanceUnit { NumberField(title: "Distanz", unit: unit, text: $distance, prompt: "keine").focused($isEditing) }
                    TextField("Notiz", text: $note, axis: .vertical).focused($isEditing)
                }
                Section { Button("Ohne Speichern verwerfen", role: .destructive) { asksToDiscard = true } }
            }
            .keyboardDone()
            .navigationTitle("Zusammenfassung").navigationBarTitleDisplayMode(.inline)
            // Sonst läge «Fertig» über der Speichertaste.
            .actionBar(isHidden: isEditing) {
                Button { model.save(km: isRowing ? nil : value, meters: isRowing ? value : nil, intensity: intensity, note: note) } label: { Label("Einheit speichern", systemImage: "checkmark").bigLabel().onBright() }
                    .buttonStyle(.borderedProminent).tint(.sea)
                    .disabled(session.elapsedMs == 0 || (!distance.isEmpty && value == nil))
            }
            .alert("Einheit verwerfen?", isPresented: $asksToDiscard) {
                Button("Verwerfen", role: .destructive) { model.discard() }
                Button("Abbrechen", role: .cancel) {}
            } message: { Text("Die Zeit wird nicht gespeichert.") }
        }
    }
}

struct IntensityPicker: View {
    @Binding var selection: CardioEntry.Intensity?
    var body: some View {
        Picker("Wie war es?", selection: $selection) {
            Text("Keine Angabe").tag(CardioEntry.Intensity?.none)
            ForEach(CardioEntry.Intensity.allCases, id: \.self) { Text($0.title).tag(CardioEntry.Intensity?.some($0)) }
        }
    }
}
