import SwiftUI

struct LyricHit: Identifiable {
    let track: Track
    let line: LyricLine
    var id: URL { track.id }
}

struct SearchPage: View {
    @EnvironmentObject var library: Library
    @AppStorage("recentSearches") private var saved = ""
    @State private var text = ""
    @State private var lyrics: [URL: [LyricLine]] = [:]

    var recents: [String] { saved.split(separator: "\n").map(String.init) }

    func has(_ s: String) -> Bool { s.localizedCaseInsensitiveContains(text) }
    var songs: [Track] {
        text.isEmpty ? [] : library.tracks.filter { has($0.title) || has($0.artist) || has($0.album) }
    }
    var albums: [Album] { text.isEmpty ? [] : library.albums.filter { has($0.name) || has($0.artist) } }
    // One or two letters would match nearly every song
    var hits: [LyricHit] {
        guard text.count > 2 else { return [] }
        return Array(library.tracks.lazy.compactMap { t in
            lyrics[t.id]?.first { has($0.text) }.map { LyricHit(track: t, line: $0) }
        }.prefix(30))
    }

    var body: some View {
        let songs = songs, albums = albums, hits = hits
        List {
            if text.isEmpty { start } else {
                if !albums.isEmpty { Section("Albums") { ForEach(albums) { albumRow($0) } } }
                if !songs.isEmpty {
                    Section("Songs") {
                        ForEach(Array(songs.enumerated()), id: \.element.id) { i, t in
                            TrackRow(track: t) { remember(); Player.shared.play(songs, at: i, shuffling: false) }
                        }
                    }
                }
                if !hits.isEmpty { Section("Lyrics") { ForEach(hits) { hitRow($0) } } }
            }
        }
        .overlay {
            if library.tracks.isEmpty {
                ContentUnavailableView("Search your music", systemImage: "magnifyingglass",
                                       description: Text("Find songs, artists, albums and lyrics."))
            } else if !text.isEmpty && songs.isEmpty && albums.isEmpty && hits.isEmpty {
                ContentUnavailableView.search(text: text)
            }
        }
        .navigationTitle("Search")
        .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Songs, artists, albums, lyrics")
        .onSubmit(of: .search, remember)
        // Runs each time the page appears, so lyrics you just edited are found
        .task(id: library.version) {
            let tracks = library.tracks
            lyrics = await Task.detached {
                Dictionary(tracks.map { ($0.id, LyricFile.parse(LyricFile.raw($0))) }, uniquingKeysWith: { a, _ in a })
            }.value
        }
    }

    @ViewBuilder var start: some View {
        if !recents.isEmpty {
            Section {
                ForEach(recents, id: \.self) { word in
                    Button { text = word } label: { Label(word, systemImage: "clock").foregroundStyle(.white) }
                }
            } header: {
                HStack {
                    Text("Recent searches")
                    Spacer()
                    Button("Clear") { saved = "" }.font(.subheadline)
                }
            }
        }
        let genres = Dictionary(grouping: library.tracks, by: \.genre).filter { !$0.key.isEmpty }
            .sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
        if !genres.isEmpty {
            Section("Browse genres") {
                ForEach(genres, id: \.key) { name, tracks in
                    NavigationLink(value: Place.genre(name)) {
                        HStack(spacing: 12) {
                            Art(image: tracks.first { $0.art != nil }?.art).frame(width: 44)
                            Text(name)
                        }
                    }
                }
            }
        }
    }

    func albumRow(_ album: Album) -> some View {
        NavigationLink(value: Place.album(album.name)) {
            HStack(spacing: 12) {
                Art(image: album.first?.art).frame(width: 48)
                VStack(alignment: .leading) {
                    Text(album.name.isEmpty ? "Unknown album" : album.name).lineLimit(1)
                    Text(album.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
    }

    // Starts at the matching line when the lyrics are synced
    func hitRow(_ hit: LyricHit) -> some View {
        Button {
            remember()
            Player.shared.play([hit.track], at: 0, shuffling: false)
            if let time = hit.line.time { Player.shared.seek(max(time + LyricFile.offset(hit.track), 0)) }
        } label: {
            HStack(spacing: 12) {
                Art(image: hit.track.art).frame(width: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(hit.track.title).lineLimit(1)
                    Text("“\(hit.line.text)”").font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 0)
            }.contentShape(Rectangle())
        }.foregroundStyle(.white)
    }

    func remember() {
        let word = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty else { return }
        saved = ([word] + recents.filter { $0.localizedCaseInsensitiveCompare(word) != .orderedSame }).prefix(8).joined(separator: "\n")
    }
}
