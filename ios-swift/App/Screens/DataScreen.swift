import AlexFitCore
import SwiftUI
import UniformTypeIdentifiers

/// Sicherung, Import und Rückgängig. Später erreichbar über die Einstellungen.
struct DataScreen: View {
    let center: BackupCenter
    @State private var isChoosingFile = false
    @State private var isExporting = false
    @State private var isConfirmingUndo = false
    @State private var isReading = false
    @State private var exportDocument: BackupDocument?
    @State private var opened: OpenedBackup?
    @State private var message: Message?

    struct OpenedBackup: Identifiable { let id = UUID(); let backup: Backup }
    struct Message { let title: String; let text: String }

    private var data: AppData { center.store.data }

    var body: some View {
        ThemedForm {
            Section("Auf diesem iPhone") {
                LabeledContent("Trainings", value: data[.history].count, format: .number)
                LabeledContent("Cardio-Einträge", value: data[.cardio].count, format: .number)
                LabeledContent("Gewichtsmessungen", value: data[.weights].count, format: .number)
            }
            Section {
                Button("Sicherung erstellen", systemImage: "square.and.arrow.up", action: export)
                LabeledContent("Letzte Sicherung") {
                    if let day = data.meta["lastBackup"]?.day { Text(day.formatted) } else { Text("Noch keine") }
                }
            } footer: {
                Text("Die Datei enthält alle Daten, auch Fotos. Du kannst sie auch in der Web-App öffnen.")
            }
            Section {
                Button("Sicherung importieren", systemImage: "square.and.arrow.down") { isChoosingFile = true }
                    .disabled(isReading)
                if let point = center.undoPoint {
                    Button("Import rückgängig machen", systemImage: "arrow.uturn.backward") { isConfirmingUndo = true }
                        .confirmationDialog("Import rückgängig machen?", isPresented: $isConfirmingUndo, titleVisibility: .visible) {
                            Button("Rückgängig machen", role: .destructive, action: undo)
                        } message: {
                            Text(center.hasChangesSinceImport
                                ? "Achtung: Alles, was du seit dem Import geändert hast, geht verloren."
                                : "Der Stand vor dem Import kommt vollständig zurück.")
                        }
                    LabeledContent("Letzter Import", value: point.importedAt.formatted(date: .abbreviated, time: .shortened))
                }
            } footer: {
                Text("Vor dem Speichern siehst du eine Vorschau.")
            }
        }
        .navigationTitle("Daten")
        .overlay { if isReading { ProgressView("Datei wird geprüft …").padding().background(.regularMaterial, in: .rect(cornerRadius: 16)) } }
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url): open(url)
            case .failure(let error): show("Datei nicht lesbar", error)
            }
        }
        .fileExporter(isPresented: $isExporting, document: exportDocument, contentType: .json,
                      defaultFilename: BackupCenter.fileName(for: Day(.now))) { result in
            exportDocument = nil
            do {
                _ = try result.get()
                try center.markExported()
            } catch {
                show("Sicherung nicht gespeichert", error)
            }
        }
        .sheet(item: $opened) { opened in
            ImportPreview(center: center, backup: opened.backup) { text in
                message = Message(title: "Import fertig", text: text)
            }
        }
        .alert(message?.title ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") {}
        } message: {
            Text(message?.text ?? "")
        }
    }

    private func open(_ url: URL) {
        isReading = true
        Task {
            defer { isReading = false }
            do {
                opened = OpenedBackup(backup: try await BackupCenter.read(url))
            } catch let problem as Backup.Problem {
                let more = problem.messages.count - 5
                message = Message(title: "Datei nicht importiert", text:
                    (problem.messages.prefix(5) + (more > 0 ? ["… und \(more) weitere Stellen"] : [])).joined(separator: "\n")
                        + "\n\nEs wurde nichts gespeichert.")
            } catch {
                show("Datei nicht lesbar", error)
            }
        }
    }

    private func export() {
        do {
            exportDocument = BackupDocument(data: try center.exportFile())
            isExporting = true
        } catch {
            show("Sicherung nicht erstellt", error)
        }
    }

    private func undo() {
        do {
            try center.undo()
            message = Message(title: "Rückgängig gemacht", text: "Der Stand vor dem Import ist wieder da.")
        } catch {
            show("Rückgängig nicht möglich", error)
        }
    }

    private func show(_ title: String, _ error: any Error) {
        message = Message(title: title, text: error.localizedDescription)
    }
}

/// Zeigt vor dem Speichern, was der Import ändert.
struct ImportPreview: View {
    let center: BackupCenter
    let backup: Backup
    let onFinish: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var mode: ImportMode
    @State private var plan: ImportPlan
    @State private var isConfirming = false
    @State private var errorText: String?

    init(center: BackupCenter, backup: Backup, onFinish: @escaping (String) -> Void) {
        self.center = center
        self.backup = backup
        self.onFinish = onFinish
        // Auf einem leeren iPhone ist die vollständige Übernahme richtig, sonst fehlen Phase und Einstellungen.
        let mode: ImportMode = center.store.data.isEmpty ? .replace : .merge
        _mode = State(initialValue: mode)
        _plan = State(initialValue: center.plan(backup, mode: mode))
    }

    var body: some View {
        NavigationStack {
            ThemedList {
                Section {
                    Picker("Art", selection: $mode) {
                        Text("Hinzufügen").tag(ImportMode.merge)
                        Text("Alles ersetzen").tag(ImportMode.replace)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: mode) { plan = center.plan(backup, mode: mode) }
                } footer: {
                    Text(mode == .merge
                        ? "Neue Einträge kommen dazu. Nichts wird gelöscht. Phase und Einstellungen bleiben wie auf diesem iPhone."
                        : "Die Daten auf diesem iPhone werden durch die Datei ersetzt, auch Phase und Einstellungen.")
                }
                Section(backup.exportedAt.flatMap { Day(String($0.prefix(10))) }.map { "Sicherung vom \($0.formatted)" } ?? "Sicherung") {
                    ForEach(plan.rows.filter { $0.inFile > 0 || $0.current > 0 }) { row in
                        LabeledContent(row.title) { Text(detail(row)).multilineTextAlignment(.trailing) }
                    }
                }
                if mode == .replace, !plan.missing.isEmpty {
                    Section("Nicht in der Datei") {
                        Text("Bleibt unverändert: \(plan.missing.formatted(.list(type: .and)))")
                    }
                }
            }
            .navigationTitle("Vorschau")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(mode == .merge ? "Hinzufügen" : "Ersetzen") {
                        if mode == .replace, !center.store.data.isEmpty { isConfirming = true } else { save() }
                    }
                    .confirmationDialog("Alle Daten ersetzen?", isPresented: $isConfirming, titleVisibility: .visible) {
                        Button("Alles ersetzen", role: .destructive, action: save)
                    } message: {
                        Text("Den jetzigen Stand kannst du danach mit «Import rückgängig machen» zurückholen.")
                    }
                }
            }
            .alert("Import nicht gespeichert", isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
                Button("OK") {}
            } message: {
                Text(errorText ?? "")
            }
        }
        .interactiveDismissDisabled(isConfirming)
    }

    private func detail(_ row: ImportPlan.Row) -> String {
        if mode == .replace { return "\(row.inFile) (bisher \(row.current))" }
        var parts = ["\(row.new) neu"]
        if row.existing > 0 { parts.append("\(row.existing) doppelt") }
        if row.unreadable > 0 { parts.append("\(row.unreadable) unvollständig") }
        return parts.joined(separator: " · ")
    }

    private func save() {
        do {
            try center.apply(plan)
            dismiss()
            onFinish(mode == .merge ? "\(plan.newCount) Einträge hinzugefügt." : "Alle Daten aus der Datei sind übernommen.")
        } catch {
            errorText = "Dein bisheriger Stand ist unverändert.\n\(error.localizedDescription)"
        }
    }
}

struct BackupDocument: FileDocument {
    static let readableContentTypes = [UTType.json]
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

extension Day {
    /// Zum Beispiel «29. Dez. 2026»
    var formatted: String {
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted, locale: Locale(identifier: "de_CH"))
        style.timeZone = .gmt
        return Date(timeIntervalSince1970: Double(number) * 86_400).formatted(style)
    }
}
