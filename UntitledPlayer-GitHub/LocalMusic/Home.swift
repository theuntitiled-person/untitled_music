import SwiftUI

struct Mix: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let tracks: [Track]
}

// Mixes change once a day. Each song gets a fixed position for the day, so a mix
// doesn't reorder itself while you listen to it.
@MainActor func makeMixes(_ library: Library, _ history: History) -> [Mix] {
    let day = Int(Calendar.current.startOfDay(for: Date()).timeIntervalSince1970)
    func pick(_ id: String, _ songs: [Track], _ limit: Int = 25) -> [Track] {
        songs.map { ($0, stableHash("\(day)|\(id)|\($0.key)")) }
            .sorted { $0.1 < $1.1 }.prefix(limit).map(\.0)
    }
    var made: [Mix] = []

    let loved = library.favorites.map { library.songs(in: $0) } ?? []
    var seen = Set<URL>()
    let top = (loved + history.most(library.tracks, limit: 30)).filter { seen.insert($0.id).inserted }
    if top.count >= 5 {
        made.append(Mix(id: "favorites", title: "Favorites mix", subtitle: "Songs you love and play most", tracks: pick("favorites", top)))
    }

    let monthAgo = Date().addingTimeInterval(-30 * 86400)
    let forgotten = library.tracks.filter { history.count($0) > 0 && history.last($0) < monthAgo }
    if forgotten.count >= 5 {
        made.append(Mix(id: "forgotten", title: "Forgotten songs", subtitle: "Not played in a month", tracks: pick("forgotten", forgotten)))
    }

    let unheard = library.tracks.filter { history.count($0) == 0 }
    if unheard.count >= 5 {
        made.append(Mix(id: "unheard", title: "Not played yet", subtitle: "Songs waiting for a listen", tracks: pick("unheard", unheard)))
    }

    let byArtist = Dictionary(grouping: library.tracks, by: \.filedUnder).filter { !$0.key.isEmpty && $0.value.count >= 5 }
    for (name, songs) in ranked(byArtist, history).prefix(5) {
        made.append(Mix(id: "artist " + name, title: "\(name) mix", subtitle: "\(songs.count) songs to draw from", tracks: pick(name, songs)))
    }
    let byGenre = Dictionary(grouping: library.tracks, by: \.genre).filter { !$0.key.isEmpty && $0.value.count >= 8 }
    for (name, songs) in ranked(byGenre, history).prefix(4) {
        made.append(Mix(id: "genre " + name, title: "\(name) mix", subtitle: "\(songs.count) songs to draw from", tracks: pick(name, songs)))
    }
    return made
}

@MainActor private func ranked(_ groups: [String: [Track]], _ history: History) -> [(String, [Track])] {
    groups.map { (name: $0.key, songs: $0.value, plays: $0.value.reduce(0) { $0 + history.count($1) }) }
        .sorted { ($0.plays, $0.songs.count, $1.name) > ($1.plays, $1.songs.count, $0.name) }
        .map { ($0.name, $0.songs) }
}

// Swift's own hash changes on every launch, which would reshuffle the mixes
func stableHash(_ text: String) -> UInt64 {
    var h = text.utf8.reduce(14695981039346656037 as UInt64) { ($0 ^ UInt64($1)) &* 1099511628211 }
    h = (h ^ (h >> 33)) &* 0xff51afd7ed558ccd
    return h ^ (h >> 33)
}

struct HomePage: View {
    @AppStorage("showReplay") private var showReplay = true
    @EnvironmentObject var library: Library
    @EnvironmentObject var history: History

    var recentAlbums: [Album] {
        let byName = Dictionary(library.albums.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        var seen = Set<String>()
        return history.recent(library.tracks, limit: 200).map(\.album)
            .filter { seen.insert($0).inserted }.prefix(10).compactMap { byName[$0] }
    }

    var body: some View {
        let picks = makePicks(library, history)
        let mixes = makeMixes(library, history)
        let recent = recentAlbums
        let newest = library.albums.sorted { $0.added > $1.added }.prefix(10)
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if !picks.isEmpty { PicksShelf(picks: picks) }
                if !mixes.isEmpty {
                    shelf("Made for you") {
                        ForEach(mixes) { mix in
                            NavigationLink(value: Place.mix(mix.id)) { MixCard(mix: mix) }
                                .contextMenu { playButtons(mix.tracks) }
                        }
                    }
                }
                if !recent.isEmpty { shelf("Jump back in") { ForEach(recent) { albumCard($0) } } }
                if !newest.isEmpty { shelf("Recently added") { ForEach(newest) { albumCard($0) } } }
                if showReplay && !history.plays.isEmpty && !library.tracks.isEmpty { replayLink }
            }
            .padding(.vertical, 8).padding(.bottom, 28)
        }
        .buttonStyle(Press())
        .overlay {
            if library.tracks.isEmpty {
                ContentUnavailableView(library.loading ? "Reading your music" : "No music yet", systemImage: "music.note.house",
                                       description: Text(library.loading ? "One moment." : "Add songs from the Library tab."))
            }
        }
        .navigationTitle("Home")
        .refreshable { await library.load(force: true) }
    }

    func shelf<V: View>(_ title: String, @ViewBuilder _ content: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Heading(title: title).padding(.horizontal)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 16) { content() }.padding(.horizontal).padding(.vertical, 4)
            }.scrollIndicators(.hidden)
        }
    }

    func albumCard(_ album: Album) -> some View {
        NavigationLink(value: Place.album(album.name)) {
            Card(image: album.first?.art, video: album.squareVideo, title: album.name.isEmpty ? "Unknown album" : album.name, subtitle: album.artist)
                .frame(width: 150)
        }
        .contextMenu {
            playButtons(album.tracks)
            PinButton(place: .album(album.name))
        }
    }

    @ViewBuilder func playButtons(_ tracks: [Track]) -> some View {
        Button("Play", systemImage: "play") { Player.shared.play(tracks, at: 0, shuffling: false) }
        Button("Shuffle", systemImage: "shuffle") { Player.shared.play(tracks, at: 0, shuffling: true) }
    }

    var replayLink: some View {
        NavigationLink(value: Place.replay) { ReplayBanner() }.padding(.horizontal)
    }
}

// Up to four different covers, with the mix's name over them
struct MixCard: View {
    let mix: Mix

    var covers: [UIImage] {
        var seen = Set<String>()
        return mix.tracks.filter { $0.art != nil && seen.insert($0.album).inserted }.prefix(4).compactMap(\.art)
    }

    var body: some View {
        let art = covers
        let tint = Color(mix.tracks.first?.tint ?? .darkGray)
        Group {
            if art.count == 4 {
                VStack(spacing: 0) {
                    HStack(spacing: 0) { tile(art[0]); tile(art[1]) }
                    HStack(spacing: 0) { tile(art[2]); tile(art[3]) }
                }
            } else if let one = art.first { tile(one) } else { tint }
        }
        .frame(width: 210, height: 210)
        .overlay { LinearGradient(colors: [.clear, tint.opacity(0.95)], startPoint: .center, endPoint: .bottom) }
        .overlay(alignment: .bottomLeading) {
            VStack(alignment: .leading, spacing: 2) {
                Text(mix.title).font(.headline)
                Text(mix.subtitle).font(.caption).opacity(0.8)
            }
            .lineLimit(1).foregroundStyle(.white).padding(14)
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    func tile(_ image: UIImage) -> some View {
        Color.clear.overlay { Image(uiImage: image).resizable().scaledToFill() }.clipped()
    }
}

struct MixPage: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    let id: String
    @State private var mix: Mix?

    var body: some View {
        let list = mix?.tracks ?? []
        List {
            if let mix {
                VStack(spacing: 6) {
                    Text(mix.title).font(.title.weight(.heavy)).multilineTextAlignment(.center)
                    Text(mix.subtitle).font(.subheadline).foregroundStyle(.secondary)
                }.padding(.top, 20).plainRow()
                PlayButtons(tracks: list, tint: list.first?.tint ?? .darkGray, icon: "text.badge.plus") {
                    library.newPlaylist(list, name: mix.title)
                    saved = true
                }
            }
            ForEach(Array(list.enumerated()), id: \.element.id) { i, t in
                TrackRow(track: t) { player.play(list, at: i, shuffling: false) }
            }
            if !list.isEmpty { Summary(tracks: list) }
        }
        .page(list.first?.tint ?? .darkGray)
        .navigationBarTitleDisplayMode(.inline)
        // Kept as it was when opened, since playing its songs would otherwise change it
        .task(id: library.version) {
            let fresh = makeMixes(library, History.shared).first { $0.id == id }
            if let old = mix {
                let now = Dictionary(library.tracks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                mix = Mix(id: old.id, title: old.title, subtitle: old.subtitle, tracks: old.tracks.compactMap { now[$0.id] })
            } else { mix = fresh }
        }
        .alert("Saved as a playlist", isPresented: $saved) { Button("OK") {} } message: { Text("It's in your Library.") }
    }
    @State private var saved = false
}
