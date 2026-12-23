import SwiftUI

struct Play: Codable {
    var count = 0
    var last = Date.distantPast
    // Plays per month, like "2026-12". Missing in files from before v44.
    var months: [String: Int]?
}

@MainActor final class History: ObservableObject {
    static let shared = History()
    private static let file = docs.appendingPathComponent("history.json")

    @Published private(set) var plays: [String: Play] =
        ((try? JSONDecoder().decode([String: Play].self, from: Data(contentsOf: History.file))) ?? [:]).mapValues(\.dated)

    func played(_ key: String) {
        var p = plays[key] ?? Play()
        p.count += 1
        p.last = Date()
        p.months = (p.months ?? [:]).merging([Period.key(p.last): 1], uniquingKeysWith: +)
        plays[key] = p
        try? JSONEncoder().encode(plays).write(to: History.file)
    }

    func count(_ t: Track) -> Int { plays[t.key]?.count ?? 0 }
    func last(_ t: Track) -> Date { plays[t.key]?.last ?? .distantPast }

    func recent(_ tracks: [Track], limit: Int = 40) -> [Track] {
        tracks.filter { last($0) > .distantPast }
            .sorted { last($0) > last($1) }
            .prefix(limit).map { $0 }
    }

    func most(_ tracks: [Track], limit: Int = 40) -> [Track] {
        tracks.filter { count($0) > 0 }
            .sorted { count($0) == count($1) ? last($0) > last($1) : count($0) > count($1) }
            .prefix(limit).map { $0 }
    }

    func newest(_ tracks: [Track], limit: Int = 40) -> [Track] {
        tracks.sorted { $0.added > $1.added }.prefix(limit).map { $0 }
    }

    func merge(_ other: [String: Play]) {
        plays.merge(other.mapValues(\.dated)) { a, b in
            Play(count: max(a.count, b.count), last: max(a.last, b.last),
                 months: (a.months ?? [:]).merging(b.months ?? [:], uniquingKeysWith: max))
        }
        try? JSONEncoder().encode(plays).write(to: History.file)
    }

    func forget() {
        plays = [:]
        try? FileManager.default.removeItem(at: History.file)
    }
}

extension Library {
    var favorites: Playlist? { playlists.first { $0.name == "Favorites" && $0.rules == nil } }

    func isFavorite(_ t: Track) -> Bool { favorites?.songs.contains(t.key) ?? false }

    func toggleFavorite(_ t: Track) {
        if favorites == nil { playlists.append(Playlist(name: "Favorites")) }
        guard let id = favorites?.id else { return }
        let on = isFavorite(t)
        change(id) { list in
            if on { list.songs.removeAll { $0 == t.key } } else { list.songs.append(t.key) }
        }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
    }
}
