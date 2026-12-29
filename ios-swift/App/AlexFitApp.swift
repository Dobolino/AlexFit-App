import SwiftUI

@main
struct AlexFitApp: App {
    @State private var state = Result { try AppState() }

    var body: some Scene {
        WindowGroup {
            switch state {
            case .success(let state):
                // Vorläufig: Die vier Tabs folgen in Phase 4.
                NavigationStack { DataScreen(center: state.backups) }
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

    init(storeURL: URL = DataStore.defaultURL) throws {
        store = try DataStore(url: storeURL)
        backups = BackupCenter(store: store, directory: storeURL.deletingLastPathComponent())
    }
}
