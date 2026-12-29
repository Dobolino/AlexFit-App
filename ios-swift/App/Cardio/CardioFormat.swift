import AlexFitCore
import SwiftUI

extension CardioType {
    var symbol: String {
        switch self {
        case .walking: "figure.walk"
        case .jogging: "figure.run"
        case .cycling: "figure.outdoor.cycle"
        case .rowing: "figure.rower"
        case .hiit: "figure.highintensity.intervaltraining"
        }
    }
    /// Einheit der Distanz. HIIT hat keine.
    var distanceUnit: String? {
        switch self {
        case .walking, .jogging, .cycling: "km"
        case .rowing: "m"
        case .hiit: nil
        }
    }
}

/// «12:30» oder «1:02:30»
func clock(_ seconds: Int) -> String {
    Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
}
func clock(ms: Int) -> String { clock(ms / 1000) }

extension CardioMeasure {
    func text(_ value: Double) -> String {
        switch self {
        case .speed: "\(value.formatted(.number.precision(.fractionLength(1)))) km/h"
        case .pacePerKm: "\(clock(Int(value.rounded()))) min/km"
        case .pacePer500: "\(clock(Int(value.rounded()))) min/500 m"
        case .minutes: clock(Int((value * 60).rounded()))
        }
    }
    /// Kurzform für die Achse.
    func axis(_ value: Double) -> String {
        switch self {
        case .speed: value.formatted(.number.precision(.fractionLength(0...1)))
        case .pacePerKm, .pacePer500: clock(Int(value.rounded()))
        case .minutes: value.formatted(.number.precision(.fractionLength(0)))
        }
    }
    var caption: String {
        switch self {
        case .speed: "Tempo in km/h"
        case .pacePerKm: "Minuten pro km. Tiefer ist schneller."
        case .pacePer500: "Minuten pro 500 m. Tiefer ist schneller."
        case .minutes: "Dauer in Minuten"
        }
    }
}

extension CardioEntry {
    var distance: String? {
        if type == .rowing { return meters.map { "\($0.formatted(.number.precision(.fractionLength(0)))) m" } }
        return km.map { "\($0.formatted(.number.precision(.fractionLength(0...2)))) km" }
    }
    /// Tempo oder Pace, nur mit erfasster Distanz.
    var tempo: String? {
        let measure = CardioMeasure(type)
        return type == .hiit ? nil : measure.value(self).map(measure.text)
    }
    var details: String {
        [clock(totalSeconds), distance, tempo, heartRate.map { "\(Int($0)) bpm" }].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Liest eine Zahl mit Komma oder Punkt.
func decimal(_ text: String) -> Double? { Double(text.trimmingCharacters(in: .whitespaces).replacing(",", with: ".")) }

/// Eingabe einer Zahl mit Einheit.
struct NumberField: View {
    let title: String, unit: String
    @Binding var text: String
    var prompt = ""
    var keyboard = UIKeyboardType.decimalPad
    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                TextField(title, text: $text, prompt: Text(prompt)).keyboardType(keyboard).multilineTextAlignment(.trailing).labelsHidden()
                Text(unit).foregroundStyle(.secondary).accessibilityHidden(true)
            }
        }
    }
}

extension View {
    /// Die Zahlentastatur hat keine eigene Taste zum Schliessen.
    func keyboardDone() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Fertig") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
            }
        }
    }
}
