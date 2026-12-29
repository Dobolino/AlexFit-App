import AlexFitCore
import SwiftUI

@main
struct AlexFitApp: App {
    @State private var state = Result { try AppState() }

    init() {
        // Schmale, kräftige Titel wie auf den Karten. Das Glas der Leiste bleibt unverändert.
        let base = UIFont.preferredFont(forTextStyle: .largeTitle)
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: UIFont.systemFont(ofSize: base.pointSize, weight: .heavy, width: .condensed)]
    }

    var body: some Scene {
        WindowGroup {
            switch state {
            case .success(let state):
                RootView(state: state)
            case .failure(let error):
                ContentUnavailableView {
                    Label("Daten nicht lesbar", systemImage: "externaldrive.badge.exclamationmark")
                } description: {
                    Text("Deine Daten wurden nicht verändert.\n\(error.localizedDescription)")
                } actions: {
                    Button("Nochmals versuchen") { self.state = Result { try AppState() } }
                }
            }
        }
    }
}

@MainActor
final class AppState {
    let store: DataStore
    let backups: BackupCenter
    let workout: WorkoutModel
    let cardio: CardioModel
    let health: HealthSync

    init(storeURL: URL = DataStore.defaultURL, gateway: any HealthGateway = HealthKitGateway()) throws {
        store = try DataStore(url: storeURL)
        backups = BackupCenter(store: store, directory: storeURL.deletingLastPathComponent())
        workout = WorkoutModel(store: store)
        cardio = CardioModel(store: store)
        health = HealthSync(store: store, directory: storeURL.deletingLastPathComponent(), gateway: gateway)
        backups.didReplaceData = { [health] in health.keepEntriesMissingInData() }
        try? store.update { $0.extendPhaseForSickness(today: Day(.now)) }
    }

    /// Ändert und speichert Daten. Liefert den Grund, falls es nicht ging.
    func change(_ edit: (inout AppData) throws -> Void) -> String? {
        do {
            try store.update(edit)
            return nil
        } catch {
            return Self.text(error)
        }
    }

    static func text(_ error: any Error) -> String {
        (error as? any RawRepresentable)?.rawValue as? String ?? "Nicht gespeichert. Deine Daten sind unverändert.\n\(error.localizedDescription)"
    }
}
