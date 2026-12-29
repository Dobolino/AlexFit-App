import AlexFitCore
import SwiftUI

/// Gesperrte Übungen. Nur hier lassen sich Sperren wieder aufheben.
struct BlockedExercisesScreen: View {
    let state: AppState
    @State private var search = ""
    @State private var problem: String?

    var body: some View {
        let catalog = ExerciseCatalog.shared, blocked = state.store.data.blockedExercises
        let names = Set(catalog.library.map(\.name)).union(blocked).union(TrainingPlan.phases.flatMap(\.days).flatMap(\.exercises).map(\.name))
            .filter { search.isEmpty || catalog.title($0).localizedStandardContains(search) || $0.localizedStandardContains(search) }
            .sorted { catalog.title($0).localizedStandardCompare(catalog.title($1)) == .orderedAscending }
        ThemedList {
            Section {
                rows(names.filter(blocked.contains))
            } header: { Text("Gesperrt") } footer: { Text("Sperren bleiben, bis du sie hier aufhebst. Eine Freigabe ist keine medizinische Beurteilung.") }
            Section("Frei") { rows(names.filter { !blocked.contains($0) }) }
        }
        .screenBackground()
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Übung suchen")
        .navigationTitle("Übungssperren").navigationBarTitleDisplayMode(.inline)
        .problemAlert("Nicht gespeichert", $problem)
    }

    private func rows(_ names: [String]) -> some View {
        ForEach(names, id: \.self) { name in
            Toggle(ExerciseCatalog.shared.title(name), isOn: Binding(
                get: { state.store.data.blockedExercises.contains(name) }, set: { value in problem = state.change { $0.setBlocked(name, value) } }))
        }
    }
}

struct DumbbellsScreen: View {
    let state: AppState
    @State private var new = ""
    @State private var problem: String?
    @State private var asksForReset = false

    var body: some View {
        let weights = state.store.data.dumbbells.weights
        ThemedList {
            Section {
                ForEach(weights, id: \.self) { weight in
                    Text(weight.kg).font(.headline).deleteDisabled(weights.count == 1)
                }
                .onDelete { offsets in save(weights.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)) }
                HStack {
                    TextField("Neues Gewicht in kg", text: $new).keyboardType(.decimalPad)
                    Button("Hinzufügen") { add(to: weights) }.disabled(value == nil)
                }
            } footer: { Text("Plus und Minus im Training springen genau durch diese Stufen. Zum Löschen nach links wischen.") }
            Section { Button("Standard wiederherstellen") { asksForReset = true } }
        }
        .screenBackground()
        .navigationTitle("Hantelstufen").navigationBarTitleDisplayMode(.inline)
        .alert("Die \(DumbbellSteps.standard.weights.count) Standardstufen wiederherstellen?", isPresented: $asksForReset) {
            Button("Wiederherstellen") { save(DumbbellSteps.standard.weights) }
            Button("Abbrechen", role: .cancel) {}
        }
        .problemAlert("Nicht gespeichert", $problem)
    }

    private var value: Double? {
        Double(new.replacing(",", with: ".")).flatMap { $0 > 0 && $0 <= 100 ? $0 : nil }
    }
    private func add(to weights: [Double]) {
        guard let value else { return }
        save(weights + [value])
        if problem == nil { new = "" }
    }
    private func save(_ weights: [Double]) { problem = state.change { $0.setDumbbells(DumbbellSteps(weights)) } }
}
