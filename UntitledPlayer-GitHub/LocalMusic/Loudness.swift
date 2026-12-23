import AVFoundation

// Measures how loud a song sounds overall, the way streaming services do (BS.1770), and remembers it
actor Loudness {
    static let shared = Loudness()
    private var known = UserDefaults.standard.dictionary(forKey: "loudness") as? [String: Double] ?? [:]

    private func name(_ url: URL, _ key: String) -> String {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return "\(key)|\(size)"
    }

    func level(_ url: URL, _ key: String) async -> Double? {
        let id = name(url, key)
        if let old = known[id] { return old }
        guard let new = await measureLoudness(url) else { return nil }
        known[id] = new
        UserDefaults.standard.set(known, forKey: "loudness")
        return new
    }

    func remembered(_ url: URL, _ key: String) -> Double? { known[name(url, key)] }
}

// Loud songs come down to this. Quiet ones stay as they are, since the player can't go above full.
func matchedVolume(_ loudness: Double) -> Float {
    Float(min(1, max(0.1, pow(10, (-16 - loudness) / 20))))
}

func measureLoudness(_ url: URL) async -> Double? {
    let asset = AVURLAsset(url: url)
    guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
          let reader = try? AVAssetReader(asset: asset) else { return nil }
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2,
        AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
        AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false
    ])
    output.alwaysCopiesSampleData = false
    guard reader.canAdd(output) else { return nil }
    reader.add(output)
    guard reader.startReading() else { return nil }

    // A treble lift, then a bass cut, for each ear
    let f: [Double] = [1.53512485958697, -2.69169618940638, 1.19839281085285, -1.69065929318241, 0.73248077421585,
                       1, -2, 1, -1.99004745483398, 0.99007225036621]
    var z = [Double](repeating: 0, count: 8)
    // Tenths of a second, joined into overlapping blocks of four
    var tenths: [Double] = []
    var sum = 0.0, count = 0
    while let buffer = output.copyNextSampleBuffer() {
        if Task.isCancelled { reader.cancelReading(); return nil }
        guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
        try? block.withContiguousStorage { raw in
            let samples = raw.bindMemory(to: Float.self)
            z.withUnsafeMutableBufferPointer { z in
                f.withUnsafeBufferPointer { f in
                    for i in 0..<samples.count {
                        let c = (i & 1) * 4
                        let x = Double(samples[i])
                        let y = f[0] * x + z[c]
                        z[c] = f[1] * x - f[3] * y + z[c + 1]
                        z[c + 1] = f[2] * x - f[4] * y
                        let w = f[5] * y + z[c + 2]
                        z[c + 2] = f[6] * y - f[8] * w + z[c + 3]
                        z[c + 3] = f[7] * y - f[9] * w
                        sum += w * w
                        count += 1
                        if count == 9600 { tenths.append(sum / 4800); sum = 0; count = 0 }
                    }
                }
            }
        }
    }
    guard reader.status == .completed, tenths.count >= 4 else { return nil }
    let blocks = (0...(tenths.count - 4)).map { (tenths[$0] + tenths[$0 + 1] + tenths[$0 + 2] + tenths[$0 + 3]) / 4 }
    let loudness = { (power: Double) in -0.691 + 10 * log10(max(power, 1e-12)) }
    let mean = { (list: [Double]) in list.reduce(0, +) / Double(list.count) }
    // Silence and very quiet parts don't count
    let heard = blocks.filter { loudness($0) > -70 }
    guard !heard.isEmpty else { return nil }
    let floor = loudness(mean(heard)) - 10
    let main = heard.filter { loudness($0) > floor }
    return main.isEmpty ? nil : loudness(mean(main))
}
