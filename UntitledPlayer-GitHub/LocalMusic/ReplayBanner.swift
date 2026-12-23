import SwiftUI

// The wide card at the bottom of Home, showing the album you play most.
// It moves if that album has a GIF or video cover.
struct ReplayBanner: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var history: History

    var topAlbum: Album? {
        var best: Album?, most = 0
        for album in library.albums where !album.name.isEmpty {
            let plays = album.tracks.reduce(0) { $0 + history.count($1) }
            if plays > most { best = album; most = plays }
        }
        return best
    }

    var body: some View {
        let album = topAlbum
        let lead = album?.mover ?? album?.first
        let video = lead?.bannerVideo ?? lead?.video
        let tint = Color(lead?.tint ?? .darkGray)
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        Color.clear
            .frame(maxWidth: .infinity).frame(height: 220)
            .background {
                tint
                    .overlay { if let art = lead?.bigArt { Image(uiImage: art).resizable().scaledToFill() } }
                    .overlay { if let video { MovingCover(url: video) } }
            }
            .overlay {
                LinearGradient(stops: [.init(color: .clear, location: 0.2),
                                       .init(color: tint.opacity(0.85), location: 0.72),
                                       .init(color: tint, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Your Replay").font(.title2.bold())
                        Text(album.map { "Most played: \($0.name)" } ?? "Top songs, artists and albums")
                            .font(.subheadline).opacity(0.85).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.body.bold()).opacity(0.7).padding(.bottom, 3)
                }
                .foregroundStyle(.white)
                .padding(18)
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(.white.opacity(0.1), lineWidth: 0.5) }
            .contentShape(shape)
            .accessibilityElement(children: .combine)
    }
}
