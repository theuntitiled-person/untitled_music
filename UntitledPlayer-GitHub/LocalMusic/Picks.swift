import SwiftUI

struct Pick: Identifiable {
    let album: Album
    let reason: String
    var id: String { album.name }
}

// Albums for the big cards on Home. The choice changes once a day, and albums
// with a moving cover come first because that is what the cards are for.
@MainActor func makePicks(_ library: Library, _ history: History, limit: Int = 3) -> [Pick] {
    let day = Int(Calendar.current.startOfDay(for: Date()).timeIntervalSince1970)
    let named = library.albums.filter { !$0.name.isEmpty }
    let spots = Dictionary(named.map { ($0.name, stableHash("\(day)|pick|\($0.name)")) }, uniquingKeysWith: { a, _ in a })
    let sorted = named.sorted { (a: Album, b: Album) -> Bool in
        let aMoves = a.mover != nil, bMoves = b.mover != nil
        if aMoves != bMoves { return aMoves }
        return (spots[a.name] ?? 0) < (spots[b.name] ?? 0)
    }
    let chosen = sorted.prefix(limit)

    var plays: [String: Int] = [:]
    for t in library.tracks { plays[t.filedUnder, default: 0] += history.count(t) }
    let now = Date()
    return chosen.map { album in
        let count = album.tracks.reduce(0) { $0 + history.count($1) }
        let last = album.tracks.map { history.last($0) }.max() ?? .distantPast
        let artist = album.filedUnder
        let reason: String
        if count == 0 && now.timeIntervalSince(album.added) < 14 * 86400 { reason = "New in your library" }
        else if count == 0 && plays[artist, default: 0] >= 3 { reason = "Because you listen to \(artist)" }
        else if count == 0 { reason = "Not played yet" }
        else if now.timeIntervalSince(last) > 30 * 86400 { reason = "Worth another listen" }
        else if count >= 10 { reason = "One of your favorites" }
        else { reason = "Keep listening" }
        return Pick(album: album, reason: reason)
    }
}

// Plays a cover video only while it can be seen, to save battery.
// Stays still with Reduce Motion or Low Power Mode on.
struct MovingCover: View {
    let url: URL
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var seen = false
    @State private var showing = false
    @State private var saving = ProcessInfo.processInfo.isLowPowerModeEnabled

    var body: some View {
        Color.clear
            .overlay {
                if !still && !saving && showing {
                    LoopingVideo(url: url, active: phase == .active && seen).id(url)
                }
            }
            .clipped()
            .allowsHitTesting(false)
            .onScrollVisibilityChange(threshold: 0.3) { seen = $0 }
            .onAppear { showing = true }
            .onDisappear { showing = false }
            .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: RunLoop.main)) { _ in
                saving = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
    }
}

// A tall card like the ones at the top of Apple Music's Home
struct PickCard: View {
    let pick: Pick
    static let width: CGFloat = 280, height: CGFloat = 374

    var body: some View {
        let first = pick.album.mover ?? pick.album.first
        // Anything that moves beats a still picture, even a still banner
        let video = first?.bannerVideo ?? first?.video
        let tint = Color(first?.tint ?? .darkGray)
        // A banner fills the card; a square cover sits at the top and melts into its color
        let tall = first?.bannerVideo != nil || (video == nil && first?.banner != nil)
        let coverHeight = tall ? Self.height : Self.width
        ZStack(alignment: .top) {
            tint
            Color.clear
                .overlay {
                    if let art = tall ? first?.bigArt : first?.art { Image(uiImage: art).resizable().scaledToFill() }
                    else { Image(systemName: "music.note").font(.largeTitle).foregroundStyle(.white.opacity(0.4)) }
                }
                .overlay { if let video { MovingCover(url: video) } }
                .frame(width: Self.width, height: coverHeight)
                .clipped()
                .overlay {
                    LinearGradient(stops: [.init(color: .clear, location: tall ? 0.5 : 0.6),
                                           .init(color: tint.opacity(0.85), location: tall ? 0.8 : 0.93),
                                           .init(color: tint, location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
        }
        .frame(width: Self.width, height: Self.height)
        .overlay(alignment: .bottomLeading) {
            VStack(alignment: .leading, spacing: 3) {
                Text(pick.reason).font(.caption.weight(.semibold)).opacity(0.8)
                Text(pick.album.name).font(.title3.bold()).lineLimit(2).multilineTextAlignment(.leading)
                Text([pick.album.artist, pick.album.year].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline).opacity(0.8).lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding(16)
            // Leaves room for the play button
            .padding(.trailing, 54)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.1), lineWidth: 0.5) }
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct PicksShelf: View {
    @EnvironmentObject var player: Player
    let picks: [Pick]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Heading(title: "Top picks for you").padding(.horizontal)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 14) {
                    ForEach(picks) { pick in
                        NavigationLink(value: Place.album(pick.album.name)) { PickCard(pick: pick) }
                            .contextMenu {
                                Button("Play", systemImage: "play") { player.play(pick.album.tracks, at: 0, shuffling: false) }
                                Button("Shuffle", systemImage: "shuffle") {
                                    player.play(pick.album.tracks, at: Int.random(in: pick.album.tracks.indices), shuffling: true)
                                }
                            }
                            .overlay(alignment: .bottomTrailing) { playButton(pick.album) }
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .frame(height: PickCard.height)
        }
    }

    func playButton(_ album: Album) -> some View {
        let here = player.current?.album == album.name
        let on = here && player.isPlaying
        return Button {
            if here { player.toggle() } else { player.play(album.tracks, at: 0, shuffling: false) }
        } label: {
            Image(systemName: on ? "pause.fill" : "play.fill")
                .font(.body.bold()).foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44)
                .background(.white.opacity(0.22), in: Circle())
        }
        .accessibilityLabel(on ? "Pause \(album.name)" : "Play \(album.name)")
        .padding(14)
    }
}
