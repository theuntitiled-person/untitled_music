import AVFoundation
import SwiftUI

typealias Row = (label: String, value: String)

func soundQuality(_ url: URL) async -> [Row] {
    let asset = AVURLAsset(url: url)
    guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
          let (formats, rate) = try? await track.load(.formatDescriptions, .estimatedDataRate),
          let format = formats.first,
          let d = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee
    else { return [("Format", "Couldn't read this file")] }

    let codec: String
    var lossless = false
    switch d.mFormatID {
    case kAudioFormatMPEG4AAC: codec = "AAC"
    case kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2: codec = "HE-AAC"
    case kAudioFormatMPEGLayer3: codec = "MP3"
    case kAudioFormatAC3: codec = "Dolby Digital"
    case kAudioFormatEnhancedAC3: codec = "Dolby Digital Plus"
    case kAudioFormatAppleLossless: codec = "Apple Lossless (ALAC)"; lossless = true
    case kAudioFormatFLAC: codec = "FLAC"; lossless = true
    case kAudioFormatLinearPCM: codec = "Uncompressed (PCM)"; lossless = true
    default: codec = url.pathExtension.uppercased()
    }

    let quality = !lossless ? "Lossy" : d.mSampleRate > 48000 ? "Hi-Res Lossless" : "Lossless"
    var rows: [Row] = [("Quality", quality), ("Format", codec), ("Sample rate", String(format: "%g kHz", d.mSampleRate / 1000))]

    // ALAC and FLAC store the bit depth as a flag from 1 to 4
    let depth = d.mFormatID == kAudioFormatLinearPCM ? Int(d.mBitsPerChannel)
        : lossless ? [1: 16, 2: 20, 3: 24, 4: 32][Int(d.mFormatFlags)] ?? 0 : 0
    if depth > 0 { rows.append(("Bit depth", "\(depth)-bit")) }
    if rate > 0 { rows.append(("Bit rate", String(format: "%.0f kbps", rate / 1000))) }

    let channels = Int(d.mChannelsPerFrame)
    rows.append(("Channels", [1: "Mono", 2: "Stereo", 6: "5.1 surround", 8: "7.1 surround"][channels] ?? "\(channels)"))
    if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
        rows.append(("File size", ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)))
    }
    return rows
}

struct QualityInfo: View {
    let track: Track
    @State private var rows: [Row] = []

    var body: some View {
        List {
            Section("Sound quality") {
                ForEach(rows, id: \.label) { LabeledContent($0.label, value: $0.value) }
            }
        }
        .task { rows = await soundQuality(track.url) }
    }
}
