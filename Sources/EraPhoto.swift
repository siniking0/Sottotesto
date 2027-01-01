import PhotosUI
import SwiftUI

/// Come sta la foto nel riquadro: spostamento (0 = al centro in largo, in cima in alto) e ingrandimento.
struct EraFrame: Codable, Equatable {
    var x = 0.0
    var y = 0.0
    var zoom = 1.0
}

/// La foto riempie sempre il riquadro: lo spostamento si ferma ai bordi.
struct EraImage: View {
    let image: UIImage
    let frame: EraFrame
    let size: CGSize

    static func room(_ image: UIImage, _ zoom: Double, _ size: CGSize) -> (w: CGFloat, h: CGFloat, dx: CGFloat, dy: CGFloat) {
        let k = max(size.width / max(image.size.width, 1), size.height / max(image.size.height, 1)) * zoom
        let w = image.size.width * k, h = image.size.height * k
        return (w, h, max(0, (w - size.width) / 2), max(0, h - size.height))
    }

    var body: some View {
        let r = EraImage.room(image, frame.zoom, size)
        Color.clear.frame(width: size.width, height: size.height)
            .overlay(alignment: .top) {
                Image(uiImage: image).resizable().frame(width: r.w, height: r.h)
                    .offset(x: CGFloat(frame.x) * r.dx, y: -CGFloat(frame.y) * r.dy)
            }
            .clipped()
    }
}

/// Foto scelte dalla galleria, una per era. Restano solo sul telefono.
@MainActor
final class EraPhotos: ObservableObject {
    static let shared = EraPhotos()
    @Published private(set) var stamp = 0
    private var small: [String: UIImage] = [:]
    private var large: [String: UIImage] = [:]
    @Published private(set) var frames: [String: EraFrame] = (UserDefaults.standard.data(forKey: "fotoEre").flatMap { try? JSONDecoder().decode([String: EraFrame].self, from: $0) }) ?? [:]

    func frame(_ era: String) -> EraFrame { frames[era] ?? EraFrame() }

    func setFrame(_ f: EraFrame?, for era: String) {
        frames[era] = f
        if let d = try? JSONEncoder().encode(frames) { UserDefaults.standard.set(d, forKey: "fotoEre") }
    }

    private func file(_ era: String) -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Foto ere", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = era.precomposedStringWithCanonicalMapping.utf8.map { String(format: "%02x", $0) }.joined()
        return dir.appendingPathComponent(name + ".jpg")
    }

    func reload() {
        small = [:]; large = [:]
        frames = (UserDefaults.standard.data(forKey: "fotoEre").flatMap { try? JSONDecoder().decode([String: EraFrame].self, from: $0) }) ?? [:]
        stamp += 1
    }

    func full(_ era: String) -> UIImage? {
        if let hit = large[era] { return hit }
        guard let i = UIImage(contentsOfFile: file(era).path) else { return nil }
        // Decodificata una volta sola, cosi' lo scorrimento non scatta.
        let ready = i.preparingForDisplay() ?? i
        large[era] = ready
        return ready
    }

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
        large[era] = nil
        setFrame(nil, for: era)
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
        large[era] = nil
        setFrame(nil, for: era)
        stamp += 1
    }
}

/// La pagina di un'era nella Home: si tocca per entrare; se manca la foto c'e' il tasto per sceglierla.
struct EraLink: View {
    @ObservedObject private var photos = EraPhotos.shared
    let item: EraItem
    let size: CGSize
    let bottom: CGFloat
    let go: (Place) -> Void
    @State private var picking = false
    @State private var choice: PhotosPickerItem?
    @State private var failed = false

    var body: some View {
        let name = item.album.name
        let photo = photos.full(name)
        let place = Place(kind: .home(disc: item.disc), album: item.album, info: [item.years, item.count].filter { !$0.isEmpty }.joined(separator: " · "))
        EraPage(item: item, size: size, bottom: bottom, photo: photo, frame: photos.frame(name))
            .opens(place) { go(place) }
            .overlay {
                if photo == nil {
                    Button { picking = true } label: {
                        Label("Scegli la foto", systemImage: "photo.badge.plus").font(.headline).padding(.horizontal, 20).frame(minHeight: 50)
                            .foregroundStyle(.white).background(.black.opacity(0.38), in: Capsule())
                    }
                    .buttonStyle(.plain).offset(y: -size.height * 0.1)
                }
            }
            .photosPicker(isPresented: $picking, selection: $choice, matching: .images)
            .onChange(of: choice) { i in
                guard let i else { return }
                Task { failed = !(await photos.save(i, for: item.album.name)); choice = nil }
            }
            .alert("Non riesco ad aprire questa foto. Provane un'altra.", isPresented: $failed) { Button("Ok") {} }
    }
}

/// Dentro l'era: il tasto per cambiare la foto e sistemarla nel riquadro.
struct EraPhotoButton: View {
    @ObservedObject private var photos = EraPhotos.shared
    let era: String
    @State private var show = false

    var body: some View {
        Button { show = true } label: {
            if let i = photos.thumb(era) {
                Image(uiImage: i).resizable().scaledToFill().frame(width: 32, height: 32, alignment: .top).clipShape(Circle())
            } else { Image(systemName: "photo.badge.plus") }
        }
        .accessibilityLabel("Foto dell'era")
        .sheet(isPresented: $show) { EraPhotoEditor(era: era) }
    }
}

struct EraPhotoEditor: View {
    @ObservedObject private var photos = EraPhotos.shared
    @Environment(\.dismiss) private var dismiss
    let era: String
    @State private var item: PhotosPickerItem?
    @State private var frame = EraFrame()
    @State private var from: EraFrame?
    @State private var zoomFrom: Double?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            GeometryReader { g in
                let h = max(200, g.size.height - 150)
                let size = CGSize(width: min(g.size.width - 48, h * 0.61), height: min(h, (g.size.width - 48) / 0.61))
                VStack(spacing: 16) {
                    if let i = photos.full(era) {
                        EraImage(image: i, frame: frame, size: size)
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                            .contentShape(Rectangle())
                            .gesture(drag(i, size).simultaneously(with: pinch))
                            .accessibilityLabel("Foto di " + era)
                        Text("Trascina per spostarla, allarga con due dita per ingrandirla.").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    } else {
                        Spacer()
                        Text("Scegli dalla galleria la foto per " + era + ".").foregroundStyle(.secondary)
                        Spacer()
                    }
                    PhotosPicker(selection: $item, matching: .images) { Text(photos.full(era) == nil ? "Scegli la foto" : "Cambia la foto").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                    if photos.full(era) != nil { Button("Togli la foto", role: .destructive) { photos.remove(era) }.frame(minHeight: 44) }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 24)
            }
            .navigationTitle(era).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fatto") { dismiss() } } }
        }
        // Cosi' trascinare la foto non chiude il pannello.
        .interactiveDismissDisabled(photos.full(era) != nil)
        .onAppear { frame = photos.frame(era) }
        .onChange(of: item) { i in
            guard let i else { return }
            Task { failed = !(await photos.save(i, for: era)); frame = photos.frame(era); item = nil }
        }
        .alert("Non riesco ad aprire questa foto. Provane un'altra.", isPresented: $failed) { Button("Ok") {} }
    }

    private func drag(_ image: UIImage, _ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { v in
                let f = from ?? frame
                from = f
                let r = EraImage.room(image, frame.zoom, size)
                if r.dx > 0 { frame.x = min(1, max(-1, f.x + v.translation.width / r.dx)) }
                if r.dy > 0 { frame.y = min(1, max(0, f.y - v.translation.height / r.dy)) }
            }
            .onEnded { _ in from = nil; photos.setFrame(frame, for: era) }
    }

    private var pinch: some Gesture {
        MagnificationGesture()
            .onChanged { v in
                let z = zoomFrom ?? frame.zoom
                zoomFrom = z
                frame.zoom = min(4, max(1, z * v))
            }
            .onEnded { _ in zoomFrom = nil; photos.setFrame(frame, for: era) }
    }
}
