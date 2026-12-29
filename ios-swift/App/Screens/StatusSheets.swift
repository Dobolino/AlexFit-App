import AlexFitCore
import SwiftUI

/// Beginn der Krankheit. Die Serie friert ein, die Phase verlängert sich.
struct SickSheet: View {
    let state: AppState
    let today: Day
    @Environment(\.dismiss) private var dismiss
    @State private var start = Date.now
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            ThemedForm {
                Section {
                    DatePicker("Krank seit", selection: $start, in: ...Date.now, displayedComponents: .date)
                } footer: {
                    Text("Deine Serie bleibt stehen. Jeder Krankheitstag verlängert die Phase um einen Tag, bis du «Wieder fit» antippst.")
                }
            }
            .screenBackground()
            .navigationTitle("Krank melden").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern", role: .confirm) {
                        problem = state.change { $0.pauseStreak(.sick, from: Day(start), today: today) }
                        if problem == nil { dismiss() }
                    }
                }
            }
        }
        .presentationDetents([.medium])
        .problemAlert("Nicht gespeichert", $problem)
    }
}

/// Schlaf, Energie und Stress, je von 1 bis 5. Nichts ist vorgewählt, damit kein Wert erfunden wird.
struct RecoverySheet: View {
    let state: AppState
    let today: Day
    @Environment(\.dismiss) private var dismiss
    @State private var sleep: Int?
    @State private var energy: Int?
    @State private var stress: Int?
    @State private var note = ""
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            ThemedForm {
                rating("Schlaf", "1 = schlecht, 5 = sehr gut", $sleep)
                rating("Energie", "1 = leer, 5 = voll da", $energy)
                rating("Stress", "1 = entspannt, 5 = sehr hoch", $stress)
                Section("Notiz") { TextField("Optional", text: $note, axis: .vertical) }
            }
            .screenBackground()
            .navigationTitle("Erholung heute").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern", role: .confirm) {
                        guard let sleep, let energy, let stress else { return }
                        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
                        problem = state.change { $0.saveRecovery(RecoveryEntry(date: today, sleep: sleep, energy: energy, stress: stress, note: text)) }
                        if problem == nil { dismiss() }
                    }
                    .disabled(sleep == nil || energy == nil || stress == nil)
                }
            }
        }
        .onAppear {
            guard let entry = state.store.data.recovery.last(where: { $0.date == today }) else { return }
            (sleep, energy, stress, note) = (entry.sleep, entry.energy, entry.stress, entry.note ?? "")
        }
        .problemAlert("Nicht gespeichert", $problem)
    }

    private func rating(_ title: String, _ help: String, _ value: Binding<Int?>) -> some View {
        Section {
            HStack(spacing: 8) {
                ForEach(1...5, id: \.self) { number in
                    let isSelected = value.wrappedValue == number
                    Button { value.wrappedValue = number } label: {
                        Text("\(number)").font(.display(.title3)).frame(maxWidth: .infinity, minHeight: 48)
                            .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                            .background(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.inset), in: .rect(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(title) \(number) von 5")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        } header: { Text(title) } footer: { Text(help) }
    }
}
