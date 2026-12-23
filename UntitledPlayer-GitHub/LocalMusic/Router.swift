import SwiftUI

// Every page you can open, so menus anywhere can jump to an album or artist
enum Place: Hashable {
    case album(String), artist(String), playlist(UUID), smart(SmartKind), genre(String), mix(String)
    case songs, genres, replay
}

@MainActor final class Router: ObservableObject {
    static let shared = Router()
    @Published var tab = "home"
    @Published var home: [Place] = []
    @Published var library: [Place] = []
    @Published var search: [Place] = []

    // Opens in the tab you're on; Settings has no music pages, so it hands over to Library
    func open(_ place: Place) {
        switch tab {
        case "home": if home.last != place { home.append(place) }
        case "search": if search.last != place { search.append(place) }
        default:
            tab = "library"
            if library.last != place { library.append(place) }
        }
    }
}

extension View {
    func places() -> some View {
        navigationDestination(for: Place.self) { place in
            switch place {
            case .album(let name): AlbumPage(name: name)
            case .artist(let name): ArtistPage(name: name)
            case .playlist(let id): PlaylistPage(id: id)
            case .smart(let kind): SmartPage(kind: kind)
            case .genre(let name): GenrePage(name: name)
            case .mix(let id): MixPage(id: id)
            case .songs: SongsPage()
            case .genres: GenresPage()
            case .replay: ReplayPage()
            }
        }
    }
}

struct GoToButtons: View {
    let track: Track
    var before: () -> Void = {}

    var body: some View {
        Button("Go to album", systemImage: "square.stack") { before(); Router.shared.open(.album(track.album)) }
        Button("Go to artist", systemImage: "music.microphone") { before(); Router.shared.open(.artist(track.filedUnder)) }
    }
}

struct PlaylistMenu: View {
    @EnvironmentObject var library: Library
    let tracks: [Track]

    var body: some View {
        Menu("Add to playlist", systemImage: "text.badge.plus") {
            Button("New playlist", systemImage: "plus") { library.newPlaylist(tracks) }
            Divider()
            ForEach(library.handMade) { p in
                Button(p.name) { library.change(p.id) { $0.songs += tracks.map(\.key) } }
            }
        }
    }
}

extension Library {
    // Named "New playlist", then "New playlist 2" and so on. It can be renamed on its page.
    func newPlaylist(_ songs: [Track], name: String = "New playlist") {
        let taken = Set(playlists.map(\.name))
        var title = name, n = 2
        while taken.contains(title) { title = "\(name) \(n)"; n += 1 }
        var seen = Set<String>()
        playlists.append(Playlist(name: title, songs: songs.map(\.key).filter { seen.insert($0).inserted }))
    }
}
