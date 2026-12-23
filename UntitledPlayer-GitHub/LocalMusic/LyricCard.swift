import SwiftUI

// Turns a few lyric lines into a picture to share
struct LyricCardMaker: View {
    @Environment(\.dismiss) private var dismiss
    let track: Track
    let lines: [LyricLine]
    @State var first: Int
    @State var last: Int
    @State private var file: URL?
    @State private var picture = UIImage()

    static let limit = 5

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                LyricCard(track: track, lines: picked)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .shadow(color: .black.opacity(0.4), radius: 18, y: 8)
                    .scaleEffect(0.86)
                    .frame(height: 330)
                ScrollViewReader { scroll in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(lines.enumerated()), id: \.element.id) { i, line in
                                let on = (first...last).contains(i)
                                Button { pick(i) } label: {
                                    HStack {
                                        Text(line.text).font(.headline).multilineTextAlignment(.leading)
                                        Spacer(minLength: 10)
                                        if on { Image(systemName: "checkmark").font(.subheadline.bold()).foregroundStyle(.pink) }
                                    }
                                    .padding(.horizontal, 14).padding(.vertical, 11)
                                    .background(on ? Color.white.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 12))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain).opacity(on ? 1 : 0.55)
                                .accessibilityAddTraits(on ? .isSelected : [])
                                .id(i)
                            }
                        }
                        .padding(.horizontal, 14).padding(.bottom, 24)
                    }
                    .onAppear { scroll.scrollTo(first, anchor: .center) }
                }
            }
            .navigationTitle("Share lyrics").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if let file { ShareLink(item: file, preview: SharePreview("\(track.title) lyrics", image: Image(uiImage: picture))) }
                }
            }
            .task(id: "\(first)-\(last)") { file = draw() }
        }
    }

    var picked: [String] { lines[first...last].map(\.text) }

    // Tapping next to the picked lines adds one, tapping an end drops it, and anywhere else starts again
    func pick(_ i: Int) {
        let size = last - first + 1
        if i == first - 1, size < Self.limit { first = i }
        else if i == last + 1, size < Self.limit { last = i }
        else if i == first, size > 1 { first += 1 }
        else if i == last, size > 1 { last -= 1 }
        else { first = i; last = i }
    }

    func draw() -> URL? {
        let maker = ImageRenderer(content: LyricCard(track: track, lines: picked))
        maker.scale = 3
        guard let image = maker.uiImage, let data = image.pngData() else { return nil }
        picture = image
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Lyrics.png")
        do { try data.write(to: url, options: .atomic); return url } catch { return nil }
    }
}

struct LyricCard: View {
    let track: Track
    let lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Art(image: track.art).frame(width: 54, height: 54)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title).font(.system(size: 17, weight: .bold))
                    Text(track.artist).font(.system(size: 15)).opacity(0.75)
                }.lineLimit(1)
            }
            Spacer(minLength: 16)
            // The biggest size where every line fits
            ViewThatFits(in: .vertical) {
                ForEach([30, 27, 24, 21, 18, 15] as [CGFloat], id: \.self) { words($0) }
                words(12)
            }
            Spacer(minLength: 16)
        }
        .foregroundStyle(.white)
        .padding(24)
        .frame(width: 360, height: 360, alignment: .topLeading)
        .background {
            Color(track.tint)
                .overlay {
                    if let art = track.art {
                        Image(uiImage: art).resizable().scaledToFill().blur(radius: 50, opaque: true).opacity(0.6)
                    }
                }
                .overlay { Color.black.opacity(0.3) }
                .clipped()
        }
        .environment(\.colorScheme, .dark)
        .environment(\.dynamicTypeSize, .large)
    }

    private func words(_ size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: size * 0.35) {
            ForEach(lines.indices, id: \.self) { Text(lines[$0]) }
        }
        .font(.system(size: size, weight: .heavy))
    }
}
