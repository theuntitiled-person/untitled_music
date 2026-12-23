import AVFoundation
import MediaToolbox
import SwiftUI

// Five tone controls, worked out on the song as it plays. The audio thread only ever
// reads plain numbers set aside here, and eases toward them so moving a slider doesn't click.
final class ToneFilter {
    static let bands: [Double] = [60, 230, 910, 3600, 14000]
    private static let count = bands.count, most = 8
    private let wanted = UnsafeMutablePointer<Float>.allocate(capacity: count)
    private let now = UnsafeMutablePointer<Float>.allocate(capacity: count)
    // b0 b1 b2 a1 a2 for each band
    private let math = UnsafeMutablePointer<Float>.allocate(capacity: count * 5)
    // Two remembered values for each band of each channel
    private let past = UnsafeMutablePointer<Float>.allocate(capacity: count * 2 * most)
    private var rate = 44100.0
    private var level: Float = 1
    private var usable = false

    init(_ gains: [Double]) {
        now.initialize(repeating: 0, count: Self.count)
        wanted.initialize(repeating: 0, count: Self.count)
        math.initialize(repeating: 0, count: Self.count * 5)
        past.initialize(repeating: 0, count: Self.count * 2 * Self.most)
        set(gains)
    }

    deinit { now.deallocate(); wanted.deallocate(); math.deallocate(); past.deallocate() }

    func set(_ gains: [Double]) {
        for i in 0..<Self.count { wanted[i] = gains.indices.contains(i) ? Float(gains[i]) : 0 }
    }

    func open(_ format: AudioStreamBasicDescription) {
        usable = format.mFormatFlags & kAudioFormatFlagIsFloat != 0 && format.mBitsPerChannel == 32 && format.mSampleRate > 0
        rate = format.mSampleRate
        for i in 0..<Self.count { now[i] = wanted[i] }
        past.update(repeating: 0, count: Self.count * 2 * Self.most)
        work()
    }

    // Standard shelf and bell filters
    private func work() {
        var top: Float = 0
        for i in 0..<Self.count {
            top = max(top, now[i])
            let a = pow(10, Double(now[i]) / 40)
            let w = 2 * Double.pi * min(Self.bands[i], rate * 0.45) / rate
            let c = cos(w), s = sin(w)
            var b0, b1, b2, a0, a1, a2: Double
            if i == 0 || i == Self.count - 1 {
                let k = 2 * a.squareRoot() * s / 2 * 2.0.squareRoot()
                // The top shelf is the bottom one with its middle terms turned around
                let d: Double = i == 0 ? 1 : -1
                b0 = a * ((a + 1) - d * (a - 1) * c + k)
                b1 = d * 2 * a * ((a - 1) - d * (a + 1) * c)
                b2 = a * ((a + 1) - d * (a - 1) * c - k)
                a0 = (a + 1) + d * (a - 1) * c + k
                a1 = -d * 2 * ((a - 1) + d * (a + 1) * c)
                a2 = (a + 1) + d * (a - 1) * c - k
            } else {
                let k = s / 2
                b0 = 1 + k * a; b1 = -2 * c; b2 = 1 - k * a
                a0 = 1 + k / a; a1 = -2 * c; a2 = 1 - k / a
            }
            let m = math + i * 5
            m[0] = Float(b0 / a0); m[1] = Float(b1 / a0); m[2] = Float(b2 / a0)
            m[3] = Float(a1 / a0); m[4] = Float(a2 / a0)
        }
        // Boosted songs start a little quieter, so loud parts have room
        level = pow(10, -top * 0.4 / 20)
    }

    func run(_ buffers: UnsafeMutablePointer<AudioBufferList>, _ frames: Int) {
        guard usable, frames > 0 else { return }
        var moved = false
        for i in 0..<Self.count where now[i] != wanted[i] {
            let gap = wanted[i] - now[i]
            now[i] = abs(gap) < 0.05 ? wanted[i] : now[i] + gap * 0.3
            moved = true
        }
        if moved { work() }
        if level == 1, (0..<Self.count).allSatisfy({ now[$0] == 0 }) { return }

        var channel = 0
        // Works for one buffer per channel and for interleaved audio
        for buffer in UnsafeMutableAudioBufferListPointer(buffers) {
            let width = Int(buffer.mNumberChannels)
            defer { channel += width }
            guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            for c in 0..<width where channel + c < Self.most {
                let old = past + (channel + c) * Self.count * 2
                for n in 0..<frames {
                    var x = data[n * width + c] * level
                    for i in 0..<Self.count {
                        let m = math + i * 5, z = old + i * 2
                        let y = m[0] * x + z[0]
                        z[0] = m[1] * x - m[3] * y + z[1]
                        z[1] = m[2] * x - m[4] * y
                        x = y
                    }
                    // Peaks bend instead of cracking
                    let size = abs(x)
                    if size > 0.9 { x = (x < 0 ? -1 : 1) * (0.9 + 0.1 * tanhf((size - 0.9) * 10)) }
                    data[n * width + c] = x
                }
            }
        }
    }
}

private func filter(of tap: MTAudioProcessingTap) -> ToneFilter {
    Unmanaged<ToneFilter>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
}

private func makeTap(_ tone: ToneFilter) -> MTAudioProcessingTap? {
    var callbacks = MTAudioProcessingTapCallbacks(
        version: kMTAudioProcessingTapCallbacksVersion_0,
        clientInfo: Unmanaged.passRetained(tone).toOpaque(),
        init: { _, info, storage in storage.pointee = info },
        finalize: { tap in Unmanaged<ToneFilter>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release() },
        prepare: { tap, _, format in filter(of: tap).open(format.pointee) },
        unprepare: nil,
        process: { tap, frames, _, buffers, framesOut, flagsOut in
            guard MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, nil, framesOut) == noErr else { return }
            filter(of: tap).run(buffers, framesOut.pointee)
        })
    var tap: MTAudioProcessingTap?
    MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap)
    return tap
}

final class Equalizer: ObservableObject {
    static let shared = Equalizer()
    static let presets: [(name: String, gains: [Double])] = [
        ("Flat", [0, 0, 0, 0, 0]), ("Bass Boost", [7, 4, 0, 0, 0]), ("Bass Cut", [-7, -4, 0, 0, 0]),
        ("Treble Boost", [0, 0, 0, 3, 6]), ("Vocals", [-3, -1, 3, 4, 0]), ("Hip-Hop", [6, 3, -1, 1, 3]),
        ("Rock", [5, 2, -1, 2, 4]), ("Pop", [-1, 2, 4, 2, -1]), ("Late Night", [-4, 1, 3, 2, -2])
    ]

    @Published var on = UserDefaults.standard.bool(forKey: "eqOn") {
        didSet { UserDefaults.standard.set(on, forKey: "eqOn"); Player.shared.updateEffects() }
    }
    @Published var gains = UserDefaults.standard.array(forKey: "eqGains") as? [Double] ?? [0, 0, 0, 0, 0] {
        didSet { UserDefaults.standard.set(gains, forKey: "eqGains"); Player.shared.updateEffects() }
    }

    var active: [Double] { on ? gains : [0, 0, 0, 0, 0] }
    var name: String { Self.presets.first { $0.gains == gains }?.name ?? "Custom" }
}

extension Player {
    // True when the equalizer has the song. Atmos is left alone, since touching it turns it into plain surround.
    func updateTone(_ item: AVPlayerItem) -> Bool {
        let eq = Equalizer.shared
        guard eq.on, current?.badge != "Dolby Atmos" else {
            if tone != nil { tone = nil; item.audioMix = nil }
            return false
        }
        if let tone { tone.set(eq.active); return true }
        let made = ToneFilter(eq.active)
        tone = made
        Task { @MainActor in
            guard let track = try? await item.asset.loadTracks(withMediaType: .audio).first,
                  tone === made, let tap = makeTap(made) else { return }
            let input = AVMutableAudioMixInputParameters(track: track)
            input.audioTapProcessor = tap
            let mix = AVMutableAudioMix()
            mix.inputParameters = [input]
            item.audioMix = mix
        }
        return true
    }
}

struct EqualizerPage: View {
    @EnvironmentObject var player: Player
    @ObservedObject private var eq = Equalizer.shared
    private let names = ["60", "230", "910", "3.6K", "14K"]

    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                Toggle("Equalizer", isOn: $eq.on).font(.headline).tint(.pink)
                    .padding(16).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
                VStack(spacing: 26) {
                    HStack(spacing: 0) {
                        ForEach(names.indices, id: \.self) { i in
                            Fader(name: names[i], value: Binding(get: { eq.gains[i] }, set: { eq.gains[i] = $0 }))
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.vertical, 18)
                    .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], spacing: 10) {
                        ForEach(Equalizer.presets, id: \.name) { p in
                            let picked = eq.name == p.name
                            Button { withAnimation(.spring(duration: 0.35)) { eq.gains = p.gains } } label: {
                                Text(p.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                    .frame(maxWidth: .infinity).frame(height: 42)
                                    .foregroundStyle(.white)
                                    .background(picked ? Color.pink : Color.white.opacity(0.09), in: Capsule())
                            }
                            .buttonStyle(Press())
                            .accessibilityAddTraits(picked ? .isSelected : [])
                        }
                    }
                }
                .opacity(eq.on ? 1 : 0.4).disabled(!eq.on)
                Text(player.current?.badge == "Dolby Atmos"
                     ? "This song is Dolby Atmos, so it plays without the equalizer."
                     : "Dolby Atmos songs always play without the equalizer.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(20)
        }
        .navigationTitle("Equalizer").navigationBarTitleDisplayMode(.inline)
    }
}

private struct Fader: View {
    let name: String
    @Binding var value: Double
    private let tall: CGFloat = 190

    var body: some View {
        let part = (value + 12) / 24
        VStack(spacing: 10) {
            Text(value == 0 ? "0" : String(format: "%+.0f", value)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            ZStack(alignment: .bottom) {
                Capsule().fill(.white.opacity(0.14)).frame(width: 6)
                Capsule().fill(.pink).frame(width: 6, height: tall * part)
                Circle().fill(.white).frame(width: 26, height: 26).shadow(radius: 4, y: 2)
                    .offset(y: 13 - tall * part)
            }
            .frame(width: 50, height: tall)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { move in
                let v = (min(max(1 - Double(move.location.y / tall), 0), 1) * 24 - 12).rounded()
                if v != value { value = v }
            })
            Text(name).font(.caption.weight(.medium))
        }
        .accessibilityElement()
        .accessibilityLabel("\(name) hertz")
        .accessibilityValue("\(Int(value)) decibels")
        .accessibilityAdjustableAction { value = min(max(value + ($0 == .increment ? 1 : -1), -12), 12) }
    }
}
