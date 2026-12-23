import SwiftUI
import UniformTypeIdentifiers

struct Backup: Codable {
    var playlists: [Playlist]
    var edits: [String: TagEdit]
    var plays: [String: Play]
    var offsets: [String: Double]
    var lyrics: [String: String]
    // Missing in backups from before v46
    var pins: [String]?

    @MainActor static func make() -> Backup {
        let library = Library.shared
        var lyrics: [String: String] = [:]
        for t in library.tracks { lyrics[t.key] = try? String(contentsOf: LyricFile.url(t), encoding: .utf8) }
        return Backup(playlists: library.playlists, edits: library.edits, plays: History.shared.plays,
                      offsets: UserDefaults.standard.dictionary(forKey: "lyricOffsets") as? [String: Double] ?? [:], lyrics: lyrics, pins: Pins.shared.list)
    }

    // Adds to what's here. Lyrics already in the app are kept, and nothing is deleted.
    @MainActor func restore() async {
        let library = Library.shared
        for p in playlists {
            if let i = library.playlists.firstIndex(where: { $0.id == p.id }) { library.playlists[i] = p }
            else if p.name == "Favorites", let mine = library.favorites { library.change(mine.id) { $0.songs += p.songs } }
            else { library.playlists.append(p) }
        }
        History.shared.merge(plays)
        Pins.shared.merge(pins ?? [])
        var all = UserDefaults.standard.dictionary(forKey: "lyricOffsets") ?? [:]
        all.merge(offsets) { mine, _ in mine }
        UserDefaults.standard.set(all, forKey: "lyricOffsets")
        for t in library.tracks {
            if let text = lyrics[t.key], !FileManager.default.fileExists(atPath: LyricFile.url(t).path) {
                try? LyricFile.write(text, for: t)
            }
        }
        await library.merge(edits)
        Player.shared.refresh(library.tracks)
    }
}

struct BackupFile: FileDocument {
    static let readableContentTypes = [UTType.json]
    let data: Data
    init(_ backup: Backup) { data = (try? JSONEncoder().encode(backup)) ?? Data() }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct BackupRows: View {
    @State private var file: BackupFile?
    @State private var saving = false
    @State private var opening = false
    @State private var message = ""
    @State private var telling = false

    var body: some View {
        Section {
            Button("Back up", systemImage: "square.and.arrow.up") { file = BackupFile(.make()); saving = true }
                .fileExporter(isPresented: $saving, document: file, contentType: .json, defaultFilename: "Untitled Player backup") { result in
                    switch result {
                    case .success: tell("Backup saved.")
                    case .failure(let error): tell("The backup wasn't saved. \(error.localizedDescription)")
                    }
                }
            Button("Restore a backup", systemImage: "square.and.arrow.down") { opening = true }
                .fileImporter(isPresented: $opening, allowedContentTypes: [.json]) { result in
                    if case .success(let url) = result { restore(url) }
                }
        } header: { Text("Backup") } footer: {
            Text("Saves playlists, favorites, pins, edits, play counts and lyrics. Songs and covers aren't included. Save it to iCloud Drive or another folder, because deleting the app deletes its own folder. To restore, add your songs first.")
        }
        .alert(message, isPresented: $telling) { Button("OK") {} }
    }

    func tell(_ text: String) { message = text; telling = true }

    func restore(_ url: URL) {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        do {
            let backup = try JSONDecoder().decode(Backup.self, from: Data(contentsOf: url))
            Task { await backup.restore(); tell("Backup restored.") }
        } catch { tell("That file isn't an Untitled Player backup.") }
    }
}
