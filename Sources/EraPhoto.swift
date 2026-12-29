import PhotosUI
import SwiftUI

/// Foto scelte dalla galleria, una per era. Restano solo sul telefono.
@MainActor
final class EraPhotos: ObservableObject {
    static let shared = EraPhotos()
    @Published private(set) var stamp = 0
    private var small: [String: UIImage] = [:]

    private func file(_ era: String) -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Foto ere", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = era.precomposedStringWithCanonicalMapping.utf8.map { String(format: "%02x", $0) }.joined()
        return dir.appendingPathComponent(name + ".jpg")
    }

    func full(_ era: String) -> UIImage? { UIImage(contentsOfFile: file(era).path) }

    func thumb(_ era: String) -> UIImage? {
        if let hit = small[era] { return hit }
        guard let i = full(era) else { return nil }
        let s = Covers.shrink(i, 360)
        small[era] = s
        return s
    }

    func save(_ item: PhotosPickerItem, for era: String) async -> Bool {
        guard let d = try? await item.loadTransferable(type: Data.self), let i = UIImage(data: d),
              let j = Covers.shrink(i, 1600).jpegData(compressionQuality: 0.88), (try? j.write(to: file(era), options: .atomic)) != nil else { return false }
        small[era] = nil
        stamp += 1
        return true
    }

    #if DEBUG
    /// Solo per le schermate di prova: una sagoma disegnata al posto della foto.
    func sample(_ eras: [String]) async {
        for e in eras {
            let i = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 400)).image { c in
                UIColor.systemGray.setFill(); c.fill(CGRect(x: 0, y: 0, width: 300, height: 400))
                UIColor.black.setFill(); c.cgContext.fillEllipse(in: CGRect(x: 90, y: 50, width: 120, height: 150)); c.cgContext.fillEllipse(in: CGRect(x: 20, y: 220, width: 260, height: 300))
            }
            try? i.jpegData(compressionQuality: 0.8)?.write(to: file(e))
        }
        stamp += 1
    }
    #endif

    func remove(_ era: String) {
        try? FileManager.default.removeItem(at: file(era))
        small[era] = nil
        stamp += 1
    }
}

/// La fascia di un'era nella Home: si tocca per entrare, si tiene premuta per la foto.
struct EraLink: View {
    @ObservedObject private var photos = EraPhotos.shared
    let album: Album
    let years: String
    @State private var picking = false
    @State private var item: PhotosPickerItem?
    @State private var failed = false

    var body: some View {
        NavigationLink { EraView(name: album.name) } label: { EraBand(album: album, years: years, photo: photos.thumb(album.name)) }
            .buttonStyle(.plain)
            .contextMenu {
                Button { picking = true } label: { Label(photos.thumb(album.name) == nil ? "Scegli la foto" : "Cambia la foto", systemImage: "photo") }
                if photos.thumb(album.name) != nil {
                    Button(role: .destructive) { photos.remove(album.name) } label: { Label("Togli la foto", systemImage: "trash") }
                }
            }
            .photosPicker(isPresented: $picking, selection: $item, matching: .images)
            .onChange(of: item) { i in
                guard let i else { return }
                Task { failed = !(await photos.save(i, for: album.name)); item = nil }
            }
            .alert("Non riesco ad aprire questa foto. Provane un'altra.", isPresented: $failed) { Button("Ok") {} }
    }
}

/// Dentro l'era: la foto in grande, e il tasto per sceglierla o cambiarla.
struct EraPhotoButton: View {
    @ObservedObject private var photos = EraPhotos.shared
    let era: String
    @State private var show = false
    @State private var item: PhotosPickerItem?

    var body: some View {
        Button { show = true } label: {
            if let i = photos.thumb(era) {
                Image(uiImage: i).resizable().scaledToFill().frame(width: 32, height: 32, alignment: .top).clipShape(Circle())
            } else { Image(systemName: "person.crop.square") }
        }
        .accessibilityLabel("Foto dell'era")
        .sheet(isPresented: $show) {
            VStack(spacing: 20) {
                if let i = photos.full(era) {
                    Image(uiImage: i).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                } else {
                    Text("Scegli dalla galleria la foto di Yeat che vuoi vedere accanto a " + era + ".").multilineTextAlignment(.center).foregroundStyle(.secondary)
                }
                PhotosPicker(selection: $item, matching: .images) { Text(photos.thumb(era) == nil ? "Scegli la foto" : "Cambia la foto").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                if photos.thumb(era) != nil { Button("Togli la foto", role: .destructive) { photos.remove(era) }.frame(minHeight: 44) }
            }
            .padding(24)
            .presentationDragIndicator(.visible)
        }
        .onChange(of: item) { i in
            guard let i else { return }
            Task { _ = await photos.save(i, for: era); item = nil }
        }
    }
}
