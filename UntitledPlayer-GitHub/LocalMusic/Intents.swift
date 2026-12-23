import AppIntents

// Everything here plays without opening the app, so Siri works in the car with the phone locked.
// AudioPlaybackIntent is what lets iOS start the music in the background.

enum PlayProblem: Error, CustomLocalizedStringResourceConvertible {
    case nothing
    var localizedStringResource: LocalizedStringResource { "There are no songs to play there." }
}

@MainActor private func playSongs(shuffling: Bool, _ pick: (Library) -> [Track]) async throws {
    let library = Library.shared
    await library.load()
    let songs = pick(library)
    guard !songs.isEmpty else { throw PlayProblem.nothing }
    let player = Player.shared
    player.allTracks = library.tracks
    player.play(songs, at: shuffling ? Int.random(in: songs.indices) : 0, shuffling: shuffling)
}

struct ShuffleAllIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Shuffle all music"
    static var description = IntentDescription("Shuffles every song in your library.")

    @MainActor func perform() async throws -> some IntentResult {
        try await playSongs(shuffling: true) { $0.tracks }
        return .result()
    }
}

struct PlayFavoritesIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Play favorites"
    static var description = IntentDescription("Shuffles the songs you marked with a star.")

    @MainActor func perform() async throws -> some IntentResult {
        try await playSongs(shuffling: true) { library in library.favorites.map { library.songs(in: $0) } ?? [] }
        return .result()
    }
}

struct ResumeMusicIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Resume music"
    static var description = IntentDescription("Carries on with whatever was playing.")

    @MainActor func perform() async throws -> some IntentResult {
        await Player.shared.resume()
        guard Player.shared.current != nil else { throw PlayProblem.nothing }
        return .result()
    }
}

struct PlaylistEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Playlist"
    static var defaultQuery = PlaylistQuery()
    let id: UUID
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct PlaylistQuery: EntityQuery {
    @MainActor func entities(for ids: [UUID]) async throws -> [PlaylistEntity] {
        Library.shared.playlists.filter { ids.contains($0.id) }.map { PlaylistEntity(id: $0.id, name: $0.name) }
    }
    @MainActor func suggestedEntities() async throws -> [PlaylistEntity] {
        Library.shared.playlists.map { PlaylistEntity(id: $0.id, name: $0.name) }
    }
}

struct AlbumEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Album"
    static var defaultQuery = AlbumQuery()
    let id: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(id)") }
}

struct AlbumQuery: EntityQuery {
    func entities(for ids: [String]) async throws -> [AlbumEntity] { ids.map { AlbumEntity(id: $0) } }
    @MainActor func suggestedEntities() async throws -> [AlbumEntity] {
        await Library.shared.load()
        return Library.shared.albums.map(\.name).filter { !$0.isEmpty }.map { AlbumEntity(id: $0) }
    }
}

struct ArtistEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Artist"
    static var defaultQuery = ArtistQuery()
    let id: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(id)") }
}

struct ArtistQuery: EntityQuery {
    func entities(for ids: [String]) async throws -> [ArtistEntity] { ids.map { ArtistEntity(id: $0) } }
    @MainActor func suggestedEntities() async throws -> [ArtistEntity] {
        await Library.shared.load()
        return Library.shared.artists.map { ArtistEntity(id: $0) }
    }
}

struct PlayPlaylistIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Play playlist"
    static var description = IntentDescription("Plays one of your playlists from the top.")
    @Parameter(title: "Playlist") var playlist: PlaylistEntity

    @MainActor func perform() async throws -> some IntentResult {
        try await playSongs(shuffling: false) { library in
            library.playlists.first { $0.id == playlist.id }.map { library.songs(in: $0) } ?? []
        }
        return .result()
    }
}

struct PlayAlbumIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Play album"
    static var description = IntentDescription("Plays an album from the first song.")
    @Parameter(title: "Album") var album: AlbumEntity

    @MainActor func perform() async throws -> some IntentResult {
        try await playSongs(shuffling: false) { library in library.tracks.filter { $0.album == album.id } }
        return .result()
    }
}

struct PlayArtistIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Play artist"
    static var description = IntentDescription("Shuffles an artist's songs.")
    @Parameter(title: "Artist") var artist: ArtistEntity

    @MainActor func perform() async throws -> some IntentResult {
        try await playSongs(shuffling: true) { library in
            library.tracks.filter { $0.filedUnder == artist.id || $0.artist == artist.id }
        }
        return .result()
    }
}

struct Shortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ShuffleAllIntent(),
                    phrases: ["Shuffle all in \(.applicationName)", "Shuffle \(.applicationName)"],
                    shortTitle: "Shuffle all",
                    systemImageName: "shuffle")
        AppShortcut(intent: PlayFavoritesIntent(),
                    phrases: ["Play favorites in \(.applicationName)", "Play my favorites in \(.applicationName)"],
                    shortTitle: "Play favorites",
                    systemImageName: "star.fill")
        AppShortcut(intent: ResumeMusicIntent(),
                    phrases: ["Resume \(.applicationName)"],
                    shortTitle: "Resume",
                    systemImageName: "play.fill")
        AppShortcut(intent: PlayPlaylistIntent(),
                    phrases: ["Play the playlist \(\.$playlist) in \(.applicationName)",
                              "Play playlist \(\.$playlist) in \(.applicationName)"],
                    shortTitle: "Play playlist",
                    systemImageName: "music.note.list")
        AppShortcut(intent: PlayAlbumIntent(),
                    phrases: ["Play the album \(\.$album) in \(.applicationName)",
                              "Play album \(\.$album) in \(.applicationName)"],
                    shortTitle: "Play album",
                    systemImageName: "square.stack")
        AppShortcut(intent: PlayArtistIntent(),
                    phrases: ["Play songs by \(\.$artist) in \(.applicationName)",
                              "Play artist \(\.$artist) in \(.applicationName)"],
                    shortTitle: "Play artist",
                    systemImageName: "music.microphone")
    }
}
