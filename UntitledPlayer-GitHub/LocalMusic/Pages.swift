import SwiftUI
import UniformTypeIdentifiers

let musicTypes: [UTType] = [.audio, .movie] + ["ec3", "flac", "lrc"].compactMap { UTType(filenameExtension: $0) }

struct LibraryPage: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @AppStorage("albumSort") private var sort = "name"
    @State private var coverKey = ""
    @State private var choosingCover = false
    @State private var doomed = ""
    @State private var deletingAlbum = false
    @State private var importing = false
    @State private var naming = false
    @State private var makingSmart = false
    @State private var name = ""
    let columns = [GridItem(.adaptive(minimum: 158), spacing: 16, alignment: .top)]

    var sorted: [Album] {
        switch sort {
        case "artist": return library.albums.sorted { $0.artist.localizedStandardCompare($1.artist) == .orderedAscending }
        case "year": return library.albums.sorted { $0.year > $1.year }
        case "added": return library.albums.sorted { $0.added > $1.added }
        default: return library.albums
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PinShelf()
                quickLinks
                if !library.playlists.isEmpty { playlists }
                if library.artists.count > 1 { artists }
                Heading(title: "Albums", count: library.albums.count).padding(.top, 6)
                LazyVGrid(columns: columns, spacing: 24) { albumCards }
            }
            .padding(.horizontal).padding(.bottom, 28)
        }
        .buttonStyle(Press())
        .overlay { empty }
        // Kept on a separate view so these don't clash with the importer and alert below
        .background {
            Color.clear
                .modifier(CoverPicker(key: coverKey, picking: $choosingCover))
                .sheet(isPresented: $makingSmart) { SmartEditor() }
                .alert("Delete \(doomed.isEmpty ? "Unknown album" : doomed)?", isPresented: $deletingAlbum) {
                    Button("Delete album", role: .destructive) { deleteAlbum(doomed) }
                    Button("Cancel", role: .cancel) {}
                } message: { Text("Its \(songs(doomed).count) song files are permanently removed from the app.") }
        }
        .navigationTitle("Library")
        .toolbar { tools }
        .alert("New playlist", isPresented: $naming) {
            TextField("Name", text: $name)
            Button("Create") { library.playlists.append(Playlist(name: name.isEmpty ? "My playlist" : name)) }
            Button("Cancel", role: .cancel) {}
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: musicTypes, allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { Task { await library.add(urls) } }
        }
        .refreshable { await library.load(force: true) }
    }

    var quickLinks: some View {
        VStack(spacing: 0) {
            ForEach(SmartKind.all) { kind in
                NavigationLink(value: Place.smart(kind)) {
                    row { SmartRow(kind: kind) }
                }
                Divider().padding(.leading, 34)
            }
            NavigationLink(value: Place.songs) {
                row { Label("All songs", systemImage: "music.note").font(.body.weight(.medium)).foregroundStyle(.pink) }
            }
            Divider().padding(.leading, 34)
            NavigationLink(value: Place.genres) {
                row { Label("Genres", systemImage: "guitars").font(.body.weight(.medium)).foregroundStyle(.pink) }
            }
        }
        .padding(.vertical, 4)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
    }

    func row<V: View>(@ViewBuilder _ label: () -> V) -> some View {
        HStack {
            label()
            Spacer()
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .contentShape(Rectangle())
    }

    @ToolbarContentBuilder var tools: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Menu("Sort albums", systemImage: "arrow.up.arrow.down") {
                Picker("Sort albums", selection: $sort) {
                    Text("Name").tag("name")
                    Text("Artist").tag("artist")
                    Text("Year").tag("year")
                    Text("Recently added").tag("added")
                }
            }
            Menu("New playlist", systemImage: "text.badge.plus") {
                Button("New playlist", systemImage: "music.note.list") { name = ""; naming = true }
                Button("New smart playlist", systemImage: "gearshape") { makingSmart = true }
            }
            Button("Add files", systemImage: "square.and.arrow.down") { importing = true }
        }
    }

    @ViewBuilder var empty: some View {
        if library.tracks.isEmpty {
            ContentUnavailableView {
                Label(library.loading ? "Reading your music" : "No music yet", systemImage: "music.note.list")
            } description: {
                Text(library.loading ? "One moment." : "Tap the download arrow to add songs, covers and lyrics.")
            } actions: {
                if !library.loading { Button("Add files") { importing = true } }
            }
            .background(Color.black.ignoresSafeArea())
        }
    }

    var playlists: some View {
        VStack(alignment: .leading, spacing: 12) {
            Heading(title: "Playlists", count: library.playlists.count)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 16) {
                    ForEach(library.playlists) { p in
                        NavigationLink(value: Place.playlist(p.id)) {
                            Card(image: cover(p), title: p.name, subtitle: p.rules == nil ? "\(p.songs.count) songs" : "Smart playlist").frame(width: 142)
                        }
                        .contextMenu {
                            Button("Play", systemImage: "play") { player.play(library.songs(in: p), at: 0, shuffling: false) }
                            Button("Shuffle", systemImage: "shuffle") { player.play(library.songs(in: p), at: 0, shuffling: true) }
                            PinButton(place: .playlist(p.id))
                            Button("Delete playlist", systemImage: "trash", role: .destructive) {
                                library.playlists.removeAll { $0.id == p.id }
                            }
                        }
                    }
                }.padding(.vertical, 4)
            }.scrollIndicators(.hidden)
        }
    }

    var artists: some View {
        VStack(alignment: .leading, spacing: 12) {
            Heading(title: "Artists", count: library.artists.count)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 16) {
                    ForEach(library.artists, id: \.self) { a in
                        NavigationLink(value: Place.artist(a)) {
                            Card(image: library.tracks.first { $0.filedUnder == a }?.art, title: a, round: true).frame(width: 98)
                        }
                        .contextMenu { PinButton(place: .artist(a)) }
                    }
                }.padding(.vertical, 4)
            }.scrollIndicators(.hidden)
        }
    }

    @ViewBuilder var albumCards: some View {
        ForEach(sorted) { album in
            NavigationLink(value: Place.album(album.name)) {
                Card(image: album.first?.art, video: album.squareVideo,
                     title: album.name.isEmpty ? "Unknown album" : album.name, subtitle: album.artist)
            }
            .contextMenu { albumMenu(album.name) }
            .overlay(alignment: .topTrailing) {
                Menu {
                    CoverChoices(album: album.name) { coverKey = $0; choosingCover = true }
                } label: {
                    Image(systemName: "plus").font(.footnote.bold()).foregroundStyle(.white)
                        .frame(width: 30, height: 30).glassEffect()
                }
                .padding(7)
            }
        }
    }

    func songs(_ album: String) -> [Track] { library.albums.first { $0.name == album }?.tracks ?? [] }

    @ViewBuilder func albumMenu(_ a: String) -> some View {
        Button("Play", systemImage: "play") { player.play(songs(a), at: 0, shuffling: false) }
        Button("Shuffle", systemImage: "shuffle") { player.play(songs(a), at: 0, shuffling: true) }
        Button("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") {
            for t in songs(a).reversed() { player.playNext(t) }
        }
        PinButton(place: .album(a))
        PlaylistMenu(tracks: songs(a))
        ShareLink(items: songs(a).map(\.url))
        CoverChoices(album: a) { coverKey = $0; choosingCover = true }
        Button("Delete album", systemImage: "trash", role: .destructive) { doomed = a; deletingAlbum = true }
    }

    func deleteAlbum(_ a: String) {
        let gone = songs(a)
        for song in gone { player.remove(song) }
        Covers.clear("album " + a)
        Covers.clear("banner " + a)
        Task { await library.delete(gone) }
    }

    func cover(_ p: Playlist) -> UIImage? {
        Covers.image(p.id.uuidString) ?? library.songs(in: p).first?.art
    }
}

struct TrackRow: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @State private var confirming = false
    @State private var info = false
    let track: Track
    var number: Int? = nil
    var playlist: UUID? = nil
    let play: () -> Void

    var playing: Bool { player.current?.id == track.id }

    var body: some View {
        HStack(spacing: 14) {
            Button(action: play) {
                HStack(spacing: 14) {
                    leading
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(track.title).lineLimit(1)
                            if track.explicit {
                                Image(systemName: "e.square.fill").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Text(track.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    Text(timeText(track.seconds)).font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
                }.contentShape(Rectangle())
            }
            Menu { menu } label: {
                Image(systemName: "ellipsis").frame(width: 30, height: 34).contentShape(Rectangle())
            }
        }
        .buttonStyle(.borderless).foregroundStyle(.white)
        .listRowBackground(Color.clear)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") { player.playNext(track) }
                .tint(.pink)
        }
        .swipeActions(edge: .trailing) {
            if let playlist {
                Button("Remove", systemImage: "minus.circle", role: .destructive) {
                    library.change(playlist) { $0.songs.removeAll { $0 == track.key } }
                }
            } else {
                Button("Delete", systemImage: "trash", role: .destructive) { confirming = true }
            }
            Button("Add last", systemImage: "text.append") { player.addLast(track) }.tint(.indigo)
        }
        .sheet(isPresented: $info) { SongInfo(track: track).presentationDetents([.medium, .large]) }
        .confirmationDialog("Delete \(track.title)?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Delete song", role: .destructive) {
                player.remove(track)
                Task { await library.delete([track]) }
            }
        } message: { Text("The file is permanently removed from the app.") }
    }

    @ViewBuilder var leading: some View {
        if let number {
            if playing { PlayingMark(moving: player.isPlaying).frame(width: 26) }
            else { Text("\(number)").font(.callout).foregroundStyle(.secondary).frame(width: 26) }
        } else {
            Art(image: track.art).frame(width: 50).overlay {
                if playing {
                    PlayingMark(moving: player.isPlaying).padding(7).background(.black.opacity(0.55), in: Circle())
                }
            }
        }
    }

    @ViewBuilder var menu: some View {
        Button("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") { player.playNext(track) }
        Button("Add to queue", systemImage: "text.append") { player.addLast(track) }
        Button(library.isFavorite(track) ? "Remove favorite" : "Favorite",
               systemImage: library.isFavorite(track) ? "star.slash" : "star") { library.toggleFavorite(track) }
        PlaylistMenu(tracks: [track])
        GoToButtons(track: track)
        Button("Song info", systemImage: "info.circle") { info = true }
        ShareLink(item: track.url)
        if let playlist {
            Button("Remove from playlist", systemImage: "minus.circle", role: .destructive) {
                library.change(playlist) { $0.songs.removeAll { $0 == track.key } }
            }
        }
        Button("Delete from library", systemImage: "trash", role: .destructive) { confirming = true }
    }
}

extension View {
    func plainRow() -> some View {
        frame(maxWidth: .infinity).listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
    }
    func page(_ tint: UIColor) -> some View {
        listStyle(.plain).scrollContentBackground(.hidden).background(Color(tint).ignoresSafeArea())
    }
}

struct PlayButtons: View {
    @EnvironmentObject var player: Player
    let tracks: [Track]
    let tint: UIColor
    let icon: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: 18) {
            circle("shuffle") { player.play(tracks, at: 0, shuffling: true) }
            Button { player.play(tracks, at: 0, shuffling: false) } label: {
                Label("Play", systemImage: "play.fill").font(.title3.bold())
                    .foregroundStyle(Color(tint)).frame(maxWidth: 210).frame(height: 56)
                    .background(.white, in: Capsule())
            }
            circle(icon, action)
        }
        .buttonStyle(Press()).padding(.vertical, 16).plainRow()
    }

    func circle(_ name: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: name).font(.title2.bold()).foregroundStyle(.white)
                .frame(width: 56, height: 56).background(.white.opacity(0.12), in: Circle())
        }
    }
}

struct AlbumPage: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    let name: String
    @State private var picking = false
    @State private var choosingCover = false
    @State private var albumCoverKey = ""
    @State private var selecting = false
    @State private var selected: Set<URL> = []
    @State private var deleting = false

    var tracks: [Track] { library.albums.first { $0.name == name }?.tracks ?? [] }

    var body: some View {
        let songs = tracks
        let first = songs.first
        let tint = first?.tint ?? .darkGray
        let info = [first?.genre ?? "", first?.year ?? ""] + formats(songs)
        List {
            if let first, first.isSquare { squareHeader(first, info) } else { bannerHeader(first, info, tint) }
            PlayButtons(tracks: songs, tint: tint, icon: "text.badge.plus") { picking = true }
            ForEach(Array(songs.enumerated()), id: \.element.id) { i, t in
                if selecting { selectRow(t) }
                else { TrackRow(track: t, number: t.number > 0 ? t.number : i + 1) { player.play(songs, at: i, shuffling: false) } }
            }
            Summary(tracks: songs)
        }
        .page(tint).ignoresSafeArea(edges: .top)
        .toolbar { tools(songs) }
        .alert("Delete \(selected.count) \(selected.count == 1 ? "song" : "songs")?", isPresented: $deleting) {
            Button("Delete", role: .destructive) {
                let gone = songs.filter { selected.contains($0.id) }
                for song in gone { player.remove(song) }
                selecting = false; selected = []
                Task { await library.delete(gone) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("The files are permanently removed from the app.") }
        .onChange(of: songs.isEmpty) { _, empty in if empty { dismiss() } }
        .modifier(CoverPicker(key: albumCoverKey, picking: $choosingCover))
        .confirmationDialog("Add album to playlist", isPresented: $picking) {
            Button("New playlist") { library.newPlaylist(tracks) }
            ForEach(library.handMade) { p in
                Button(p.name) { library.change(p.id) { $0.songs += tracks.map(\.key) } }
            }
        }
    }

    func bannerHeader(_ first: Track?, _ info: [String], _ tint: UIColor) -> some View {
        Color.clear.frame(height: 540)
            .overlay {
                if let v = first?.bigVideo { LoopingVideo(url: v, active: phase == .active).id(v) }
                else if let art = first?.bigArt { Image(uiImage: art).resizable().scaledToFill() }
            }
            .clipped()
            .overlay {
                LinearGradient(stops: [.init(color: .clear, location: 0.45),
                                       .init(color: Color(tint).opacity(0.75), location: 0.78),
                                       .init(color: Color(tint), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottom) { titles(first, info) }
            .plainRow()
    }

    func squareHeader(_ first: Track, _ info: [String]) -> some View {
        VStack(spacing: 14) {
            Art(image: first.art).frame(width: 282).shadow(color: .black.opacity(0.5), radius: 22, y: 10)
            titles(first, info)
        }
        .padding(.top, 104).plainRow()
    }

    func titles(_ first: Track?, _ info: [String]) -> some View {
        VStack(spacing: 6) {
            Text(name.isEmpty ? "Unknown album" : name).font(.title.weight(.heavy))
            Button(first?.artist ?? "") { if let first { Router.shared.open(.artist(first.filedUnder)) } }
                .font(.title2).buttonStyle(.plain)
            infoLine(info).font(.subheadline.bold()).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center).padding(.horizontal, 24)
        .shadow(color: .black.opacity(0.5), radius: 10)
    }

    func selectRow(_ t: Track) -> some View {
        Button { selected.formSymmetricDifference([t.id]) } label: {
            HStack(spacing: 14) {
                Image(systemName: selected.contains(t.id) ? "checkmark.circle.fill" : "circle")
                    .font(.title2).foregroundStyle(selected.contains(t.id) ? Color.pink : Color.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.title).lineLimit(1)
                    Text(t.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
            }.contentShape(Rectangle())
        }
        .foregroundStyle(.white).listRowBackground(Color.clear)
    }

    @ToolbarContentBuilder func tools(_ songs: [Track]) -> some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if selecting {
                Button(selected.count == songs.count ? "None" : "All") {
                    selected = selected.count == songs.count ? [] : Set(songs.map(\.id))
                }
                Button("Delete", systemImage: "trash") { deleting = true }.disabled(selected.isEmpty)
                Button("Done") { selecting = false; selected = [] }
            } else {
                ShareLink(items: songs.map(\.url))
                PinButton(place: .album(name))
                Menu("Choose cover", systemImage: "plus") {
                    CoverChoices(album: name) { albumCoverKey = $0; choosingCover = true }
                }
                Button("Select songs", systemImage: "checkmark.circle") { selecting = true }
            }
        }
    }
}

struct ArtistPage: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    let name: String

    var albums: [Album] { library.albums.filter { $0.filedUnder == name } }
    var songs: [Track] {
        let mine = Set(albums.map(\.name))
        return library.tracks.filter { mine.contains($0.album) || $0.filedUnder == name }
    }

    var body: some View {
        let tint = songs.first?.tint ?? .darkGray
        List {
            VStack(spacing: 12) {
                Art(image: songs.first?.art, round: true).frame(width: 190)
                    .shadow(color: .black.opacity(0.5), radius: 20, y: 8)
                Text(name).font(.title.weight(.heavy)).multilineTextAlignment(.center)
                Text(lengthText(songs)).font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(.top, 20).padding(.bottom, 4).plainRow()
            PlayButtons(tracks: songs, tint: tint, icon: "shuffle") { player.play(songs, at: 0, shuffling: true) }
            if albums.count > 1 {
                Section("Albums") {
                    ForEach(albums) { album in
                        NavigationLink(value: Place.album(album.name)) {
                            HStack(spacing: 12) {
                                Art(image: album.first?.art).frame(width: 52)
                                VStack(alignment: .leading) {
                                    Text(album.name.isEmpty ? "Unknown album" : album.name).lineLimit(1)
                                    Text("\(album.tracks.count) songs").font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }.listRowBackground(Color.clear)
                    }
                }
            }
            Section("Songs") {
                ForEach(Array(songs.enumerated()), id: \.element.id) { i, t in
                    TrackRow(track: t) { player.play(songs, at: i, shuffling: false) }
                }
            }
        }
        .page(tint)
        .toolbar { PinButton(place: .artist(name)) }
        .navigationTitle(name).navigationBarTitleDisplayMode(.inline)
    }
}

struct PlaylistPage: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var search = ""
    @State private var adding = false
    @State private var editing = false
    @EnvironmentObject var history: History
    @State private var renaming = false
    @State private var newName = ""
    @State private var note = ""
    @State private var cover: UIImage?
    @State private var coverTint: UIColor?

    var body: some View {
        if let list = library.playlists.first(where: { $0.id == id }) {
            let tracks = library.songs(in: list)
            let tint = coverTint ?? tracks.first?.tint ?? .darkGray
            let shown = search.isEmpty ? tracks : tracks.filter {
                $0.title.localizedCaseInsensitiveContains(search) || $0.artist.localizedCaseInsensitiveContains(search)
            }
            List {
                header(list, tracks)
                PlayButtons(tracks: tracks, tint: tint, icon: list.rules == nil ? "text.badge.plus" : "slider.horizontal.3") {
                    if list.rules == nil { adding = true } else { editing = true }
                }
                TextField("Add a description", text: $note, axis: .vertical)
                    .font(.subheadline)
                    .onSubmit { library.change(id) { $0.note = note } }
                    .listRowBackground(Color.clear)
                ForEach(shown) { t in
                    TrackRow(track: t, playlist: list.rules == nil ? id : nil) {
                        player.play(tracks, at: tracks.firstIndex { $0.id == t.id } ?? 0, shuffling: false)
                    }
                }
                .onMove(perform: list.rules != nil ? nil : { from, to in
                    guard search.isEmpty else { return }
                    library.change(id) { $0.songs.move(fromOffsets: from, toOffset: to) }
                })
                Summary(tracks: tracks)
            }
            .page(tint)
            .navigationTitle(list.name).navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, prompt: "Find in playlist")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if list.rules == nil { EditButton() }
                    Menu("More", systemImage: "ellipsis.circle") {
                        Button("Rename", systemImage: "pencil") { newName = list.name; renaming = true }
                        if list.rules == nil { Button("Add songs", systemImage: "plus") { adding = true } }
                        else { Button("Edit rules", systemImage: "slider.horizontal.3") { editing = true } }
                        PinButton(place: .playlist(id))
                        if cover != nil {
                            Button("Remove cover", systemImage: "photo", role: .destructive) {
                                Covers.clear(id.uuidString)
                                cover = nil; coverTint = nil
                            }
                        }
                        Button("Delete playlist", systemImage: "trash", role: .destructive) {
                            library.playlists.removeAll { $0.id == id }
                            dismiss()
                        }
                    }
                }
            }
            .alert("Rename playlist", isPresented: $renaming) {
                TextField("Name", text: $newName)
                Button("Save") { if !newName.isEmpty { library.change(id) { $0.name = newName } } }
                Button("Cancel", role: .cancel) {}
            }
            .task(id: library.version) {
                cover = Covers.image(id.uuidString)
                coverTint = cover.map(darkAverage)
                note = list.note
            }
            .sheet(isPresented: $adding) { AddSongs(id: id) }
            .sheet(isPresented: $editing) { SmartEditor(list: list) }
        }
    }

    func header(_ list: Playlist, _ tracks: [Track]) -> some View {
        VStack(spacing: 8) {
            Art(image: cover ?? tracks.first?.art)
                .overlay {
                    if let v = Covers.video(id.uuidString) {
                        LoopingVideo(url: v, active: phase == .active).id(v)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
                .overlay(alignment: .bottomTrailing) { CoverButton(key: id.uuidString).padding(10) }
                .frame(width: 286)
                .shadow(color: .black.opacity(0.5), radius: 22, y: 10)
                .padding(.bottom, 8)
            Text(list.name).font(.title.weight(.heavy)).multilineTextAlignment(.center)
            Text(lengthText(tracks)).font(.title3)
            Text(list.rules?.summary ?? "Updated \(list.updated.formatted(.relative(presentation: .named)))")
                .font(.subheadline.bold()).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if list.rules?.quality.isEmpty != false {
                infoLine(formats(tracks)).font(.subheadline.bold()).foregroundStyle(.secondary)
            }
        }
        .padding(.top, 16).padding(.horizontal, 20).plainRow()
    }
}

struct AddSongs: View {
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var search = ""

    var body: some View {
        NavigationStack {
            List(library.tracks.filter {
                search.isEmpty || $0.title.localizedCaseInsensitiveContains(search)
                    || $0.artist.localizedCaseInsensitiveContains(search)
                    || $0.album.localizedCaseInsensitiveContains(search)
            }) { t in
                let inList = library.playlists.first { $0.id == id }?.songs.contains(t.key) ?? false
                Button {
                    library.change(id) { $0.songs.append(t.key) }
                } label: {
                    HStack(spacing: 12) {
                        Art(image: t.art).frame(width: 44)
                        VStack(alignment: .leading) {
                            Text(t.title).lineLimit(1)
                            Text(t.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: inList ? "checkmark" : "plus")
                            .foregroundStyle(inList ? Color.secondary : Color.pink)
                    }
                }
                .disabled(inList)
                .foregroundStyle(.primary)
            }
            .searchable(text: $search, prompt: "Find a song")
            .navigationTitle("Add songs").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

func formats(_ tracks: [Track]) -> [String] {
    let found = Set(tracks.map(\.badge))
    let dolby = found.contains("Dolby Atmos") ? "Dolby Atmos" : "Dolby Digital Plus"
    return [dolby, "Lossless"].filter { found.contains($0) }
}

func infoLine(_ parts: [String]) -> Text {
    parts.filter { !$0.isEmpty }.enumerated().reduce(Text("")) { line, part in
        var word = Text(part.element)
        if part.element == "Lossless" { word = Text("\(userLogo("lossless") ?? Image(systemName: "waveform")) Lossless") }
        if part.element == "Dolby Atmos", let logo = userLogo("dolby") { word = Text("\(logo) Dolby Atmos") }
        return part.offset == 0 ? word : Text("\(line) · \(word)")
    }
}

// A logo the user supplies: dolby or lossless, as .svg at build time or .png in the app's folder
private var logos: [String: Image?] = [:]

func userLogo(_ name: String) -> Image? {
    if let found = logos[name] { return found }
    let made = drawLogo(name)
    logos[name] = made
    return made
}

private func drawLogo(_ name: String) -> Image? {
    guard let logo = UIImage(named: name) ?? UIImage(contentsOfFile: docs.appendingPathComponent(name + ".png").path),
          logo.size.height > 0 else { return nil }
    let size = CGSize(width: 11 * logo.size.width / logo.size.height, height: 11)
    let small = UIGraphicsImageRenderer(size: size).image { _ in logo.draw(in: CGRect(origin: .zero, size: size)) }
    return Image(uiImage: small.withRenderingMode(.alwaysTemplate))
}
