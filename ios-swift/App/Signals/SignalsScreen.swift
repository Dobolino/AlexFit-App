import AppIntents
import SwiftUI

/// Alle Einstellungen zu Mitteilungen. Jede Erlaubnis kommt erst mit dem Schalter, der sie braucht.
struct SignalsScreen: View {
    let signals: SignalCenter
    /// Montag zuerst
    private static let weekdays = [1, 2, 3, 4, 5, 6, 0]
    @Environment(\.openURL) private var openURL

    var body: some View {
        @Bindable var signals = signals
        ThemedForm {
            if signals.notificationsDenied {
                Section {
                    Label("Mitteilungen sind für AlexFit ausgeschaltet.", systemImage: "bell.slash")
                    Button("Einstellungen öffnen") { URL(string: UIApplication.openNotificationSettingsURLString).map { openURL($0) } }
                }
            }
            Section {
                ForEach(Self.weekdays, id: \.self, content: reminder)
            } header: { Text("Trainingserinnerung") } footer: {
                Text("Kommt nur, wenn an diesem Tag ein Training geplant und noch offen ist. Öffne AlexFit mindestens alle drei Wochen, sonst enden die Erinnerungen.")
            }
            Section {
                Picker(selection: Binding(get: { signals.settings.rest }, set: { mode in Task { await signals.setRest(mode) } })) {
                    ForEach(SignalSettings.Rest.allCases, id: \.self) { Text($0.title) }
                } label: { Label("Ende der Satzpause", systemImage: "timer") }
            } header: { Text("Krafttraining") } footer: {
                Text("Gilt, wenn das iPhone gesperrt oder eine andere App offen ist. Der Wecker klingelt laut Apple auch bei Stummschaltung und Fokus, bis du ihn stoppst. In AlexFit selbst vibriert das iPhone nur.")
            }
            Section {
                Toggle(isOn: Binding(get: { signals.settings.intervals }, set: { isOn in Task { await signals.setIntervals(isOn) } })) {
                    Label("Intervallwechsel melden", systemImage: "arrow.triangle.2.circlepath")
                }
            } header: { Text("Cardio") } footer: {
                Text("Bei Stummschaltung bleiben diese Mitteilungen ohne Ton. Ein Fokus kann sie zurückhalten. Erlaube AlexFit dann im Fokus.")
            }
            Section {
                Toggle(isOn: Binding(get: { signals.settings.showsActivity }, set: signals.setShowsActivity)) { Label("Live-Aktivität", systemImage: "lock.iphone") }
                if signals.settings.showsActivity {
                    Toggle(isOn: Binding(get: { signals.settings.staysAwake }, set: { isOn in Task { await signals.setStaysAwake(isOn) } })) {
                        Label("Intervalle gesperrt umschalten", systemImage: "bolt.heart")
                    }
                }
            } header: { Text("Sperrbildschirm und Dynamic Island") } footer: {
                Text("Zeigt das laufende Training mit Restzeit. Für das Umschalten bei Intervallen startet AlexFit eine Trainingssitzung von Apple Health. Sie braucht etwas mehr Akku. AlexFit speichert daraus kein zusätzliches Training. Beim ersten Mal kann iOS kurz die Einstellungen öffnen.")
            }
            Section {
                Text("«Starte mein Training mit AlexFit»")
                Text("«Trage mein Gewicht in AlexFit ein»")
                ShortcutsLink().shortcutsLinkStyle(.automatic).frame(maxWidth: .infinity)
            } header: { Text("Siri und Kurzbefehle") } footer: {
                Text("Siri fragt nach dem Gewicht und speichert es für heute.")
            }
        }
        .disabled(signals.isAsking)
        .navigationTitle("Mitteilungen")
        .problemAlert("Mitteilungen", $signals.message)
        .task { await signals.checkPermissions() }
    }

    private func reminder(_ weekday: Int) -> some View {
        let name = Calendar.current.standaloneWeekdaySymbols[weekday], isOn = signals.settings.reminders[weekday] != nil
        return HStack(spacing: 14) {
            Toggle(name, isOn: Binding(get: { isOn }, set: { value in Task { await signals.setReminder(weekday, isOn: value) } }))
            if isOn {
                DatePicker("Uhrzeit am \(name)", selection: Binding(
                    get: { Calendar.current.startOfDay(for: .now).addingTimeInterval(Double(signals.settings.time(on: weekday)) * 60) },
                    set: { date in
                        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                        signals.setTime((parts.hour ?? 0) * 60 + (parts.minute ?? 0), on: weekday)
                    }), displayedComponents: .hourAndMinute).labelsHidden()
            }
        }
    }
}

/// Bietet das Signal dort an, wo es gebraucht wird. Verschwindet, sobald du gewählt hast.
struct RestSignalOffer: View {
    let signals: SignalCenter
    var body: some View {
        if !signals.settings.hasChosenRest {
            Menu {
                Button("Wecker, auch wenn stumm", systemImage: "alarm") { choose(.alarm) }
                Button("Mitteilung", systemImage: "bell") { choose(.notification) }
                Button("Kein Signal", systemImage: "bell.slash") { choose(.off) }
            } label: { Label("Signal bei gesperrtem iPhone", systemImage: "bell.badge").font(.subheadline.weight(.semibold)) }
        }
    }
    private func choose(_ mode: SignalSettings.Rest) { Task { await signals.setRest(mode) } }
}
