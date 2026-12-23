import AVFoundation
import MediaToolbox
import SwiftUI

// Shared with the audio thread, which only reads plain numbers set aside here
final class RearGain {
    static let most = 16
    let levels = UnsafeMutablePointer<Float>.allocate(capacity: most)
    var usable = false
    // Where front left, front right, center, back left, back right and bass sit in the song
    var order = [0, 1, 2, 4, 5, 3]
    // The same, before any back channels you picked yourself
    var original = [0, 1, 2, 4, 5, 3]
    var report: ((Int) -> Void)?

    init() { levels.initialize(repeating: 1, count: Self.most) }
    deinit { levels.deallocate() }

    func set(_ volumes: [Float]) {
        for (place, volume) in zip(order, volumes) where place < Self.most { levels[place] = volume }
    }

    // Works for one buffer per channel and for interleaved audio
    func run(_ buffers: UnsafeMutablePointer<AudioBufferList>) {
        var first = 0
        for buffer in UnsafeMutableAudioBufferListPointer(buffers) {
            let width = Int(buffer.mNumberChannels)
            defer { first += width }
            guard let data = buffer.mData else { continue }
            let samples = data.assumingMemoryBound(to: Float.self)
            let count = Int(buffer.mDataByteSize) / 4
            for c in 0..<width where first + c < Self.most {
                let volume = levels[first + c]
                if volume == 1 { continue }
                for n in stride(from: c, to: count, by: width) { samples[n] = min(max(samples[n] * volume, -1), 1) }
            }
        }
    }
}

private func state(of tap: MTAudioProcessingTap) -> RearGain {
    Unmanaged<RearGain>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
}

private func makeTap(_ gain: RearGain) -> MTAudioProcessingTap? {
    var callbacks = MTAudioProcessingTapCallbacks(
        version: kMTAudioProcessingTapCallbacksVersion_0,
        clientInfo: Unmanaged.passRetained(gain).toOpaque(),
        init: { _, info, storage in storage.pointee = info },
        finalize: { tap in Unmanaged<RearGain>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release() },
        prepare: { tap, _, format in
            let gain = state(of: tap)
            let channels = Int(format.pointee.mChannelsPerFrame)
            gain.usable = channels >= 6 && format.pointee.mFormatFlags & kAudioFormatFlagIsFloat != 0
            DispatchQueue.main.async { gain.report?(channels) }
        },
        unprepare: nil,
        process: { tap, frames, _, buffers, framesOut, flagsOut in
            guard MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, nil, framesOut) == noErr else { return }
            let gain = state(of: tap)
            guard gain.usable else { return }
            gain.run(buffers)
        })
    var tap: MTAudioProcessingTap?
    MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap)
    return tap
}

// Dolby's own 5.1 order, which Swift doesn't name for us
let ac3_3_2_1 = AudioChannelLayoutTag((154 << 16) | 6)

extension Player {
    // Front left, front right, center, back left, back right, bass
    private var volumes: [Float] { [frontLevel, frontLevel, centerLevel, rearLeft, rearRight, bassLevel] }

    // Anything this close to 100% counts as untouched, but the slider keeps the
    // value you set, so it never jumps back under your finger
    var surroundOn: Bool { volumes.contains { abs($0 - 1) > 0.02 } }

    func setLevel(_ path: ReferenceWritableKeyPath<Player, Float>, _ value: Float) {
        self[keyPath: path] = value
        rearGain?.set(volumes)
        updateEffects()
    }

    func resetLevels() {
        frontLevel = 1; centerLevel = 1; bassLevel = 1; rearLeft = 1; rearRight = 1
        updateEffects()
    }

    func setRearStart(_ channel: Int) {
        rearStart = channel
        guard let gain = rearGain else { return }
        gain.set([1, 1, 1, 1, 1, 1])
        gain.order = gain.original
        gain.order[3] = channel
        gain.order[4] = channel + 1
        for other in [0, 1, 2, 5] where gain.order[other] == channel || gain.order[other] == channel + 1 { gain.order[other] = RearGain.most }
        gain.set(volumes)
    }

    // At 100% nothing is attached, so iOS plays Atmos as usual
    func updateSurround() {
        guard let item = av.currentItem else { return }
        if !surroundOn || current?.badge != "Dolby Atmos" {
            item.audioMix = nil
            rearGain = nil
            surroundNote = ""
            return
        }
        if rearGain != nil { return }
        let gain = RearGain()
        rearGain = gain
        surroundNote = "Waiting for iOS. If this stays, this song isn't supported."
        gain.report = { [weak self, weak item, weak gain] channels in
            guard let self, let gain, self.rearGain === gain else { return }
            surroundChannels = channels
            if gain.usable {
                surroundNote = "Your speaker levels are on. This song plays as surround instead of full Atmos until you go back to normal."
            } else {
                item?.audioMix = nil
                surroundNote = "iOS gave the app \(channels) channels for this song, so its speaker levels can't be changed."
            }
        }
        Task { @MainActor in
            guard let track = try? await item.asset.loadTracks(withMediaType: .audio).first,
                  let format = try? await track.load(.formatDescriptions).first,
                  rearGain === gain else { return }
            switch CMAudioFormatDescriptionGetChannelLayout(format, sizeOut: nil)?.pointee.mChannelLayoutTag {
            // L R Ls Rs C LFE
            case kAudioChannelLayoutTag_MPEG_5_1_B: gain.order = [0, 1, 4, 2, 3, 5]
            // L C R Ls Rs LFE, which is how Dolby orders its own channels
            case kAudioChannelLayoutTag_MPEG_5_1_C, ac3_3_2_1: gain.order = [0, 2, 1, 3, 4, 5]
            // C L R Ls Rs LFE
            case kAudioChannelLayoutTag_MPEG_5_1_D: gain.order = [1, 2, 0, 3, 4, 5]
            // L R C LFE Ls Rs
            default: gain.order = [0, 1, 2, 4, 5, 3]
            }
            gain.original = gain.order
            if pickedRear { setRearStart(rearStart) } else { rearStart = gain.order[3]; gain.set(volumes) }
            guard let tap = makeTap(gain) else {
                surroundNote = "iOS wouldn't let the app process this song."
                return
            }
            let input = AVMutableAudioMixInputParameters(track: track)
            input.audioTapProcessor = tap
            let mix = AVMutableAudioMix()
            mix.inputParameters = [input]
            item.audioMix = mix
        }
    }
}

struct SurroundControl: View {
    var body: some View {
        NavigationStack {
            Form { SurroundRows() }
                .navigationTitle("Speaker levels")
                .navigationBarTitleDisplayMode(.inline)
        }
    }
}

struct SurroundRows: View {
    @EnvironmentObject var player: Player

    var starts: [Int] {
        let count = max(player.surroundChannels, 6)
        return Array(2..<(count - 1))
    }

    var body: some View {
        Section {
            speaker("Front", \.frontLevel, 2)
            speaker("Center (mostly vocals)", \.centerLevel, 2)
            speaker("Bass", \.bassLevel, 2)
            speaker("Back left", \.rearLeft, 5)
            speaker("Back right", \.rearRight, 5)
            if player.surroundOn {
                Button("Back to normal Atmos") { player.resetLevels() }
            }
        } header: { Text("Speaker levels") } footer: {
            Text(player.surroundNote.isEmpty
                 ? "For Dolby Atmos songs. Keep everything at 100% for full Atmos. Changing a level plays the song as surround instead."
                 : player.surroundNote)
        }
        Section {
            Picker("Back channels", selection: Binding(
                get: { player.rearStart },
                set: { player.pickedRear = true; player.setRearStart($0) })) {
                ForEach(starts, id: \.self) { Text("\($0 + 1) & \($0 + 2)") }
            }
        } footer: { Text("Only change this if the back sliders move the wrong sounds.") }
    }

    func speaker(_ name: String, _ path: ReferenceWritableKeyPath<Player, Float>, _ top: Double) -> some View {
        let value = player[keyPath: path]
        return VStack(spacing: 2) {
            HStack {
                Text(name)
                Spacer()
                Text("\(Int((value * 100).rounded()))%").monospacedDigit().foregroundStyle(.secondary)
            }.font(.subheadline)
            Slider(value: Binding(get: { Double(value) }, set: { player.setLevel(path, Float($0)) }), in: 0...top, step: 0.05) { Text(name) }
        }
    }
}
