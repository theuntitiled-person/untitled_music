import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

enum Covers {
    static let dir = docs.appendingPathComponent("Covers")
    static let movies: Set<String> = ["mp4", "mov", "m4v"]

    // The folder is read once and kept, so drawing a list never hits the disk
    private static var listing: [String]?
    private static var images: [String: UIImage] = [:]
    // Songs load several at a time and all ask here
    private static let lock = NSRecursiveLock()

    static func forget() {
        lock.lock(); defer { lock.unlock() }
        listing = nil
        images = [:]
    }

    private static func all() -> [String] {
        lock.lock(); defer { lock.unlock() }
        if let listing { return listing }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        listing = names
        return names
    }

    static func stamp() -> String { all().sorted().joined(separator: ",") }
    static func name(_ key: String) -> String { key.replacingOccurrences(of: "/", with: "-") }
    static func still(_ key: String) -> URL { dir.appendingPathComponent(name(key) + ".jpg") }
    static func hasStill(_ key: String) -> Bool { all().contains(name(key) + ".jpg") }

    static func files(_ key: String) -> [URL] {
        let n = name(key)
        let plain = Set((["jpg"] + movingTypes).map { n + "." + $0 })
        return all().filter { plain.contains($0) || $0.hasPrefix(n + "~") }.map { dir.appendingPathComponent($0) }
    }

    static func video(_ key: String) -> URL? {
        files(key).first { movies.contains($0.pathExtension.lowercased()) }
    }

    static func image(_ key: String) -> UIImage? {
        lock.lock(); defer { lock.unlock() }
        if let found = images[key] { return found }
        guard hasStill(key), let made = UIImage(contentsOfFile: still(key).path) else { return nil }
        images[key] = made
        return made
    }

    // Custom covers follow an album when it is renamed
    static func copy(album old: String, to new: String) {
        for kind in ["album ", "banner "] where files(kind + new).isEmpty {
            for file in files(kind + old) {
                let ending = String(file.lastPathComponent.dropFirst(name(kind + old).count))
                try? FileManager.default.copyItem(at: file, to: dir.appendingPathComponent(name(kind + new) + ending))
            }
        }
        forget()
    }

    static func clear(_ key: String) {
        for file in files(key) { try? FileManager.default.removeItem(at: file) }
        forget()
    }

    static func save(_ src: URL, key: String) async {
        let ok = src.startAccessingSecurityScopedResource()
        defer { if ok { src.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let kind = src.pathExtension.lowercased()
        let isVideo = movies.contains(kind)
        var picture: UIImage?
        if isVideo {
            picture = await firstFrame(src)
        } else if let data = try? Data(contentsOf: src) {
            picture = UIImage(data: data)
        }
        guard let jpg = picture?.jpegData(compressionQuality: 0.9) else { return }
        clear(key)
        try? jpg.write(to: still(key))
        // A new name each time, so the screen and Lock Screen notice the change
        let fresh = dir.appendingPathComponent("\(name(key))~\(UUID().uuidString).mp4")
        if kind == "gif" {
            do { try await gifToVideo(src, fresh) } catch {
                // Never leave half a video behind; keep the GIF so it's tried again on the next load
                try? fm.removeItem(at: fresh)
                try? fm.copyItem(at: src, to: fresh.deletingPathExtension().appendingPathExtension("gif"))
            }
        } else if isVideo {
            try? fm.copyItem(at: src, to: fresh.deletingPathExtension().appendingPathExtension(kind))
        }
        forget()
    }
}

struct CoverPicker: ViewModifier {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    let key: String
    @Binding var picking: Bool

    func body(content: Content) -> some View {
        content.fileImporter(isPresented: $picking, allowedContentTypes: [.image, .movie]) { result in
            guard case .success(let url) = result else { return }
            Task {
                await Covers.save(url, key: key)
                await library.load(force: true)
                player.refresh(library.tracks)
                // Prepare the Lock Screen videos now so playing doesn't have to wait
                if let track = library.tracks.first(where: { key == "album " + $0.album || key == "banner " + $0.album }) {
                    _ = try? await lockClips(track)
                }
            }
        }
    }
}

struct CoverButton: View {
    let key: String
    @State private var picking = false

    var body: some View {
        Button { picking = true } label: {
            Image(systemName: "plus").font(.title3.bold()).foregroundStyle(.white)
                .frame(width: 44, height: 44).glassEffect()
        }
        .buttonStyle(.borderless).accessibilityLabel("Choose cover")
        .modifier(CoverPicker(key: key, picking: $picking))
    }
}

struct CoverChoices: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    let album: String
    let pick: (String) -> Void

    var body: some View {
        Button("Square cover (library)", systemImage: "square") { pick("album " + album) }
        Button("Banner cover (album page)", systemImage: "rectangle.portrait") { pick("banner " + album) }
        if !Covers.files("album " + album).isEmpty || !Covers.files("banner " + album).isEmpty {
            Button("Remove custom covers", systemImage: "arrow.uturn.backward", role: .destructive) {
                Covers.clear("album " + album)
                Covers.clear("banner " + album)
                Task {
                    await library.load(force: true)
                    player.refresh(library.tracks)
                }
            }
        }
    }
}
