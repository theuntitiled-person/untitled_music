import SwiftUI

struct SettingsPage: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var history: History
    @ObservedObject private var eq = Equalizer.shared
    @AppStorage("advanced") private var advanced = false
    @AppStorage("showReplay") private var showReplay = true
    @State private var used = ""
    @State private var cached = ""
    @State private var songSearch = ""

    var body: some View {
        List {
            Section {
                LabeledContent("Songs", value: "\(library.tracks.count)")
                LabeledContent("Albums", value: "\(library.albums.count)")
                LabeledContent("Music", value: used)
            }
            Section {
                Toggle("Autoplay", systemImage: "infinity", isOn: $player.autoplay)
            } footer: {
                Text("Keeps playing similar songs when the queue runs out.")
            }
            Section {
                NavigationLink { EqualizerPage() } label: {
                    LabeledContent { Text(eq.on ? eq.name : "Off") } label: { Label("Equalizer", systemImage: "slider.vertical.3") }
                }
            } footer: {
                Text("Changes the bass, vocals and treble.")
            }
            Section {
                Toggle("Match volume", systemImage: "speaker.wave.2", isOn: $player.matched)
            } footer: {
                Text("Turns loud songs down so every song plays about as loud.")
            }
            Section {
                Toggle("Your Replay", systemImage: "chart.bar.xaxis", isOn: $showReplay)
            } footer: {
                Text("Shows your top songs, artists and albums on Home.")
            }
            Section {
                Button("Rescan library", systemImage: "arrow.clockwise") {
                    Covers.forget()
                    Task { await library.load(force: true); measure() }
                }
                Button("Clear prepared Lock Screen videos", systemImage: "trash") {
                    clearCache()
                    measure()
                }
                Button("Clear play history", systemImage: "clock.arrow.circlepath") {
                    history.forget()
                }
            } footer: {
                Text("Prepared videos use \(cached). They are made again the next time a song plays.")
            }
            BackupRows()
            Section {
                Toggle("Advanced options", isOn: $advanced)
            } footer: {
                Text("Dolby Atmos controls, and editing how your music is labeled. Your files aren't changed.")
            }
            if advanced {
                Section {
                    NavigationLink { AtmosPage() } label: { Label("Dolby Atmos", systemImage: "hifispeaker.2") }
                } footer: {
                    Text("How Atmos plays, what's playing now, and speaker levels.")
                }
                Section("Albums") {
                    ForEach(library.albums) { album in
                        NavigationLink(album.name.isEmpty ? "Unknown album" : album.name) {
                            TagEditor(songs: album.tracks, isAlbum: true)
                        }
                    }
                }
                Section("Songs") {
                    ForEach(library.tracks.filter {
                        songSearch.isEmpty || $0.title.localizedCaseInsensitiveContains(songSearch)
                    }) { t in
                        NavigationLink(t.title) { TagEditor(songs: [t]) }
                    }
                }
            }
        }
        .navigationTitle("Settings")
        .searchable(text: $songSearch, prompt: "Find a song to edit")
        .task { measure() }
    }

    func measure() {
        used = size(of: docs)
        cached = size(of: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0])
    }

    func size(of folder: URL) -> String {
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey])?
            .allObjects as? [URL] ?? []
        let total = files.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        return ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
    }

    func clearCache() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let files = (try? FileManager.default.contentsOfDirectory(at: caches, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "mp4" { try? FileManager.default.removeItem(at: file) }
    }
}

// Edits one song, or every song in an album. Only fields you change are saved.
struct TagEditor: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) private var dismiss
    let songs: [Track]
    var isAlbum = false
    @State private var square = false
    @State private var title = ""
    @State private var artist = ""
    @State private var album = ""
    @State private var genre = ""
    @State private var year = ""
    @State private var badge = "keep"
    @State private var filing = ""

    var body: some View {
        Form {
            Section {
                if songs.count == 1 { field("Title", $title) }
                field("Album", $album)
                field("Artist", $artist)
                field("Genre", $genre)
                field("Year", $year)
            } footer: {
                Text(songs.count == 1 ? "" : "Applies to all \(songs.count) songs in this album.")
            }
            if isAlbum {
                Section {
                    Picker("Files under", selection: $filing) {
                        ForEach(choices, id: \.self) { Text($0.isEmpty ? "Unknown artist" : $0) }
                    }
                } footer: {
                    Text("Which artist this album appears under in your library.")
                }
                Section {
                    Toggle("Square cover", isOn: $square).disabled(animated)
                } footer: {
                    Text(animated ? "Not available because this album has a video or GIF cover."
                         : "Shows a square cover on the album page, Now Playing and Lock Screen.")
                }
            }
            Section {
                Picker("Quality label", selection: $badge) {
                    Text("Don't change").tag("keep")
                    Text("Automatic").tag("auto")
                    ForEach(["Dolby Atmos", "Dolby Digital Plus", "Lossless"], id: \.self) { Text($0).tag($0) }
                    Text("No label").tag("")
                }
            } footer: {
                Text("This changes the label only, not how the song sounds.")
            }
            Button("Reset to original", role: .destructive) { finish { await library.reset(songs) } }
        }
        .navigationTitle(isAlbum ? "Edit album" : "Edit song")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Save") {
                let change = TagEdit(title: changed(title, \.title), artist: changed(artist, \.artist),
                                     album: changed(album, \.album), genre: changed(genre, \.genre),
                                     year: changed(year, \.year), badge: badge == "keep" ? nil : badge,
                                     square: square == wasSquare ? nil : square,
                                     albumArtist: filing == wasFiling ? nil : filing)
                finish { await library.save(change, for: songs) }
            }
        }
        .onAppear {
            title = shared(\.title); artist = shared(\.artist); album = shared(\.album)
            genre = shared(\.genre); year = shared(\.year)
            square = wasSquare
            filing = wasFiling
        }
    }

    var wasFiling: String { songs.first?.filedUnder ?? "" }
    var choices: [String] {
        var names = Set(library.artists)
        for s in songs { names.insert(s.artist); names.insert(s.filedUnder) }
        return names.filter { !$0.isEmpty }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    var animated: Bool { songs.contains { $0.video != nil || $0.bannerVideo != nil } }
    var wasSquare: Bool { !songs.isEmpty && songs.allSatisfy(\.square) }

    func field(_ label: String, _ text: Binding<String>) -> some View {
        LabeledContent(label) { TextField("Keep as is", text: text).multilineTextAlignment(.trailing) }
    }

    func shared(_ path: KeyPath<Track, String>) -> String {
        let values = Set(songs.map { $0[keyPath: path] })
        return values.count == 1 ? values.first ?? "" : ""
    }

    func changed(_ value: String, _ path: KeyPath<Track, String>) -> String? {
        value.isEmpty || value == shared(path) ? nil : value
    }

    func finish(_ work: @escaping () async -> Void) {
        Task {
            await work()
            player.refresh(library.tracks)
            dismiss()
        }
    }
}
