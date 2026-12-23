import AVKit
import MediaPlayer
import SwiftUI

struct NowPlaying: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var library: Library
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var eq = Equalizer.shared
    @State private var output = ""
    @State private var showQueue = false
    @State private var showLyrics = false
    @State private var showSurround = false
    @State private var showTone = false
    @State private var qualityTrack: Track?
    @State private var infoTrack: Track?

    var body: some View {
        if let t = player.current {
            let tint = Color(t.tint)
            GeometryReader { geo in
                ZStack(alignment: .top) {
                    tint
                    artwork(t, tint, geo.size.height)
                    VStack(spacing: 20) {
                        Spacer(minLength: 0)
                        header(t)
                        TimeBar(track: t, badge: t.badge)
                        controls
                        if player.karaoke { VocalsBar().transition(.opacity) }
                        volume
                        footer
                    }
                    .padding(.horizontal, 30).padding(.bottom, 8)
                }
            }
            .ignoresSafeArea(edges: .top)
            .background(tint.ignoresSafeArea())
            .foregroundStyle(.white)
            .animation(.easeInOut(duration: 0.4), value: t.id)
            .onAppear(perform: readRoute)
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: DispatchQueue.main)) { _ in
                readRoute()
            }
            .sheet(isPresented: $showQueue) { QueueList().presentationDetents([.medium, .large]) }
            .sheet(item: $qualityTrack) { QualityInfo(track: $0).presentationDetents([.medium]) }
            .sheet(item: $infoTrack) { SongInfo(track: $0).presentationDetents([.medium, .large]) }
            .sheet(isPresented: $showSurround) { SurroundControl().presentationDetents([.medium, .large]) }
            .sheet(isPresented: $showTone) {
                NavigationStack { EqualizerPage() }.presentationDetents([.large]).presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showLyrics) { Lyrics(track: t).presentationDetents([.large]) }
        }
    }

    @ViewBuilder func artwork(_ t: Track, _ tint: Color, _ height: CGFloat) -> some View {
        if !t.isSquare && (t.bigVideo != nil || t.bigArt != nil) {
            Color.clear.frame(height: height * 0.7)
                .overlay {
                    if let v = t.bigVideo { LoopingVideo(url: v, active: phase == .active).id(v) }
                    else if let art = t.bigArt { Image(uiImage: art).resizable().scaledToFill() }
                }
                .clipped()
                .overlay {
                    Rectangle().fill(.ultraThinMaterial)
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0.62), .init(color: .black, location: 0.92)],
                                             startPoint: .top, endPoint: .bottom))
                }
                .overlay {
                    LinearGradient(stops: [.init(color: .clear, location: 0.65), .init(color: tint, location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
        } else {
            Art(image: t.art)
                .shadow(color: .black.opacity(0.5), radius: 26, y: 12)
                .scaleEffect(player.isPlaying ? 1 : 0.88)
                .animation(.spring(duration: 0.4), value: player.isPlaying)
                .padding(.horizontal, 34).padding(.top, 58)
        }
    }

    func header(_ t: Track) -> some View {
        let liked = library.isFavorite(t)
        return HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 1) {
                Text(t.title).font(.title2.bold())
                Text(t.artist).font(.title3).opacity(0.7)
            }.lineLimit(1)
            Spacer(minLength: 0)
            Button("Favorite", systemImage: liked ? "star.fill" : "star") { library.toggleFavorite(t) }
                .foregroundStyle(liked ? Color.pink : Color.white)
                .contentTransition(.symbolEffect(.replace))
            NowPlayingMenu(track: t, sleeping: player.sleepAt != nil || player.sleepAfterSong, speed: player.speed,
                           info: $infoTrack, quality: $qualityTrack, surround: $showSurround) { dismiss() }
                .equatable()
        }.labelStyle(.iconOnly).font(.title2)
    }

    var controls: some View {
        HStack(spacing: 68) {
            Button("Previous", systemImage: "backward.fill") { player.skip(-1) }
            Button("Play or pause", systemImage: player.isPlaying ? "pause.fill" : "play.fill") { player.toggle() }
                .font(.system(size: 50)).frame(width: 58, height: 60)
            Button("Next", systemImage: "forward.fill") { player.skip(1) }
        }
        .labelStyle(.iconOnly).font(.largeTitle)
        .buttonStyle(Press()).contentTransition(.symbolEffect(.replace))
    }

    var volume: some View {
        HStack(spacing: 10) {
            Image(systemName: "speaker.fill")
            VolumeSlider().frame(height: 24)
            Image(systemName: "speaker.wave.3.fill")
        }.font(.footnote).opacity(0.8)
    }

    var footer: some View {
        VStack(spacing: 4) {
            // Three on each side, so AirPlay stays in the middle
            HStack(spacing: 0) {
                Button("Lyrics", systemImage: "quote.bubble") { showLyrics = true }
                    .frame(maxWidth: .infinity)
                Button("Karaoke", systemImage: "music.mic") {
                    withAnimation(.easeInOut(duration: 0.25)) { player.setKaraoke(!player.karaoke) }
                }
                .frame(maxWidth: .infinity)
                .foregroundStyle(player.karaoke ? Color.pink : Color.white)
                Button("Shuffle", systemImage: "shuffle") { player.setShuffle(!player.shuffle) }
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(player.shuffle ? Color.pink : Color.white)
                Image(systemName: output.contains("AirPods") ? "airpods.pro" : "airplayaudio")
                    .overlay { RoutePicker().frame(width: 44, height: 44) }
                    .frame(maxWidth: .infinity)
                Button("Repeat", systemImage: player.repeatMode == 2 ? "repeat.1" : "repeat") {
                    player.repeatMode = (player.repeatMode + 1) % 3
                }
                .frame(maxWidth: .infinity)
                .foregroundStyle(player.repeatMode > 0 ? Color.pink : Color.white)
                Button("Equalizer", systemImage: "slider.vertical.3") { showTone = true }
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(eq.on ? Color.pink : Color.white)
                Button("Queue", systemImage: "list.bullet") { showQueue = true }
                    .frame(maxWidth: .infinity)
            }
            .labelStyle(.iconOnly).font(.title3)
            // Keeps the sleep countdown moving
            TimelineView(.periodic(from: .now, by: 15)) { _ in
                Text(note).font(.caption.bold()).lineLimit(1).frame(height: 16)
            }
        }.opacity(0.85)
    }

    var note: String {
        if !player.lockStatus.isEmpty { return player.lockStatus }
        if !player.karaokeNote.isEmpty { return player.karaokeNote }
        if player.sleepAfterSong { return "Sleep when this song ends" }
        if let at = player.sleepAt {
            return "Sleep in \(max(Int(at.timeIntervalSinceNow / 60) + 1, 1)) min"
        }
        if player.speed != 1 { return "\(speedText(player.speed)) speed" }
        return output
    }

    func readRoute() {
        let o = AVAudioSession.sharedInstance().currentRoute.outputs.first
        output = o?.portType == .builtInSpeaker ? "" : o?.portName ?? ""
    }
}

func speedText(_ speed: Float) -> String { speed == 1 ? "Normal" : String(format: "%g×", speed) }

struct TimeBar: View {
    @EnvironmentObject var player: Player
    @ObservedObject private var clock = Clock.shared
    let track: Track
    var badge = ""
    @State private var drag: Double?

    var body: some View {
        let now = drag ?? clock.time
        let total = player.duration > 0 ? player.duration : track.seconds
        VStack(spacing: 2) {
            Bar(value: total > 0 ? now / total : 0,
                change: { drag = $0 * total },
                done: { player.seek($0 * total); drag = nil })
            HStack {
                Text(timeText(now))
                Spacer()
                Text("-" + timeText(max(total - now, 0)))
            }
            .overlay { infoLine([badge]).fontWeight(.semibold) }
            .font(.caption.monospacedDigit()).opacity(0.65)
        }
    }
}

struct Bar: View {
    let value: Double
    let change: (Double) -> Void
    let done: (Double) -> Void
    @State private var dragging = false

    var body: some View {
        GeometryReader { g in
            let part = { (x: CGFloat) in Double(min(max(x / max(g.size.width, 1), 0), 1)) }
            Capsule().fill(.white.opacity(0.25))
                .overlay(alignment: .leading) {
                    Capsule().fill(.white).frame(width: g.size.width * min(max(value, 0), 1))
                }
                .clipShape(Capsule())
                .frame(height: dragging ? 12 : 7).frame(maxHeight: .infinity)
                .animation(.spring(duration: 0.25), value: dragging)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { dragging = true; change(part($0.location.x)) }
                    .onEnded { dragging = false; done(part($0.location.x)) })
        }.frame(height: 24)
    }
}

struct VolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let v = MPVolumeView()
        v.showsRouteButton = false
        v.setVolumeThumbImage(UIImage(), for: .normal)
        v.tintColor = .white
        return v
    }
    func updateUIView(_ v: MPVolumeView, context: Context) {}
}

struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = .clear
        v.activeTintColor = .clear
        return v
    }
    func updateUIView(_ v: AVRoutePickerView, context: Context) {}
}

struct QueueList: View {
    @EnvironmentObject var player: Player
    @State private var saved = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("Shuffle", systemImage: "shuffle", isOn: Binding(
                        get: { player.shuffle }, set: { player.setShuffle($0) }))
                    Toggle("Autoplay", systemImage: "infinity", isOn: $player.autoplay)
                    Button {
                        player.repeatMode = (player.repeatMode + 1) % 3
                    } label: {
                        HStack {
                            Label(["Repeat off", "Repeat all", "Repeat one"][player.repeatMode],
                                  systemImage: player.repeatMode == 2 ? "repeat.1" : "repeat")
                            Spacer()
                            if player.repeatMode > 0 { Image(systemName: "checkmark").foregroundStyle(.pink) }
                        }
                    }.foregroundStyle(.primary)
                }
                Section("Queue") {
                    ForEach(Array(player.queue.enumerated()), id: \.element.id) { i, t in
                        Button {
                            player.play(player.queue, at: i)
                        } label: {
                            HStack(spacing: 12) {
                                Art(image: t.art).frame(width: 42)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(t.title).lineLimit(1)
                                    Text(t.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                if t.id == player.current?.id { PlayingMark(moving: player.isPlaying) }
                            }
                        }
                        .foregroundStyle(t.id == player.current?.id ? Color.pink : Color.primary)
                    }
                    .onMove { from, to in player.moveInQueue(from: from, to: to) }
                    .onDelete { player.dropFromQueue($0) }
                }
            }
            .navigationTitle("Queue").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    QueueOptions(saved: $saved)
                }
                ToolbarItem(placement: .topBarTrailing) { EditButton() }
            }
            .alert("Saved as a playlist", isPresented: $saved) { Button("OK") {} } message: { Text("It's in your Library.") }
        }
    }
}

// Doesn't watch the player: its twice-a-second updates would redraw the open menu
struct QueueOptions: View {
    @EnvironmentObject var library: Library
    @Binding var saved: Bool

    var body: some View {
        Menu("Queue options", systemImage: "ellipsis") {
            Button("Save as playlist", systemImage: "text.badge.plus") {
                library.newPlaylist(Player.shared.queue, name: "Saved queue")
                saved = true
            }
            Button("Clear upcoming songs", systemImage: "trash", role: .destructive) { Player.shared.clearUpcoming() }
        }
    }
}

// Only redrawn when something in it changes, for the same reason as QueueOptions
struct NowPlayingMenu: View, Equatable {
    let track: Track
    let sleeping: Bool
    let speed: Float
    @Binding var info: Track?
    @Binding var quality: Track?
    @Binding var surround: Bool
    let leave: () -> Void
    @AppStorage("autoplay") private var autoplay = true

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.track.id == b.track.id && a.track.badge == b.track.badge && a.track.album == b.track.album
            && a.track.filedUnder == b.track.filedUnder && a.sleeping == b.sleeping && a.speed == b.speed
    }

    var body: some View {
        Menu {
            PlaylistMenu(tracks: [track])
            GoToButtons(track: track, before: leave)
            Button("Song info", systemImage: "info.circle") { info = track }
            if track.badge == "Dolby Atmos" {
                Button("Speaker levels", systemImage: "hifispeaker.2") { surround = true }
            } else {
                Button("Sound quality", systemImage: "waveform") { quality = track }
            }
            Picker("Speed", systemImage: "gauge.with.needle", selection: Binding(
                get: { speed }, set: { Player.shared.speed = $0 })) {
                ForEach([0.5, 0.75, 1, 1.25, 1.5, 2] as [Float], id: \.self) { Text(speedText($0)).tag($0) }
            }.pickerStyle(.menu)
            Toggle("Autoplay", systemImage: "infinity", isOn: Binding(
                get: { autoplay }, set: { Player.shared.autoplay = $0 }))
            Menu("Sleep timer", systemImage: "moon.zzz") {
                if sleeping { Button("Turn off", systemImage: "xmark") { Player.shared.cancelSleep() } }
                Button("When this song ends") { Player.shared.sleepAtEnd() }
                ForEach([15, 30, 45, 60, 90], id: \.self) { m in
                    Button("\(m) minutes") { Player.shared.sleep(minutes: m) }
                }
            }
            ShareLink(item: track.url)
        } label: { Image(systemName: "ellipsis").frame(width: 30, height: 30) }
    }
}
