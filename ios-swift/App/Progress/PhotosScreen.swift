import AlexFitCore
import PhotosUI
import SwiftUI

/// Fortschrittsfotos. Die Auswahl läuft über den Systemdialog, deshalb braucht die App keinen Zugriff auf deine Mediathek.
struct PhotosScreen: View {
    let state: AppState
    let today: Day
    @State private var picked: PhotosPickerItem?
    @State private var draft: PhotoDraft?
    @State private var opened: PhotoEntry?
    @State private var problem: String?

    var body: some View {
        let photos = state.store.data.photos
        ScrollView {
            if photos.isEmpty {
                ContentUnavailableView("Noch keine Fotos", systemImage: "photo.on.rectangle", description: Text("Füge oben ein Foto hinzu. Es bleibt auf diesem iPhone und in deiner Sicherung."))
                    .padding(.top, 60)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    ForEach(photos) { photo in
                        Button { opened = photo } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                PhotoImage(photo: photo, isFull: false)
                                Text(photo.date.text(.dateTime.day().month(.wide).year())).font(.subheadline)
                            }
                        }
                        .buttonStyle(.plain).accessibilityLabel("Foto vom \(photo.date.short)")
                    }
                }
                .padding()
            }
        }
        .screenBackground()
        .navigationTitle("Fotos").navigationBarTitleDisplayMode(.inline)
        .toolbar { PhotosPicker(selection: $picked, matching: .images) { Label("Foto hinzufügen", systemImage: "plus") } }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self), let jpeg = await PhotoDraft.shrink(data) else { problem = "Dieses Bild liess sich nicht lesen."; return }
                draft = PhotoDraft(jpeg: jpeg)
            }
        }
        .sheet(item: $draft) { PhotoForm(state: state, draft: $0, today: today) }
        .sheet(item: $opened) { PhotoDetail(state: state, photo: $0) }
        .problemAlert("Kein Foto hinzugefügt", $problem)
    }
}

struct PhotoDraft: Identifiable {
    let id = UUID()
    let jpeg: Data

    /// Längste Seite 800 Pixel. Das hält Speicher und Sicherung klein; Ort und Kameradaten fallen dabei weg.
    @concurrent static func shrink(_ data: Data) async -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let scale = min(1, 800 / max(image.size.width, image.size.height)), size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.75) { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }
}

private struct PhotoImage: View {
    let photo: PhotoEntry
    let isFull: Bool
    @State private var image: UIImage?
    @State private var isBroken = false
    var body: some View {
        Group {
            if isFull {
                if let image { Image(uiImage: image).resizable().scaledToFit() } else { placeholder.frame(height: 300) }
            } else {
                Color.inset.aspectRatio(0.8, contentMode: .fit).overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } else { placeholder } }
            }
        }
        .clipShape(.rect(cornerRadius: 16))
        .task(id: photo.id) {
            image = photo.jpeg.flatMap(UIImage.init(data:))
            isBroken = image == nil
        }
    }
    private var placeholder: some View {
        VStack { if isBroken { Image(systemName: "photo.badge.exclamationmark"); Text("Nicht lesbar").font(.footnote) } }.foregroundStyle(.secondary).frame(maxWidth: .infinity)
    }
}

private struct PhotoForm: View {
    let state: AppState
    let draft: PhotoDraft
    @State private var date: Date
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss
    init(state: AppState, draft: PhotoDraft, today: Day) { self.state = state; self.draft = draft; _date = State(initialValue: today.noon) }
    var body: some View {
        NavigationStack {
            ThemedForm {
                Section { DatePicker("Aufgenommen am", selection: $date, in: ...max(Date.now, date), displayedComponents: .date) }
                if let image = UIImage(data: draft.jpeg) { Section { Image(uiImage: image).resizable().scaledToFit().clipShape(.rect(cornerRadius: 12)).accessibilityLabel("Ausgewähltes Foto") } }
            }
            .navigationTitle("Foto hinzufügen").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) {
                        problem = state.change { $0.addPhoto(jpeg: draft.jpeg, date: Day(date), id: "p\(CardioModel.milliseconds())") }
                        if problem == nil { dismiss() }
                    } label: { Text("Sichern").onBright() }
                }
            }
            .problemAlert("Nicht gespeichert", $problem)
        }
        .tint(.flame)
    }
}

private struct PhotoDetail: View {
    let state: AppState
    let photo: PhotoEntry
    @State private var asksToDelete = false
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView { PhotoImage(photo: photo, isFull: true).padding().accessibilityLabel("Foto vom \(photo.date.short)") }
                .screenBackground()
                .navigationTitle(photo.date.text(.dateTime.day().month(.wide).year())).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button(role: .confirm) { dismiss() } label: { Text("Fertig").onBright() } }
                    ToolbarItem(placement: .bottomBar) { Button("Foto löschen", systemImage: "trash", role: .destructive) { asksToDelete = true } }
                }
                .alert("Foto löschen?", isPresented: $asksToDelete) {
                    Button("Löschen", role: .destructive) { problem = state.change { $0.deletePhoto(id: photo.id) }; if problem == nil { dismiss() } }
                    Button("Abbrechen", role: .cancel) {}
                } message: { Text("Das Foto wird aus AlexFit entfernt. In deiner Mediathek bleibt es.") }
                .problemAlert("Nicht gelöscht", $problem)
        }
        .tint(.flame)
    }
}
