import SwiftUI

// Albums, artists and playlists kept at the top of the Library
@MainActor final class Pins: ObservableObject {
    static let shared = Pins()
    @Published private(set) var list = UserDefaults.standard.stringArray(forKey: "pins") ?? [] {
        didSet { UserDefaults.standard.set(list, forKey: "pins") }
    }

    static func key(_ place: Place) -> String? {
        switch place {
        case .album(let name): return "album:" + name
        case .artist(let name): return "artist:" + name
        case .playlist(let id): return "playlist:" + id.uuidString
        default: return nil
        }
    }

    static func place(_ key: String) -> Place? {
        guard let colon = key.firstIndex(of: ":") else { return nil }
        let rest = String(key[key.index(after: colon)...])
        switch key[..<colon] {
        case "album": return .album(rest)
        case "artist": return .artist(rest)
        case "playlist": return UUID(uuidString: rest).map { .playlist($0) }
        default: return nil
        }
    }

    func has(_ place: Place) -> Bool { Pins.key(place).map(list.contains) ?? false }

    func toggle(_ place: Place) {
        guard let key = Pins.key(place) else { return }
        if let i = list.firstIndex(of: key) { list.remove(at: i) } else { list.append(key) }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
    }

    func toFront(_ place: Place) {
        guard let key = Pins.key(place) else { return }
        list = [key] + list.filter { $0 != key }
    }

    func merge(_ other: [String]) { list += other.filter { !list.contains($0) } }
}

struct PinButton: View {
    @ObservedObject private var pins = Pins.shared
    let place: Place

    var body: some View {
        let on = pins.has(place)
        Button(on ? "Unpin" : "Pin", systemImage: on ? "pin.slash" : "pin") {
            withAnimation { pins.toggle(place) }
        }
    }
}

struct PinShelf: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @ObservedObject private var pins = Pins.shared
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: 3)

    private struct Item: Identifiable {
        let id: String, place: Place, title: String, art: UIImage?, video: URL?, round: Bool, tracks: [Track]
    }

    // Pins whose music was deleted stay hidden, and come back if the music does
    private var items: [Item] {
        pins.list.compactMap { key in
            guard let place = Pins.place(key) else { return nil }
            switch place {
            case .album(let name):
                guard let a = library.albums.first(where: { $0.name == name }) else { return nil }
                return Item(id: key, place: place, title: name.isEmpty ? "Unknown album" : name, art: a.first?.art,
                            video: a.squareVideo, round: false, tracks: a.tracks)
            case .artist(let name):
                let songs = library.tracks.filter { $0.filedUnder == name }
                guard !songs.isEmpty else { return nil }
                return Item(id: key, place: place, title: name, art: songs.first?.art, video: nil, round: true, tracks: songs)
            case .playlist(let id):
                guard let p = library.playlists.first(where: { $0.id == id }) else { return nil }
                let songs = library.songs(in: p)
                return Item(id: key, place: place, title: p.name, art: Covers.image(id.uuidString) ?? songs.first?.art,
                            video: nil, round: false, tracks: songs)
            default: return nil
            }
        }
    }

    var body: some View {
        let items = items
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Heading(title: "Pinned")
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(items) { item in
                        NavigationLink(value: item.place) {
                            Card(image: item.art, video: item.video, title: item.title, round: item.round)
                        }
                        .contextMenu {
                            Button("Play", systemImage: "play") { player.play(item.tracks, at: 0, shuffling: false) }
                            Button("Shuffle", systemImage: "shuffle") { player.play(item.tracks, at: 0, shuffling: true) }
                            if item.id != items.first?.id {
                                Button("Move to front", systemImage: "arrow.left.to.line") {
                                    withAnimation { pins.toFront(item.place) }
                                }
                            }
                            PinButton(place: item.place)
                        }
                    }
                }
            }
        }
    }
}
