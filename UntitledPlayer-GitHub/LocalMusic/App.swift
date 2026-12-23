import AVKit
import SwiftUI

@main struct LocalMusicApp: App {
    @StateObject private var library = Library.shared
    @StateObject private var player = Player.shared
    @StateObject private var history = History.shared
    @StateObject private var router = Router.shared

    // Without this the car's buttons do nothing until the app has been on screen
    init() { _ = Player.shared }

    var body: some Scene {
        WindowGroup {
            Shell()
                .environmentObject(library)
                .environmentObject(player)
                .environmentObject(history)
                .environmentObject(router)
                .tint(.pink)
        }
    }
}

struct Art: View {
    let image: UIImage?
    var round = false

    var body: some View {
        LinearGradient(colors: [Color(white: 0.3), Color(white: 0.17)], startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFill() }
                else { Image(systemName: "music.note").font(.title2).foregroundStyle(.white.opacity(0.4)) }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(round ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 10)))
    }
}

struct Shell: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var router: Router
    @Environment(\.scenePhase) private var phase
    @State private var showPlayer = false

    var body: some View {
        TabView(selection: $router.tab) {
            Tab("Home", systemImage: "music.note.house.fill", value: "home") {
                NavigationStack(path: $router.home) { HomePage().places() }
            }
            Tab("Library", systemImage: "music.note.square.stack.fill", value: "library") {
                NavigationStack(path: $router.library) { LibraryPage().places() }
            }
            Tab("Settings", systemImage: "gearshape", value: "settings") { NavigationStack { SettingsPage() } }
            Tab("Search", systemImage: "magnifyingglass", value: "search", role: .search) {
                NavigationStack(path: $router.search) { SearchPage().places() }
            }
        }
        .tabViewBottomAccessory { MiniPlayer(open: $showPlayer) }
        .tabBarMinimizeBehavior(.onScrollDown)
        .sheet(isPresented: $showPlayer) { NowPlaying().presentationDragIndicator(.visible) }
        .task(id: phase) {
            if phase == .active {
                await library.load()
                player.allTracks = library.tracks
                player.restore(library.tracks)
            } else { player.saveSpot() }
        }
        .onChange(of: library.version) {
            player.allTracks = library.tracks
            Shortcuts.updateAppShortcutParameters()
        }
        .onChange(of: library.playlists.map(\.name)) { Shortcuts.updateAppShortcutParameters() }
        .preferredColorScheme(.dark)
    }
}

struct MiniPlayer: View {
    @EnvironmentObject var player: Player
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    @Binding var open: Bool

    var compact: Bool { placement == .inline }

    var body: some View {
        let t = player.current
        HStack(spacing: compact ? 8 : 10) {
            cover(t)
            VStack(alignment: .leading, spacing: 0) {
                Text(t?.title ?? "Not Playing")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(t == nil ? .secondary : .primary)
                if !compact, let artist = t?.artist, !artist.isEmpty {
                    Text(artist).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .id(t?.id)
            .transition(.opacity)
            Spacer(minLength: 8)
            Button("Play or pause", systemImage: player.isPlaying ? "pause.fill" : "play.fill") { player.toggle() }
                .font(compact ? .body : .title3)
                .frame(width: 34, height: 34)
                .contentTransition(.symbolEffect(.replace))
            if !compact {
                Button("Next", systemImage: "forward.fill") { player.skip(1) }
                    .font(.title3)
                    .frame(width: 34, height: 34)
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .disabled(t == nil)
        .padding(.leading, compact ? 10 : 11)
        .padding(.trailing, compact ? 8 : 12)
        .animation(.easeInOut(duration: 0.25), value: t?.id)
        .contentShape(Rectangle())
        .onTapGesture { if t != nil { open = true } }
        // Swipe across the mini player to change songs
        .gesture(DragGesture(minimumDistance: 35).onEnded {
            guard t != nil else { return }
            if $0.translation.width < -35 { player.skip(1) }
            else if $0.translation.width > 35 { player.skip(-1) }
        })
    }

    func cover(_ t: Track?) -> some View {
        let shape = RoundedRectangle(cornerRadius: compact ? 7 : 9, style: .continuous)
        return ZStack {
            Color(white: 0.24)
            if let art = t?.art {
                Image(uiImage: art).resizable().interpolation(.high).scaledToFill()
                    .id(t?.id)
                    .transition(.opacity)
            } else {
                Image(systemName: "music.note").font(.footnote).foregroundStyle(.white.opacity(0.5))
            }
        }
        .frame(width: compact ? 28 : 36, height: compact ? 28 : 36)
        .clipShape(shape)
        // A thin edge keeps dark covers from melting into the glass
        .overlay { shape.strokeBorder(.white.opacity(0.14), lineWidth: 0.5) }
        .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
        .accessibilityHidden(true)
    }
}

final class VideoView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    let player = AVQueuePlayer()
    var looper: AVPlayerLooper?
}

struct LoopingVideo: UIViewRepresentable {
    let url: URL
    let active: Bool

    func makeUIView(context: Context) -> VideoView {
        let v = VideoView()
        v.player.isMuted = true
        v.player.allowsExternalPlayback = false
        v.player.preventsDisplaySleepDuringVideoPlayback = false
        v.looper = AVPlayerLooper(player: v.player, templateItem: AVPlayerItem(url: url))
        let layer = v.layer as! AVPlayerLayer
        layer.player = v.player
        layer.videoGravity = .resizeAspectFill
        return v
    }

    func updateUIView(_ v: VideoView, context: Context) { active ? v.player.play() : v.player.pause() }

    static func dismantleUIView(_ v: VideoView, coordinator: ()) {
        v.player.pause()
        v.looper?.disableLooping()
    }
}
