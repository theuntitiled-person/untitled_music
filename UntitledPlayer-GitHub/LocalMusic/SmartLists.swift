import SwiftUI

// What a smart playlist looks for. Empty means anything.
struct Rules: Codable, Equatable {
    var artist = "", genre = "", quality = ""
    var from = "", to = ""
    var plays = ""
    var favorites = false
    var days = 0
    var sort = "added"
    var limit = 0

    @MainActor func pick(_ library: Library) -> [Track] {
        let history = History.shared
        let loved = favorites ? Set(library.favorites?.songs ?? []) : []
        let since = Date().addingTimeInterval(-Double(days) * 86400)
        let first = Int(from) ?? 0, last = Int(to) ?? 9999
        var found = library.tracks.filter { t in
            if !artist.isEmpty, t.artist != artist, t.filedUnder != artist { return false }
            if !genre.isEmpty, t.genre != genre { return false }
            if !quality.isEmpty, t.badge != quality { return false }
            if first > 0 || last < 9999 {
                guard let year = Int(t.year), year >= first, year <= last else { return false }
            }
            if plays == "never", history.count(t) > 0 { return false }
            if plays == "played", history.count(t) == 0 { return false }
            if favorites, !loved.contains(t.key) { return false }
            return days == 0 || t.added >= since
        }
        switch sort {
        case "plays": found.sort { history.count($0) > history.count($1) }
        case "title": found.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case "year": found.sort { $0.year > $1.year }
        case "album": break
        default: found.sort { $0.added > $1.added }
        }
        return limit > 0 ? Array(found.prefix(limit)) : found
    }

    var summary: String {
        var parts: [String] = []
        if favorites { parts.append("Favorites") }
        if !artist.isEmpty { parts.append(artist) }
        if !genre.isEmpty { parts.append(genre) }
        if !quality.isEmpty { parts.append(quality) }
        if from == to, !from.isEmpty { parts.append(from) }
        else if !from.isEmpty, !to.isEmpty { parts.append("\(from) to \(to)") }
        else if !from.isEmpty { parts.append("\(from) or later") }
        else if !to.isEmpty { parts.append("\(to) or earlier") }
        if plays == "never" { parts.append("Never played") }
        if plays == "played" { parts.append("Played before") }
        if days > 0 { parts.append("Added in the last \(days) days") }
        return parts.isEmpty ? "All songs" : parts.joined(separator: ", ")
    }
}

extension Library {
    // Playlists you can add songs to yourself
    var handMade: [Playlist] { playlists.filter { $0.rules == nil } }
}

// Makes a smart playlist, or changes the one given
struct SmartEditor: View {
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) private var dismiss
    var list: Playlist?
    @State private var name = ""
    @State private var rules = Rules()

    var body: some View {
        let count = rules.pick(library).count
        NavigationStack {
            Form {
                Section { TextField("Name", text: $name) } footer: {
                    Text(count == 0 ? "No songs match yet." : "\(count) \(count == 1 ? "song matches" : "songs match") now. The playlist updates by itself.")
                }
                Section {
                    choice("Artist", $rules.artist, library.artists)
                    choice("Genre", $rules.genre, values(\.genre))
                    choice("Quality", $rules.quality, values(\.badge))
                    choice("From year", $rules.from, values(\.year).reversed())
                    choice("To year", $rules.to, values(\.year).reversed())
                } header: { Text("Songs that match") }
                Section {
                    Toggle("Favorites only", isOn: $rules.favorites)
                    Picker("Plays", selection: $rules.plays) {
                        Text("Any").tag("")
                        Text("Never played").tag("never")
                        Text("Played before").tag("played")
                    }
                    Picker("Added", selection: $rules.days) {
                        Text("Any time").tag(0)
                        Text("Last 7 days").tag(7)
                        Text("Last 30 days").tag(30)
                        Text("Last 90 days").tag(90)
                        Text("Last year").tag(365)
                    }
                }
                Section {
                    Picker("Order", selection: $rules.sort) {
                        Text("Recently added").tag("added")
                        Text("Most played").tag("plays")
                        Text("Title").tag("title")
                        Text("Newest year").tag("year")
                        Text("Album").tag("album")
                    }
                    Picker("Limit", selection: $rules.limit) {
                        Text("No limit").tag(0)
                        ForEach([10, 25, 50, 100], id: \.self) { Text("\($0) songs").tag($0) }
                    }
                }
            }
            .navigationTitle(list == nil ? "New smart playlist" : "Edit rules").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
            .onAppear {
                if let list { name = list.name; rules = list.rules ?? Rules() }
            }
        }
    }

    private func choice(_ title: String, _ value: Binding<String>, _ options: [String]) -> some View {
        Picker(title, selection: value) {
            Text("Any").tag("")
            // Keeps a choice whose songs are gone, instead of showing nothing
            ForEach(options.contains(value.wrappedValue) || value.wrappedValue.isEmpty
                    ? options : options + [value.wrappedValue], id: \.self) { Text($0).tag($0) }
        }
    }

    private func values(_ path: KeyPath<Track, String>) -> [String] {
        Set(library.tracks.map { $0[keyPath: path] }).filter { !$0.isEmpty }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private func save() {
        let title = name.trimmingCharacters(in: .whitespaces)
        if let list {
            library.change(list.id) { $0.rules = rules; if !title.isEmpty { $0.name = title } }
        } else {
            var made = Playlist(name: title.isEmpty ? "Smart playlist" : title)
            made.rules = rules
            library.playlists.append(made)
        }
        dismiss()
    }
}
