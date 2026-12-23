import SwiftUI

struct LyricLine: Identifiable {
    let id: Int
    var time: Double?
    let text: String
}

enum LyricFile {
    static func url(_ t: Track) -> URL { t.url.deletingPathExtension().appendingPathExtension("lrc") }
    static func raw(_ t: Track) -> String { (try? String(contentsOf: url(t), encoding: .utf8)) ?? t.lyrics }

    static func parse(_ raw: String) -> [LyricLine] {
        var made: [LyricLine] = []
        for row in raw.split(whereSeparator: \.isNewline) {
            guard row.hasPrefix("["), let end = row.firstIndex(of: "]") else {
                let text = row.trimmingCharacters(in: .whitespaces)
                if !text.isEmpty { made.append(LyricLine(id: made.count, time: nil, text: text)) }
                continue
            }
            let inside = row[row.index(after: row.startIndex)..<end]
            let stamp = inside.split(separator: ":")
            let text = String(row[row.index(after: end)...]).trimmingCharacters(in: .whitespaces)
            if stamp.count == 2, let m = Double(stamp[0]), let s = Double(stamp[1]) {
                if !text.isEmpty { made.append(LyricLine(id: made.count, time: m * 60 + s, text: text)) }
            } else if !inside.contains(":") {
                // A heading such as [Chorus], not a tag such as [ar:Artist]
                made.append(LyricLine(id: made.count, time: nil, text: String(row)))
            }
        }
        return made
    }

    static func write(_ text: String, for t: Track) throws {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty {
            if FileManager.default.fileExists(atPath: url(t).path) { try FileManager.default.removeItem(at: url(t)) }
        } else { try clean.write(to: url(t), atomically: true, encoding: .utf8) }
    }

    static func timed(_ lines: [LyricLine]) -> String {
        lines.map { line in
            guard let time = line.time else { return line.text }
            let c = Int((max(time, 0) * 100).rounded())
            return String(format: "[%02d:%02d.%02d]", c / 6000, c / 100 % 60, c % 100) + line.text
        }.joined(separator: "\n")
    }

    static func offset(_ t: Track) -> Double {
        (UserDefaults.standard.dictionary(forKey: "lyricOffsets")?[t.key] as? Double) ?? 0
    }
    static func setOffset(_ value: Double, _ t: Track) {
        var all = UserDefaults.standard.dictionary(forKey: "lyricOffsets") ?? [:]
        all[t.key] = value == 0 ? nil : value
        UserDefaults.standard.set(all, forKey: "lyricOffsets")
    }
}

struct LyricLines: View {
    @ObservedObject private var clock = Clock.shared
    let lines: [LyricLine]
    let offset: Double
    var hold: (LyricLine) -> Void = { _ in }

    var body: some View {
        let now = lines.lastIndex { ($0.time ?? .infinity) + offset <= clock.time }
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    ForEach(lines) { line in
                        let lit = line.time == nil || line.id == now
                        Text(line.text)
                            .font(.title.bold())
                            .opacity(lit ? 1 : 0.4)
                            .blur(radius: lit ? 0 : 0.8)
                            .scaleEffect(line.id == now ? 1.03 : 1, anchor: .leading)
                            .id(line.id)
                            .onTapGesture { if let time = line.time { Player.shared.seek(max(time + offset, 0)) } }
                            .onLongPressGesture { hold(line) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(28)
                .animation(.easeInOut(duration: 0.25), value: now)
            }
            .scrollIndicators(.hidden)
            .mask {
                LinearGradient(stops: [.init(color: .black, location: 0.86), .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            }
            .onChange(of: now) { _, i in
                if let i { withAnimation { scroll.scrollTo(i, anchor: .center) } }
            }
        }
    }
}

// Synced lyrics from Song.lrc, or lyrics stored inside the song
struct Lyrics: View {
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) private var dismiss
    let track: Track
    @State private var lines: [LyricLine] = []
    @State private var offset = 0.0
    // Held as songs, not switches: the song can change while these are open
    @State private var editing: Track?
    @State private var syncing: Track?
    @State private var sharing: CardStart?

    struct CardStart: Identifiable {
        let id = UUID()
        let track: Track
        let lines: [LyricLine]
        let first: Int
    }

    var timed: Bool { lines.contains { $0.time != nil } }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                LyricLines(lines: lines, offset: offset) { share($0) }
                    .overlay { if lines.isEmpty { empty } }
                    .frame(maxHeight: .infinity)
                controls
            }
            .background { backdrop }
            .navigationTitle(track.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Close", systemImage: "xmark") { dismiss() } }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if !lines.isEmpty {
                        LyricsMenu(song: track.id, timed: timed, offset: offset, edit: { editing = track },
                                   sync: { syncing = track }, share: { share(nil) }, shift: shift).equatable()
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .task(id: track.id) { read() }
        .sheet(item: $editing, onDismiss: read) { LyricEditor(track: $0) }
        .sheet(item: $sharing) { LyricCardMaker(track: $0.track, lines: $0.lines, first: $0.first, last: $0.first) }
        .sheet(item: $syncing, onDismiss: read) { LyricSync(track: $0, lines: lines) }
    }

    var backdrop: some View {
        Color(track.tint)
            .overlay { if let art = track.art { Image(uiImage: art).resizable().scaledToFill().blur(radius: 60).opacity(0.75) } }
            .overlay { Color.black.opacity(0.35) }
            .clipped().ignoresSafeArea()
    }

    var controls: some View {
        VStack(spacing: 6) {
            TimeBar(track: track)
            HStack(spacing: 60) {
                Button("Previous", systemImage: "backward.fill") { player.skip(-1) }
                Button("Play or pause", systemImage: player.isPlaying ? "pause.fill" : "play.fill") { player.toggle() }
                    .font(.system(size: 38)).frame(width: 48, height: 48)
                Button("Next", systemImage: "forward.fill") { player.skip(1) }
            }
            .labelStyle(.iconOnly).font(.title2).buttonStyle(Press())
        }
        .padding(.horizontal, 30).padding(.top, 10).padding(.bottom, 6)
    }

    var empty: some View {
        ContentUnavailableView {
            Label("No lyrics", systemImage: "quote.bubble")
        } description: {
            Text("Paste them in, then tap along to sync them with the song.")
        } actions: {
            Button("Add lyrics") { editing = track }.buttonStyle(.borderedProminent)
        }
    }

    // Starts from the line you held, or the one being sung
    func share(_ line: LyricLine?) {
        let i = lines.firstIndex { $0.id == line?.id }
            ?? lines.lastIndex { ($0.time ?? .infinity) + offset <= Clock.shared.time } ?? 0
        guard lines.indices.contains(i) else { return }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        sharing = CardStart(track: track, lines: lines, first: i)
    }

    func shift(_ by: Double) {
        offset += by
        LyricFile.setOffset(offset, track)
    }

    func read() {
        lines = LyricFile.parse(LyricFile.raw(track))
        offset = LyricFile.offset(track)
    }
}

// Only redrawn when something in it changes, for the same reason as QueueOptions
struct LyricsMenu: View, Equatable {
    let song: URL
    let timed: Bool
    let offset: Double
    let edit: () -> Void
    let sync: () -> Void
    let share: () -> Void
    let shift: (Double) -> Void

    nonisolated static func == (a: Self, b: Self) -> Bool { a.song == b.song && a.timed == b.timed && a.offset == b.offset }

    var body: some View {
        Menu("Lyrics options", systemImage: "ellipsis") {
            Button("Share lyrics", systemImage: "square.and.arrow.up", action: share)
            Button("Edit lyrics", systemImage: "pencil", action: edit)
            Button(timed ? "Sync again" : "Sync to the song", systemImage: "metronome", action: sync)
            if timed {
                Section(offset == 0 ? "Timing" : String(format: "Timing: %+.1f seconds", offset)) {
                    Button("Show sooner", systemImage: "backward") { shift(-0.5) }
                    Button("Show later", systemImage: "forward") { shift(0.5) }
                    if offset != 0 { Button("Reset timing", systemImage: "arrow.counterclockwise") { shift(-offset) } }
                }
                .menuActionDismissBehavior(.disabled)
            }
        }
    }
}

struct LyricEditor: View {
    @Environment(\.dismiss) private var dismiss
    let track: Track
    @State private var text = ""
    @State private var problem = ""
    @State private var failed = false

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .padding(.horizontal, 12)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("Paste or type lyrics, one line each").foregroundStyle(.tertiary)
                            .padding(.horizontal, 17).padding(.top, 8).allowsHitTesting(false)
                    }
                }
                .navigationTitle("Edit lyrics").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            do { try LyricFile.write(text, for: track); dismiss() }
                            catch { problem = error.localizedDescription; failed = true }
                        }
                    }
                }
        }
        .interactiveDismissDisabled()
        .onAppear { text = LyricFile.raw(track) }
        .alert("Lyrics weren't saved", isPresented: $failed) { Button("OK") {} } message: { Text(problem) }
    }
}

// Plays the song from the start; tap as each line begins to time it
struct LyricSync: View {
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) private var dismiss
    let track: Track
    @State var lines: [LyricLine]
    @State private var next = 0
    @State private var problem = ""
    @State private var failed = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                ScrollViewReader { scroll in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            ForEach(lines) { line in
                                HStack(alignment: .firstTextBaseline, spacing: 12) {
                                    Text(line.id < next ? timeText(line.time ?? 0) : "–:––")
                                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 38, alignment: .trailing)
                                    Text(line.text).font(.title3.bold())
                                        .foregroundStyle(line.id == next ? Color.pink : line.id < next ? .secondary : .primary)
                                }.id(line.id)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(24)
                    }
                    .onChange(of: next) { _, i in withAnimation { scroll.scrollTo(min(i, lines.count - 1), anchor: .center) } }
                }
                Button(action: mark) {
                    Text(next < lines.count ? "Tap when the pink line starts" : "All lines synced")
                        .font(.headline).frame(maxWidth: .infinity).frame(height: 84)
                }
                .buttonStyle(.borderedProminent).disabled(next >= lines.count)
                .padding(.horizontal, 24)
                HStack(spacing: 44) {
                    Button("Start over", systemImage: "arrow.counterclockwise", action: restart).disabled(moved)
                    Button("Undo line", systemImage: "arrow.uturn.backward", action: undo).disabled(next == 0 || moved)
                }.padding(.bottom, 18)
            }
            .navigationTitle("Sync lyrics").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(next < lines.count) }
            }
        }
        .interactiveDismissDisabled()
        .onAppear(perform: restart)
        // Another song's time would give the wrong timings, but a finished sync can still be saved
        .onChange(of: player.current?.id) { _, id in if id != track.id && next < lines.count { dismiss() } }
        .alert("Lyrics weren't saved", isPresented: $failed) { Button("OK") {} } message: { Text(problem) }
    }

    var moved: Bool { player.current?.id != track.id }

    func mark() {
        guard next < lines.count else { return }
        lines[next].time = player.av.currentTime().seconds
        next += 1
    }

    // Steps back a line and rewinds a little so you can catch it again
    func undo() {
        guard next > 0 else { return }
        next -= 1
        player.seek(max((lines[next].time ?? 0) - 3, 0))
    }

    func restart() {
        next = 0
        player.seek(0)
        player.av.play()
    }

    func save() {
        do {
            try LyricFile.write(LyricFile.timed(lines), for: track)
            LyricFile.setOffset(0, track)
            dismiss()
        } catch { problem = error.localizedDescription; failed = true }
    }
}
