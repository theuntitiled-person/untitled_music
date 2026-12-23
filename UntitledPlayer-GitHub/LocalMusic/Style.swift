import SwiftUI

func timeText(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "0:00" }
    let whole = Int(seconds)
    let hours = whole / 3600
    let text = String(format: "%d:%02d", whole % 3600 / 60, whole % 60)
    return hours > 0 ? "\(hours):\(text)" : text
}

func lengthText(_ tracks: [Track]) -> String {
    let minutes = Int((tracks.reduce(0) { $0 + $1.seconds } / 60).rounded())
    let songs = "\(tracks.count) \(tracks.count == 1 ? "song" : "songs")"
    if minutes < 60 { return "\(songs), \(minutes) min" }
    return "\(songs), \(minutes / 60) hr \(minutes % 60) min"
}

// Buttons shrink slightly while pressed
struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

struct PlayingMark: View {
    let moving: Bool
    var body: some View {
        Image(systemName: "waveform").foregroundStyle(.pink)
            .symbolEffect(.variableColor.iterative, isActive: moving)
    }
}

struct Heading: View {
    let title: String
    var count: Int? = nil
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.title2.bold())
            if let count { Text("\(count)").font(.title3).foregroundStyle(.tertiary) }
        }
    }
}

struct Card: View {
    let image: UIImage?
    var video: URL? = nil
    var title: String
    var subtitle: String = ""
    var round = false

    var body: some View {
        VStack(alignment: round ? .center : .leading, spacing: 4) {
            Art(image: image, round: round)
                .overlay {
                    if let video {
                        MovingCover(url: video)
                            .clipShape(round ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 10)))
                            .allowsHitTesting(false)
                    }
                }
                .shadow(color: .black.opacity(0.45), radius: 10, y: 5)
                .padding(.bottom, 2)
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
            if !subtitle.isEmpty {
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .multilineTextAlignment(round ? .center : .leading)
    }
}

struct Summary: View {
    let tracks: [Track]
    var body: some View {
        Text(lengthText(tracks))
            .font(.footnote).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 18)
            .listRowBackground(Color.clear).listRowSeparator(.hidden)
    }
}
