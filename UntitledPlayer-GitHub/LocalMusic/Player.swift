import AVFoundation
import MediaPlayer
import SwiftUI

let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]

struct Track: Identifiable {
    let url: URL
    var title: String, artist = "Unknown artist", album = "", badge = ""
    var art: UIImage?
    var banner: UIImage?
    var genre = "", year = "", number = 0, explicit = false
    // The artist an album files under, which can differ from the song's own artist
    var albumArtist = ""
    var tint = UIColor.darkGray
    var lyrics = ""
    var seconds = 0.0
    var square = false
    var added = Date.distantPast
    // Worked out once while loading, so drawing a row never touches the disk
    var video: URL?
    var bannerVideo: URL?

    var filedUnder: String { albumArtist.isEmpty ? artist : albumArtist }
    var id: URL { url }
    var key: String { url.path.components(separatedBy: "/Documents/").last ?? "" }
    // The banner fills the album page, Now Playing and the tall Lock Screen; without one the square cover does
    var bigVideo: URL? { bannerVideo ?? (banner == nil ? video : nil) }
    var bigArt: UIImage? { banner ?? art }
    // Chosen in Settings; a video or GIF cover takes priority
    var isSquare: Bool { square && video == nil && bannerVideo == nil }

    static func load(_ url: URL, edits: [String: TagEdit]) async -> Track {
        var t = Track(url: url, title: url.deletingPathExtension().lastPathComponent)
        let asset = AVURLAsset(url: url)
        for item in (try? await asset.load(.commonMetadata)) ?? [] {
            if item.commonKey == .commonKeyArtwork {
                if let d = try? await item.load(.dataValue) { t.art = UIImage(data: d) }
            } else if let s = try? await item.load(.stringValue) {
                if item.commonKey == .commonKeyTitle { t.title = s }
                if item.commonKey == .commonKeyArtist { t.artist = s }
                if item.commonKey == .commonKeyAlbumName { t.album = s }
            }
        }
        for item in (try? await asset.load(.metadata)) ?? [] {
            guard let id = item.identifier else { continue }
            let s = (try? await item.load(.stringValue)) ?? ""
            switch id {
            case .iTunesMetadataUserGenre, .id3MetadataContentType: t.genre = s
            case .iTunesMetadataAlbumArtist, .id3MetadataBand: t.albumArtist = s
            case .iTunesMetadataReleaseDate, .id3MetadataRecordingTime, .id3MetadataYear: t.year = String(s.prefix(4))
            case .id3MetadataTrackNumber: t.number = Int(s.prefix { $0 != "/" }) ?? 0
            case .iTunesMetadataTrackNumber:
                if let d = try? await item.load(.dataValue), d.count > 3 { t.number = Int(d[d.startIndex + 3]) }
            case .iTunesMetadataContentRating:
                let n = try? await item.load(.numberValue)
                t.explicit = n == 1 || n == 4
            default: break
            }
        }
        let edit = edits[t.key]
        t.title = edit?.title ?? t.title
        t.artist = edit?.artist ?? t.artist
        t.album = edit?.album ?? t.album
        t.genre = edit?.genre ?? t.genre
        t.year = edit?.year ?? t.year
        t.square = edit?.square ?? false
        t.albumArtist = edit?.albumArtist ?? t.albumArtist
        t.seconds = (try? await asset.load(.duration))?.seconds ?? 0
        t.lyrics = (try? await asset.load(.lyrics)) ?? ""
        t.added = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
        if let custom = Covers.image("album " + t.album) { t.art = custom }
        t.art = t.art.map(smaller)
        t.banner = Covers.image("banner " + t.album).map(smaller)
        t.video = await Moving.shared.chosen("album " + t.album)
        if t.video == nil, !Covers.hasStill("album " + t.album) {
            t.video = await Moving.shared.beside(url, album: t.album, kind: "cover")
        }
        t.bannerVideo = await Moving.shared.chosen("banner " + t.album)
        if t.bannerVideo == nil, t.banner == nil {
            t.bannerVideo = await Moving.shared.beside(url, album: t.album, kind: "banner")
        }
        if t.banner == nil, let moving = t.bannerVideo { t.banner = await Moving.shared.poster(moving) }
        if let art = t.banner ?? t.art { t.tint = darkAverage(art) }
        if let a = try? await asset.loadTracks(withMediaType: .audio).first,
           let f = try? await a.load(.formatDescriptions).first {
            switch CMFormatDescriptionGetMediaSubType(f) {
            case kAudioFormatEnhancedAC3: t.badge = hasAtmos(url) ? "Dolby Atmos" : "Dolby Digital Plus"
            case kAudioFormatAppleLossless, kAudioFormatFLAC: t.badge = "Lossless"
            case kAudioFormatLinearPCM where ["wav", "aif", "aiff"].contains(url.pathExtension.lowercased()):
                t.badge = "Lossless"
            default: break
            }
        }
        t.badge = edit?.badge ?? t.badge
        return t
    }
}

// Reads the Atmos (JOC) flag from the file's E-AC-3 "dec3" box, which sits near
// one end of the file, so only those parts are searched
func hasAtmos(_ url: URL) -> Bool {
    guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
    defer { try? handle.close() }
    let window = 1 << 21
    let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    var parts: [Data] = [(try? handle.read(upToCount: window)) ?? Data()]
    if size > window {
        try? handle.seek(toOffset: UInt64(max(size - window, window)))
        parts.append((try? handle.readToEnd()) ?? Data())
    }
    return parts.contains { atmosFlag(in: $0) }
}

private func atmosFlag(in data: Data) -> Bool {
    guard let tag = data.range(of: Data("dec3".utf8)), tag.lowerBound >= data.startIndex + 4 else { return false }
    let start = tag.lowerBound - 4
    let size = data[start..<tag.lowerBound].reduce(0) { $0 << 8 | Int($1) }
    guard size >= 13, size < 64, start + size <= data.endIndex else { return false }
    let b = [UInt8](data[tag.upperBound..<(start + size)])
    guard b.count > 1 else { return false }
    var i = 2
    for _ in 0...Int(b[1] & 7) {
        guard i + 2 < b.count else { return false }
        i += (b[i + 2] >> 1) & 0x0F > 0 ? 4 : 3
    }
    return i < b.count && b[i] & 1 == 1
}

// Full-size artwork for every song would use a lot of memory
func smaller(_ image: UIImage) -> UIImage {
    let k = 1200 / max(image.size.width, image.size.height)
    guard k < 1 else { return image }
    return image.preparingThumbnail(of: CGSize(width: image.size.width * k, height: image.size.height * k)) ?? image
}

private let shared = CIContext(options: [.workingColorSpace: NSNull()])

func darkAverage(_ image: UIImage) -> UIColor {
    guard let ci = CIImage(image: image),
          let out = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: ci, kCIInputExtentKey: CIVector(cgRect: ci.extent)])?.outputImage
    else { return .darkGray }
    var p = [UInt8](repeating: 0, count: 4)
    shared.render(out, toBitmap: &p, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
    // Keep the cover's hue, a bit richer, and dark enough for white text
    var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
    UIColor(red: CGFloat(p[0]) / 255, green: CGFloat(p[1]) / 255, blue: CGFloat(p[2]) / 255, alpha: 1)
        .getHue(&h, saturation: &s, brightness: &v, alpha: &a)
    return UIColor(hue: h, saturation: min(s * 1.3, 0.75), brightness: min(max(v * 0.5, 0.14), 0.32), alpha: 1)
}

struct TagEdit: Codable {
    var title: String?, artist: String?, album: String?, genre: String?, year: String?, badge: String?
    var square: Bool?
    var albumArtist: String?
}

struct Playlist: Identifiable, Codable {
    var id = UUID()
    var name: String
    var note = ""
    var updated = Date()
    var songs: [String] = []
    // Set for smart playlists, which find their own songs
    var rules: Rules?
}

struct Album: Identifiable {
    let name: String
    let tracks: [Track]
    var id: String { name }
    var first: Track? { tracks.first }
    var artist: String { first?.artist ?? "" }
    var filedUnder: String { first?.filedUnder ?? "" }
    var year: String { first?.year ?? "" }
    var added: Date { tracks.map(\.added).max() ?? .distantPast }
}

@MainActor final class Library: ObservableObject {
    static let shared = Library()
    @Published var tracks: [Track] = []
    @Published var albums: [Album] = []
    @Published var artists: [String] = []
    @Published var loading = false
    @Published var version = 0
    private var signature = ""

    private static let file = docs.appendingPathComponent("playlists.json")
    @Published var playlists: [Playlist] = (try? JSONDecoder().decode([Playlist].self, from: Data(contentsOf: Library.file))) ?? [] {
        didSet { try? JSONEncoder().encode(playlists).write(to: Library.file) }
    }

    private static let editsFile = docs.appendingPathComponent("edits.json")
    private(set) var edits: [String: TagEdit] = (try? JSONDecoder().decode([String: TagEdit].self, from: Data(contentsOf: Library.editsFile))) ?? [:] {
        didSet { try? JSONEncoder().encode(edits).write(to: Library.editsFile) }
    }

    func change(_ id: UUID, _ edit: (inout Playlist) -> Void) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        edit(&playlists[i])
        var seen = Set<String>()
        playlists[i].songs = playlists[i].songs.filter { seen.insert($0).inserted }
        playlists[i].updated = Date()
    }

    func songs(in list: Playlist) -> [Track] {
        if let rules = list.rules { return rules.pick(self) }
        let byKey = Dictionary(tracks.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        return list.songs.compactMap { byKey[$0] }
    }

    private func audioFiles() -> (songs: [URL], covers: [URL]) {
        let types: Set = ["m4a", "mp4", "m4b", "mp3", "flac", "wav", "aif", "aiff", "aac", "ec3", "ac3", "caf"]
        let all = FileManager.default.enumerator(at: docs, includingPropertiesForKeys: [.contentModificationDateKey, .creationDateKey],
                                                 options: .skipsHiddenFiles)?.allObjects as? [URL] ?? []
        let outside = all.filter { !$0.path.contains("/Covers/") }
        return (outside.filter { types.contains($0.pathExtension.lowercased()) && !isCoverFile($0) }, outside.filter(isCoverFile))
    }

    // Re-reading every file on each return to the app is slow, so skip it when nothing changed
    private func mark(_ files: [URL]) -> String {
        files.map { url in
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return "\(url.lastPathComponent)|\(Int(date.timeIntervalSince1970))"
        }.sorted().joined(separator: "\n")
    }

    func load(force: Bool = false) async {
        // Picks up covers added with the Files app too
        Covers.forget()
        let (files, moving) = audioFiles()
        let sign = mark(files) + "|" + mark(moving) + "|" + Covers.stamp()
        if !force && sign == signature && tracks.count == files.count { return }
        loading = true
        defer { loading = false }
        let edits = self.edits
        var loaded: [Track] = []
        loaded.reserveCapacity(files.count)
        // A few files at a time: fast, without opening hundreds of assets at once
        await withTaskGroup(of: Track.self) { group in
            var next = files.makeIterator()
            for _ in 0..<12 { if let url = next.next() { group.addTask { await Track.load(url, edits: edits) } } }
            while let track = await group.next() {
                loaded.append(track)
                if let url = next.next() { group.addTask { await Track.load(url, edits: edits) } }
            }
        }
        if Task.isCancelled { return }
        signature = sign
        tracks = loaded.sorted { a, b in
            if a.album != b.album { return a.album.localizedStandardCompare(b.album) == .orderedAscending }
            if a.number != b.number { return a.number < b.number }
            return a.url.lastPathComponent.localizedStandardCompare(b.url.lastPathComponent) == .orderedAscending
        }
        var grouped: [String: [Track]] = [:]
        for t in tracks { grouped[t.album, default: []].append(t) }
        albums = grouped.map { Album(name: $0.key, tracks: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        artists = Set(albums.map(\.filedUnder) + tracks.map(\.filedUnder))
            .filter { !$0.isEmpty }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        version += 1
    }

    func save(_ change: TagEdit, for songs: [Track]) async {
        for song in songs {
            var e = edits[song.key] ?? TagEdit()
            e.title = change.title ?? e.title
            e.artist = change.artist ?? e.artist
            e.album = change.album ?? e.album
            e.genre = change.genre ?? e.genre
            e.year = change.year ?? e.year
            e.square = change.square ?? e.square
            e.albumArtist = change.albumArtist ?? e.albumArtist
            if change.badge == "auto" { e.badge = nil } else { e.badge = change.badge ?? e.badge }
            edits[song.key] = e
            if let new = change.album { Covers.copy(album: song.album, to: new) }
        }
        await load(force: true)
    }

    func merge(_ other: [String: TagEdit]) async {
        edits.merge(other) { _, new in new }
        await load(force: true)
    }

    func reset(_ songs: [Track]) async {
        for song in songs { edits[song.key] = nil }
        await load(force: true)
    }

    func delete(_ songs: [Track]) async {
        let keys = Set(songs.map(\.key))
        for song in songs {
            try? FileManager.default.removeItem(at: song.url)
            try? FileManager.default.removeItem(at: song.url.deletingPathExtension().appendingPathExtension("lrc"))
        }
        for i in playlists.indices { playlists[i].songs.removeAll { keys.contains($0) } }
        await load(force: true)
    }

    func add(_ urls: [URL]) async {
        for src in urls {
            let ok = src.startAccessingSecurityScopedResource()
            defer { if ok { src.stopAccessingSecurityScopedResource() } }
            var dst = docs.appendingPathComponent(src.lastPathComponent)
            var n = 2
            while FileManager.default.fileExists(atPath: dst.path) && !sameFile(src, dst) {
                let base = src.deletingPathExtension().lastPathComponent
                dst = docs.appendingPathComponent("\(base) \(n).\(src.pathExtension)")
                n += 1
            }
            if !FileManager.default.fileExists(atPath: dst.path) {
                try? FileManager.default.copyItem(at: src, to: dst)
            }
        }
        await load(force: true)
    }

    private func sameFile(_ a: URL, _ b: URL) -> Bool {
        let sizeA = (try? a.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -1
        let sizeB = (try? b.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -2
        return sizeA == sizeB
    }
}

// Changes twice a second. Kept apart from Player so only views that show the time redraw;
// redrawing everything stopped open menus from responding.
final class Clock: ObservableObject {
    static let shared = Clock()
    @Published var time = 0.0
}

final class Player: ObservableObject {
    static let shared = Player()
    let av = AVPlayer()
    // Kept in step with the library so autoplay and Siri have something to pick from
    var allTracks: [Track] = []
    @Published var autoplay = UserDefaults.standard.object(forKey: "autoplay") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoplay, forKey: "autoplay") }
    }
    private var counted: URL?
    @Published var current: Track?
    @Published var isPlaying = false
    var time: Double {
        get { Clock.shared.time }
        set { Clock.shared.time = newValue }
    }
    @Published var duration = 0.0
    @Published private(set) var queue: [Track] = [] { didSet { saveQueue() } }
    @Published var repeatMode = UserDefaults.standard.integer(forKey: "repeatMode") {
        didSet { UserDefaults.standard.set(repeatMode, forKey: "repeatMode"); shareModes() }
    }
    @Published var shuffle = false { didSet { shareModes() } }
    @Published var sleepAt: Date?
    @Published var sleepAfterSong = false
    @Published var frontLevel = Float(UserDefaults.standard.object(forKey: "frontLevel") as? Double ?? 1) {
        didSet { UserDefaults.standard.set(Double(frontLevel), forKey: "frontLevel") }
    }
    @Published var centerLevel = Float(UserDefaults.standard.object(forKey: "centerLevel") as? Double ?? 1) {
        didSet { UserDefaults.standard.set(Double(centerLevel), forKey: "centerLevel") }
    }
    @Published var bassLevel = Float(UserDefaults.standard.object(forKey: "bassLevel") as? Double ?? 1) {
        didSet { UserDefaults.standard.set(Double(bassLevel), forKey: "bassLevel") }
    }
    @Published var atmosMode = UserDefaults.standard.string(forKey: "atmosMode") ?? "auto" {
        didSet {
            UserDefaults.standard.set(atmosMode, forKey: "atmosMode")
            if voice == nil { av.currentItem?.allowedAudioSpatializationFormats = spatialFormats }
        }
    }
    @Published var rearLeft = Float(UserDefaults.standard.object(forKey: "rearLeft") as? Double ?? 1) {
        didSet { UserDefaults.standard.set(Double(rearLeft), forKey: "rearLeft") }
    }
    @Published var rearRight = Float(UserDefaults.standard.object(forKey: "rearRight") as? Double ?? 1) {
        didSet { UserDefaults.standard.set(Double(rearRight), forKey: "rearRight") }
    }
    @Published var rearStart = UserDefaults.standard.object(forKey: "rearStart") as? Int ?? 4 {
        didSet { UserDefaults.standard.set(rearStart, forKey: "rearStart") }
    }
    @Published var surroundChannels = 6
    @Published var surroundNote = ""
    var pickedRear = UserDefaults.standard.bool(forKey: "pickedRear") {
        didSet { UserDefaults.standard.set(pickedRear, forKey: "pickedRear") }
    }
    @Published var lockStatus = ""
    var rearGain: RearGain?
    @Published var karaoke = false
    @Published var karaokeNote = ""
    @Published var vocals = Float(UserDefaults.standard.object(forKey: "vocals") as? Double ?? 0) {
        didSet { UserDefaults.standard.set(Double(vocals), forKey: "vocals") }
    }
    var voice: VoiceFilter?
    var tone: ToneFilter?
    // Back to normal each time the app opens
    @Published var speed: Float = 1 {
        didSet {
            av.defaultRate = speed
            if av.rate != 0 { av.rate = speed }
            publish()
        }
    }
    @Published var matched = UserDefaults.standard.bool(forKey: "matched") {
        didSet { UserDefaults.standard.set(matched, forKey: "matched"); matchVolume() }
    }
    // Full volume for this song. Below 1 when loud songs are turned down to match.
    private var level: Float = 1
    private var easing: Task<Void, Never>?
    private(set) var index = 0
    private var original: [Track] = []
    private var square: (url: URL, image: UIImage)?
    private var tall: (url: URL, image: UIImage)?
    private var observer: NSKeyValueObservation?
    private var resumeAfterCall = false

    init() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .default, policy: .longFormAudio)
        try? s.setSupportsMultichannelContent(true)
        // Otherwise AirPlay sends songs as video, and Apple TV shows a blank movie screen
        av.allowsExternalPlayback = false
        observer = av.observe(\.timeControlStatus) { [weak self] p, _ in
            DispatchQueue.main.async {
                self?.isPlaying = p.timeControlStatus != .paused
                self?.publish()
                if p.timeControlStatus == .paused { self?.saveSpot() }
            }
        }
        av.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] t in
            guard let self else { return }
            time = t.seconds
            if abs(time - savedTime) > 10 { saveSpot() }
            let d = av.currentItem?.duration.seconds ?? 0
            if d.isFinite, d != duration { duration = d; publish() }
            if let at = sleepAt, Date() >= at { sleepAt = nil; fadeOut() }
            // A song counts as played once you have stayed with it
            if let t = current, counted != t.url, time > min(20, max(t.seconds / 2, 1)) {
                counted = t.url
                let key = t.key
                Task { @MainActor in History.shared.played(key) }
            }
        }
        NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, n.object as? AVPlayerItem === av.currentItem else { return }
            if sleepAfterSong { sleepAfterSong = false; sleepNow(); return }
            if repeatMode == 2 { seek(0); av.play() } else { skip(1) }
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt else { return }
            if AVAudioSession.InterruptionType(rawValue: raw) == .began {
                self?.resumeAfterCall = self?.isPlaying ?? false
            } else {
                let options = n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                if self?.resumeAfterCall == true,
                   AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume) { self?.av.play() }
            }
        }
        let c = MPRemoteCommandCenter.shared()
        c.togglePlayPauseCommand.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            if current == nil { Task { @MainActor in await self.resume() } } else { toggle() }
            return .success
        }
        c.playCommand.addTarget { [weak self] _ in Task { @MainActor in await self?.resume() }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in self?.av.pause(); return .success }
        c.nextTrackCommand.addTarget { [weak self] _ in self?.skip(1); return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in self?.skip(-1); return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            guard let e = e as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self?.seek(e.positionTime); return .success
        }
        c.changeShuffleModeCommand.addTarget { [weak self] e in
            guard let e = e as? MPChangeShuffleModeCommandEvent else { return .commandFailed }
            self?.setShuffle(e.shuffleType != .off); return .success
        }
        c.changeRepeatModeCommand.addTarget { [weak self] e in
            guard let e = e as? MPChangeRepeatModeCommandEvent else { return .commandFailed }
            self?.repeatMode = e.repeatType == .one ? 2 : e.repeatType == .all ? 1 : 0; return .success
        }
        shareModes()
    }

    // Tells the car and Lock Screen whether shuffle and repeat are on
    private func shareModes() {
        let c = MPRemoteCommandCenter.shared()
        c.changeShuffleModeCommand.currentShuffleType = shuffle ? .items : .off
        c.changeRepeatModeCommand.currentRepeatType = repeatMode == 2 ? .one : repeatMode == 1 ? .all : .off
    }

    // iOS may have closed the app since the last song, so pressing play in the car brings it back first
    @MainActor func resume() async {
        if current == nil {
            await Library.shared.load()
            allTracks = Library.shared.tracks
            restore(allTracks)
        }
        stayAwake()
        av.play()
    }

    func play(_ list: [Track], at i: Int, shuffling: Bool? = nil) {
        guard list.indices.contains(i) else { return }
        if let shuffling { shuffle = shuffling }
        original = list
        if shuffle {
            var rest = list
            let pick = rest.remove(at: i)
            queue = [pick] + rest.shuffled()
            index = 0
        } else {
            queue = list
            index = i
        }
        start(queue[index])
    }

    // Remembers the queue and your place in it, so closing the app doesn't lose them
    private struct Session: Codable {
        var queue: [String], original: [String], shuffle: Bool
    }
    private static let sessionFile = docs.appendingPathComponent("session.json")
    private var savedTime = 0.0
    private var restoring = false

    private func saveQueue() {
        guard !restoring else { return }
        let s = Session(queue: queue.map(\.key), original: original.map(\.key), shuffle: shuffle)
        try? JSONEncoder().encode(s).write(to: Player.sessionFile, options: .atomic)
    }

    func saveSpot() {
        guard let current else { return }
        savedTime = time
        UserDefaults.standard.set(current.key, forKey: "lastSong")
        UserDefaults.standard.set(time, forKey: "lastTime")
    }

    // Brings back the last song, paused where you left it
    func restore(_ tracks: [Track]) {
        guard current == nil, !tracks.isEmpty,
              let key = UserDefaults.standard.string(forKey: "lastSong"),
              let s = try? JSONDecoder().decode(Session.self, from: Data(contentsOf: Player.sessionFile)) else { return }
        let byKey = Dictionary(tracks.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let songs = s.queue.compactMap { byKey[$0] }
        guard let i = songs.firstIndex(where: { $0.key == key }) else { return }
        let at = UserDefaults.standard.double(forKey: "lastTime")
        restoring = true
        shuffle = s.shuffle
        original = s.original.compactMap { byKey[$0] }
        queue = songs
        index = i
        restoring = false
        start(songs[i], at: at)
    }

    func clearUpcoming() {
        guard queue.indices.contains(index) else { return }
        queue.removeSubrange((index + 1)...)
    }

    // The same song twice in the queue confuses the list and the position, so a repeat moves instead
    private func takeOut(_ t: Track) {
        guard t.id != current?.id, let i = queue.firstIndex(where: { $0.id == t.id }) else { return }
        queue.remove(at: i)
        if i < index { index -= 1 }
    }

    // With a time given, the song is loaded there and left paused
    private func start(_ t: Track, at spot: Double? = nil) {
        stayAwake()
        let item = AVPlayerItem(url: t.url)
        item.allowedAudioSpatializationFormats = spatialFormats
        // Keeps the pitch the same at other speeds
        item.audioTimePitchAlgorithm = .spectral
        current = t; time = 0; duration = 0; square = nil; tall = nil; lockStatus = ""; counted = nil
        av.replaceCurrentItem(with: item)
        rearGain = nil
        voice = nil
        tone = nil
        karaokeNote = ""
        updateEffects()
        matchVolume()
        if let spot {
            // Already counted before the app closed
            if spot > min(20, max(t.seconds / 2, 1)) { counted = t.url }
            seek(spot)
        } else {
            try? AVAudioSession.sharedInstance().setActive(true)
            av.play()
        }
        saveSpot()
        publish()
        loadPreview(t)
    }

    func setShuffle(_ on: Bool) {
        shuffle = on
        guard let now = current else { return }
        if on {
            queue = [now] + queue.filter { $0.id != now.id }.shuffled()
            index = 0
        } else {
            let base = original.isEmpty ? queue : original
            queue = base
            index = base.firstIndex { $0.id == now.id } ?? 0
        }
    }

    func playNext(_ t: Track) {
        guard current != nil else { return play([t], at: 0) }
        guard t.id != current?.id else { return }
        takeOut(t)
        queue.insert(t, at: min(index + 1, queue.count))
    }

    func addLast(_ t: Track) {
        guard current != nil else { return play([t], at: 0) }
        guard t.id != current?.id else { return }
        takeOut(t)
        queue.append(t)
    }

    func moveInQueue(from: IndexSet, to: Int) {
        let playing = current?.id
        queue.move(fromOffsets: from, toOffset: to)
        index = queue.firstIndex { $0.id == playing } ?? index
    }

    func dropFromQueue(_ offsets: IndexSet) {
        let playing = current?.id
        queue.remove(atOffsets: offsets)
        index = queue.firstIndex { $0.id == playing } ?? min(index, max(queue.count - 1, 0))
    }

    func refresh(_ tracks: [Track]) {
        queue = queue.map { t in tracks.first { $0.id == t.id } ?? t }
        original = original.map { t in tracks.first { $0.id == t.id } ?? t }
        guard let new = tracks.first(where: { $0.id == current?.id }) else { return }
        current = new; square = nil; tall = nil; lockStatus = ""
        publish()
        loadPreview(new)
    }

    private func loadPreview(_ t: Track) {
        if t.isSquare { return }
        let cover = t.video, big = t.bigVideo
        if big == nil && t.bigArt == nil { return }
        Task { @MainActor in
            do {
                guard let made = try await lockClips(t) else { return }
                guard let a = await firstFrame(made.square), let b = await firstFrame(made.tall),
                      current?.url == t.url, current?.video == cover, current?.bigVideo == big else { return }
                square = (made.square, a); tall = (made.tall, b)
                publish()
            } catch {
                lockStatus = "Lock Screen art failed: \(error.localizedDescription)"
            }
        }
    }

    func remove(_ track: Track) {
        if current?.id == track.id { stop() }
        queue.removeAll { $0.id == track.id }
        original.removeAll { $0.id == track.id }
        index = min(index, max(queue.count - 1, 0))
    }

    func stop() {
        av.replaceCurrentItem(with: nil)
        current = nil
        UserDefaults.standard.removeObject(forKey: "lastSong")
        isPlaying = false
        time = 0
        duration = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func sleep(minutes: Int) {
        sleepAfterSong = false
        sleepAt = Date().addingTimeInterval(Double(minutes) * 60)
    }

    func sleepAtEnd() {
        sleepAt = nil
        sleepAfterSong = true
    }

    func cancelSleep() {
        sleepAt = nil
        sleepAfterSong = false
    }

    private func sleepNow() {
        sleepAt = nil
        sleepAfterSong = false
        av.pause()
    }

    private var fade: Task<Void, Never>?

    // The timer turns the music down over 8 seconds before stopping
    private func fadeOut() {
        guard isPlaying else { return }
        easing?.cancel()
        fade = Task { @MainActor [weak self] in
            for step in (0..<40).reversed() {
                self?.av.volume = (self?.level ?? 1) * Float(step) / 40
                try? await Task.sleep(for: .milliseconds(200))
                if Task.isCancelled { return }
            }
            self?.av.pause()
            self?.av.volume = self?.level ?? 1
            self?.fade = nil
        }
    }

    // Touching the controls means you're still listening
    private func stayAwake() {
        fade?.cancel()
        fade = nil
        av.volume = level
    }

    // Turns loud songs down so every song sounds about as loud. Only the volume changes, so Atmos is untouched.
    private func matchVolume() {
        easing?.cancel()
        guard matched, let t = current else { return ease(to: 1) }
        let next = queue.indices.contains(index + 1) ? queue[index + 1] : nil
        easing = Task { @MainActor in
            let found = await Loudness.shared.level(t.url, t.key)
            guard !Task.isCancelled, current?.url == t.url else { return }
            // Unreadable songs get a typical level
            ease(to: found.map(matchedVolume) ?? 0.5)
            // Ready before it plays, so it starts at the right volume
            if let next { _ = await Loudness.shared.level(next.url, next.key) }
        }
    }

    private func ease(to new: Float) {
        let old = av.volume
        level = new
        guard fade == nil else { return }
        guard isPlaying, time > 0.6, abs(old - new) > 0.01 else { av.volume = new; return }
        Task { @MainActor in
            for step in 1...20 {
                guard level == new, fade == nil else { return }
                av.volume = old + (new - old) * Float(step) / 20
                try? await Task.sleep(for: .milliseconds(40))
            }
        }
    }

    func toggle() {
        if fade != nil { return stayAwake() }
        isPlaying ? av.pause() : av.play()
    }

    func skip(_ step: Int) {
        if step < 0 && time > 3 { return seek(0) }
        if queue.indices.contains(index + step) { index += step; start(queue[index]) }
        else if step > 0 && repeatMode > 0 && !queue.isEmpty { index = 0; start(queue[0]) }
        else if step > 0, autoplay, let next = suggestion() {
            queue.append(next)
            index = queue.count - 1
            start(next)
        }
        else if step < 0 { seek(0) }
        else { av.pause(); seek(0) }
    }

    // Autoplay: keep going with something close by, preferring the same artist or genre
    private func suggestion() -> Track? {
        let played = Set(queue.map(\.id))
        let rest = allTracks.filter { !played.contains($0.id) }
        guard !rest.isEmpty, let now = current else { return rest.randomElement() }
        let close = rest.filter { $0.artist == now.artist || (!now.genre.isEmpty && $0.genre == now.genre) }
        return close.randomElement() ?? rest.randomElement()
    }

    func seek(_ s: Double) {
        time = s
        av.seek(to: CMTime(seconds: s, preferredTimescale: 600)) { [weak self] _ in
            DispatchQueue.main.async { self?.publish() }
        }
    }

    private func publish() {
        guard let t = current else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: t.title,
            MPMediaItemPropertyArtist: t.artist,
            MPMediaItemPropertyAlbumTitle: t.album,
            MPMediaItemPropertyPlaybackDuration: duration > 0 ? duration : t.seconds,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: av.currentTime().seconds,
            MPNowPlayingInfoPropertyPlaybackRate: av.rate,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: speed,
            MPNowPlayingInfoPropertyPlaybackQueueCount: queue.count,
            MPNowPlayingInfoPropertyPlaybackQueueIndex: index
        ]
        if let art = t.art {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: art.size) { _ in art }
        }
        let supported = MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys
        for (key, art) in [(MPNowPlayingInfoProperty1x1AnimatedArtwork, square), (MPNowPlayingInfoProperty3x4AnimatedArtwork, tall)] {
            guard let art, supported.contains(key) else { continue }
            info[key] = MPMediaItemAnimatedArtwork(
                artworkID: art.url.path,
                previewImageRequestHandler: { _ in art.image },
                videoAssetFileURLRequestHandler: { _ in art.url })
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
