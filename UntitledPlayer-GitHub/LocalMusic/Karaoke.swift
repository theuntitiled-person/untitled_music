import AudioToolbox
import AVFoundation
import MediaToolbox
import SwiftUI

// Apple's voice separator, run on the song as it plays. Used from the audio thread,
// so everything it needs is set aside before the music starts.
final class VoiceFilter {
    // 1 is the normal song, 0 is as little voice as possible
    var vocals: Float { didSet { apply() } }
    // Where left, right, center, back left and back right are in a surround song
    var order = [0, 1, 2, 4, 5]
    var report: ((Bool) -> Void)?
    // The equalizer, so both can be on at once
    let tone = ToneFilter(Equalizer.shared.active)

    private var unit: AudioUnit?
    private let output = AudioBufferList.allocate(maximumBuffers: 2)
    private var memory: [UnsafeMutablePointer<Float>] = []
    private var most = 0
    private var clock = 0.0
    private var next: Double?

    init(vocals: Float) { self.vocals = vocals }

    deinit {
        close()
        free(output.unsafeMutablePointer)
    }

    private func apply() {
        guard let unit else { return }
        AudioUnitSetParameter(unit, kAUSoundIsolationParam_WetDryMixPercent, kAudioUnitScope_Global, 0, (vocals - 1) * 100, 0)
    }

    func open(_ format: AudioStreamBasicDescription, most frames: Int) -> Bool {
        close()
        guard format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mBitsPerChannel == 32 else { return false }
        var kind = AudioComponentDescription(componentType: kAudioUnitType_Effect,
                                             componentSubType: kAudioUnitSubType_AUSoundIsolation,
                                             componentManufacturer: kAudioUnitManufacturer_Apple,
                                             componentFlags: 0, componentFlagsMask: 0)
        var made: AudioUnit?
        guard let part = AudioComponentFindNext(nil, &kind),
              AudioComponentInstanceNew(part, &made) == noErr, let made else { return false }
        unit = made
        most = frames
        memory = (0..<4).map { _ in .allocate(capacity: frames) }

        var stereo = AudioStreamBasicDescription(
            mSampleRate: format.mSampleRate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
        var size = UInt32(frames)
        var feed = AURenderCallbackStruct(inputProc: { info, _, _, _, frames, data in
            guard let data else { return kAudio_ParamError }
            let me = Unmanaged<VoiceFilter>.fromOpaque(info).takeUnretainedValue()
            for (i, buffer) in UnsafeMutableAudioBufferListPointer(data).enumerated() where i < 2 {
                memcpy(buffer.mData, me.memory[i], Int(frames) * 4)
            }
            return noErr
        }, inputProcRefCon: Unmanaged.passUnretained(self).toOpaque())
        let bytes = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        let global = kAudioUnitScope_Global, into = kAudioUnitScope_Input, out = kAudioUnitScope_Output
        let steps = [
            AudioUnitSetProperty(made, kAudioUnitProperty_StreamFormat, into, 0, &stereo, bytes),
            AudioUnitSetProperty(made, kAudioUnitProperty_StreamFormat, out, 0, &stereo, bytes),
            AudioUnitSetProperty(made, kAudioUnitProperty_MaximumFramesPerSlice, global, 0, &size, 4),
            AudioUnitSetProperty(made, kAudioUnitProperty_SetRenderCallback, into, 0, &feed,
                                 UInt32(MemoryLayout<AURenderCallbackStruct>.size)),
            AudioUnitSetParameter(made, kAUSoundIsolationParam_SoundToIsolate, global, 0,
                                  Float(kAUSoundIsolationSoundType_HighQualityVoice), 0),
            AudioUnitInitialize(made)
        ]
        guard steps.allSatisfy({ $0 == noErr }) else { close(); return false }
        apply()
        return true
    }

    func close() {
        if let unit {
            AudioUnitUninitialize(unit)
            AudioComponentInstanceDispose(unit)
        }
        unit = nil
        memory.forEach { $0.deallocate() }
        memory = []
    }

    // Folds the song to stereo, takes the voice down, and puts it back in the left and right channels
    func run(_ buffers: UnsafeMutablePointer<AudioBufferList>, _ frames: Int, _ part: CMTimeRange) {
        guard let unit, frames > 0, frames <= most else { return }
        // After a jump, forget the old spot so none of it is heard at the new one
        if part.isValid {
            if let next, abs(part.start.seconds - next) > 0.05 { AudioUnitReset(unit, kAudioUnitScope_Global, 0) }
            next = part.end.seconds
        }
        let list = UnsafeMutableAudioBufferListPointer(buffers)
        let total = list.reduce(0) { $0 + Int($1.mNumberChannels) }
        guard total > 0 else { return }

        // Works for one buffer per channel and for interleaved audio
        func channel(_ wanted: Int) -> (UnsafeMutablePointer<Float>, Int)? {
            var first = 0
            for b in list {
                let width = Int(b.mNumberChannels)
                if wanted < first + width {
                    return b.mData.map { ($0.assumingMemoryBound(to: Float.self) + (wanted - first), width) }
                }
                first += width
            }
            return nil
        }
        let surround = total >= 6
        let sides = surround ? [order[0], order[1]] : [0, min(1, total - 1)]
        for side in 0..<2 {
            guard let (from, step) = channel(sides[side]) else { return }
            let to = memory[side]
            if surround, let (middle, m) = channel(order[2]), let (back, b) = channel(order[3 + side]) {
                for n in 0..<frames {
                    to[n] = 0.6 * (from[n * step] + 0.707 * (middle[n * m] + back[n * b]))
                }
            } else {
                for n in 0..<frames { to[n] = from[n * step] }
            }
        }
        for i in 0..<2 {
            output[i] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(frames * 4), mData: memory[2 + i])
        }
        var flags = AudioUnitRenderActionFlags()
        var time = AudioTimeStamp()
        time.mSampleTime = clock
        time.mFlags = .sampleTimeValid
        clock += Double(frames)
        guard AudioUnitRender(unit, &flags, &time, 0, UInt32(frames), output.unsafeMutablePointer) == noErr else { return }

        for c in 0..<total {
            guard let (to, step) = channel(c) else { continue }
            if let side = sides.firstIndex(of: c), let made = output[side].mData?.assumingMemoryBound(to: Float.self) {
                for n in 0..<frames { to[n * step] = min(max(made[n], -1), 1) }
            } else {
                for n in 0..<frames { to[n * step] = 0 }
            }
        }
    }
}

private func filter(of tap: MTAudioProcessingTap) -> VoiceFilter {
    Unmanaged<VoiceFilter>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
}

private func makeTap(_ filter: VoiceFilter) -> MTAudioProcessingTap? {
    var callbacks = MTAudioProcessingTapCallbacks(
        version: kMTAudioProcessingTapCallbacksVersion_0,
        clientInfo: Unmanaged.passRetained(filter).toOpaque(),
        init: { _, info, storage in storage.pointee = info },
        finalize: { tap in Unmanaged<VoiceFilter>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release() },
        prepare: { tap, most, format in
            let voice = LocalMusic.filter(of: tap)
            voice.tone.open(format.pointee)
            let ready = voice.open(format.pointee, most: Int(most))
            DispatchQueue.main.async { voice.report?(ready) }
        },
        unprepare: { tap in LocalMusic.filter(of: tap).close() },
        process: { tap, frames, _, buffers, framesOut, flagsOut in
            var part = CMTimeRange.invalid
            guard MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, &part, framesOut) == noErr else { return }
            let voice = LocalMusic.filter(of: tap)
            voice.run(buffers, framesOut.pointee, part)
            voice.tone.run(buffers, framesOut.pointee)
        })
    var tap: MTAudioProcessingTap?
    MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap)
    return tap
}

extension Player {
    func setKaraoke(_ on: Bool) {
        // Left near 100%, the button would seem to do nothing
        if on, vocals > 0.9 { vocals = 0 }
        karaoke = on
        karaokeNote = ""
        updateEffects()
    }

    func setVocals(_ level: Float) {
        vocals = level
        voice?.vocals = level
    }

    // A song can only have one of these at a time, and karaoke wins over the surround sliders
    func updateEffects() {
        guard let item = av.currentItem else { return }
        guard karaoke else {
            if voice != nil {
                voice = nil
                item.audioMix = nil
                item.allowedAudioSpatializationFormats = spatialFormats
            }
            if updateTone(item) { rearGain = nil; surroundNote = "" } else { updateSurround() }
            return
        }
        if let voice { voice.tone.set(Equalizer.shared.active); return }
        rearGain = nil
        tone = nil
        surroundNote = "Speaker levels are off while Karaoke is on."
        let filter = VoiceFilter(vocals: vocals)
        voice = filter
        filter.report = { [weak self, weak filter] ready in
            guard let self, let filter, voice === filter, !ready else { return }
            karaokeFailed()
        }
        Task { @MainActor in
            let track = try? await item.asset.loadTracks(withMediaType: .audio).first
            let format = try? await track?.load(.formatDescriptions).first
            guard voice === filter else { return }
            guard let track, let tap = makeTap(filter) else { return karaokeFailed() }
            if let format, let tag = CMAudioFormatDescriptionGetChannelLayout(format, sizeOut: nil)?.pointee.mChannelLayoutTag {
                switch tag {
                // L R Ls Rs C LFE
                case kAudioChannelLayoutTag_MPEG_5_1_B: filter.order = [0, 1, 4, 2, 3]
                // L C R Ls Rs LFE
                case kAudioChannelLayoutTag_MPEG_5_1_C, ac3_3_2_1: filter.order = [0, 2, 1, 3, 4]
                // C L R Ls Rs LFE
                case kAudioChannelLayoutTag_MPEG_5_1_D: filter.order = [1, 2, 0, 3, 4]
                // L R C LFE Ls Rs
                default: break
                }
            }
            let input = AVMutableAudioMixInputParameters(track: track)
            input.audioTapProcessor = tap
            let mix = AVMutableAudioMix()
            mix.inputParameters = [input]
            // The result is plain stereo, so iOS shouldn't spread it around the room
            item.allowedAudioSpatializationFormats = []
            item.audioMix = mix
        }
    }

    private func karaokeFailed() {
        setKaraoke(false)
        karaokeNote = "Karaoke doesn't work with this song"
    }
}

struct VocalsBar: View {
    @EnvironmentObject var player: Player

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "music.mic")
            Slider(value: Binding(get: { Double(player.vocals) }, set: { player.setVocals(Float($0)) }), in: 0...1) {
                Text("Vocals")
            }.tint(.pink)
            Text(player.vocals < 0.01 ? "Off" : "\(Int((player.vocals * 100).rounded()))%")
                .monospacedDigit().frame(width: 40, alignment: .trailing)
        }.font(.footnote).opacity(0.9)
    }
}
