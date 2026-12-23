import SwiftUI

// Recently played, Most played, Recently added, Favorites
struct SmartKind: Identifiable, Hashable {
    let id: String
    let title: String
    let icon: String

    static let recent = SmartKind(id: "recent", title: "Recently played", icon: "clock.arrow.circlepath")
    static let most = SmartKind(id: "most", title: "Most played", icon: "chart.bar.fill")
    static let newest = SmartKind(id: "newest", title: "Recently added", icon: "sparkles")
    static let loved = SmartKind(id: "loved", title: "Favorites", icon: "star.fill")
    static let all: [SmartKind] = [.recent, .most, .newest, .loved]
}

struct SmartRow: View {
    let kind: SmartKind
    var body: some View {
        Label(kind.title, systemImage: kind.icon)
            .font(.body.weight(.medium))
            .foregroundStyle(.pink)
    }
}

struct SmartPage: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var history: History
    let kind: SmartKind

    var songs: [Track] {
        switch kind.id {
        case "recent": return history.recent(library.tracks)
        case "most": return history.most(library.tracks)
        case "newest": return history.newest(library.tracks)
        default: return library.favorites.map { library.songs(in: $0) } ?? []
        }
    }

    var body: some View {
        let list = songs
        List {
            if !list.isEmpty {
                PlayButtons(tracks: list, tint: .darkGray, icon: "shuffle") {
                    player.play(list, at: 0, shuffling: true)
                }
            }
            ForEach(Array(list.enumerated()), id: \.element.id) { i, t in
                TrackRow(track: t, playlist: kind.id == "loved" ? library.favorites?.id : nil) {
                    player.play(list, at: i, shuffling: false)
                }
            }
            if !list.isEmpty { Summary(tracks: list) }
        }
        .page(list.first?.tint ?? .darkGray)
        .overlay {
            if list.isEmpty {
                ContentUnavailableView(kind.title, systemImage: kind.icon, description: Text(hint))
            }
        }
        .navigationTitle(kind.title).navigationBarTitleDisplayMode(.inline)
    }

    var hint: String {
        switch kind.id {
        case "recent": return "Songs you play show up here."
        case "most": return "Your most played songs show up here."
        case "newest": return "Songs you add show up here, newest first."
        default: return "Tap the star on a song to add it here."
        }
    }
}

struct SongsPage: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var history: History
    @AppStorage("songSort") private var sort = "title"

    var songs: [Track] {
        switch sort {
        case "artist": return library.tracks.sorted { order($0.artist, $1.artist) }
        case "album": return library.tracks
        case "added": return library.tracks.sorted { $0.added > $1.added }
        case "plays": return library.tracks.sorted { history.count($0) > history.count($1) }
        default: return library.tracks.sorted { order($0.title, $1.title) }
        }
    }

    func order(_ a: String, _ b: String) -> Bool { a.localizedStandardCompare(b) == .orderedAscending }

    var body: some View {
        let list = songs
        List {
            PlayButtons(tracks: list, tint: .darkGray, icon: "shuffle") { player.play(list, at: 0, shuffling: true) }
            ForEach(Array(list.enumerated()), id: \.element.id) { i, t in
                TrackRow(track: t) { player.play(list, at: i, shuffling: false) }
            }
            Summary(tracks: list)
        }
        .page(.darkGray)
        .navigationTitle("All songs").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu("Sort", systemImage: "arrow.up.arrow.down") {
                Picker("Sort", selection: $sort) {
                    Text("Title").tag("title")
                    Text("Artist").tag("artist")
                    Text("Album").tag("album")
                    Text("Recently added").tag("added")
                    Text("Most played").tag("plays")
                }
            }
        }
    }
}

struct GenresPage: View {
    @EnvironmentObject var library: Library

    var genres: [String] {
        Set(library.tracks.map(\.genre)).filter { !$0.isEmpty }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    var body: some View {
        List(genres, id: \.self) { genre in
            NavigationLink(value: Place.genre(genre)) {
                HStack {
                    Text(genre)
                    Spacer()
                    Text("\(library.tracks.filter { $0.genre == genre }.count)").foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Genres").navigationBarTitleDisplayMode(.inline)
        .overlay {
            if genres.isEmpty {
                ContentUnavailableView("No genres", systemImage: "guitars",
                                       description: Text("Set a genre in Settings under Advanced options."))
            }
        }
    }
}

struct GenrePage: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    let name: String

    var body: some View {
        let list = library.tracks.filter { $0.genre == name }
        List {
            PlayButtons(tracks: list, tint: list.first?.tint ?? .darkGray, icon: "shuffle") {
                player.play(list, at: 0, shuffling: true)
            }
            ForEach(Array(list.enumerated()), id: \.element.id) { i, t in
                TrackRow(track: t) { player.play(list, at: i, shuffling: false) }
            }
            Summary(tracks: list)
        }
        .page(list.first?.tint ?? .darkGray)
        .navigationTitle(name).navigationBarTitleDisplayMode(.inline)
    }
}

struct SongInfo: View {
    @EnvironmentObject var history: History
    let track: Track
    @State private var rows: [Row] = []

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Title", value: track.title)
                    LabeledContent("Artist", value: track.artist)
                    if !track.album.isEmpty { LabeledContent("Album", value: track.album) }
                    if !track.genre.isEmpty { LabeledContent("Genre", value: track.genre) }
                    if !track.year.isEmpty { LabeledContent("Year", value: track.year) }
                    if track.number > 0 { LabeledContent("Track", value: "\(track.number)") }
                    LabeledContent("Length", value: timeText(track.seconds))
                    LabeledContent("Plays", value: "\(history.count(track))")
                }
                Section("Sound quality") {
                    ForEach(rows, id: \.label) { LabeledContent($0.label, value: $0.value) }
                }
                Section("File") {
                    Text(track.url.lastPathComponent).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Song info").navigationBarTitleDisplayMode(.inline)
        }
        .task { rows = await soundQuality(track.url) }
    }
}
