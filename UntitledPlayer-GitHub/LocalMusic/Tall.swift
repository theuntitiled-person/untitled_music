import AVFoundation
import CoreImage
import UIKit

func firstFrame(_ url: URL) async -> UIImage? {
    let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
    gen.appliesPreferredTrackTransform = true
    guard let frame = try? await gen.image(at: .zero).image else { return nil }
    return UIImage(cgImage: frame)
}

func lockClips(_ t: Track) async throws -> (square: URL, tall: URL)? {
    var small = t.video
    if small == nil, let art = t.art { small = try await stillVideo(art) }
    var big = t.bigVideo
    if big == nil, let art = t.bigArt { big = try await stillVideo(art) }
    guard let first = small ?? big, let second = big ?? small else { return nil }
    let square = try await clip(first, 1, 1)
    let tall = try await clip(second, 3, 4)
    return (square, tall)
}

// Two requests can finish the same file at once; the second one just uses it
func keep(_ temp: URL, as out: URL) throws {
    do { try FileManager.default.moveItem(at: temp, to: out) }
    catch {
        try? FileManager.default.removeItem(at: temp)
        if !FileManager.default.fileExists(atPath: out.path) { throw error }
    }
}

// Center-crops a cover video to 3:4 for the full-screen Lock Screen, once, then reuses it
func clip(_ url: URL, _ rw: CGFloat, _ rh: CGFloat) async throws -> URL {
    let fm = FileManager.default
    let date = (try? fm.attributesOfItem(atPath: url.path)[.modificationDate]) as? Date
    let out = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent(
        "\(url.deletingLastPathComponent().lastPathComponent)-\(url.deletingPathExtension().lastPathComponent)-\(Int(date?.timeIntervalSince1970 ?? 0))-\(Int(rw))x\(Int(rh)).mp4")
    if fm.fileExists(atPath: out.path) { return out }

    let asset = AVURLAsset(url: url)
    guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw CocoaError(.fileReadCorruptFile) }
    let (natural, transform) = try await track.load(.naturalSize, .preferredTransform)
    let size = natural.applying(transform)
    let width = (min(abs(size.width), abs(size.height) * rw / rh) / (2 * rw)).rounded(.down) * 2 * rw
    let target = CGSize(width: width, height: width * rh / rw)

    let composition = try await AVMutableVideoComposition.videoComposition(with: asset, applyingCIFiltersWithHandler: { request in
        let image = request.sourceImage
        let x = image.extent.midX - target.width / 2, y = image.extent.midY - target.height / 2
        let cropped = image.cropped(to: CGRect(x: x, y: y, width: target.width, height: target.height))
        request.finish(with: cropped.transformed(by: CGAffineTransform(translationX: -x, y: -y)), context: nil)
    })
    composition.renderSize = target
    composition.frameDuration = CMTime(value: 1, timescale: 30)

    guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
        throw CocoaError(.fileWriteUnknown)
    }
    export.videoComposition = composition
    export.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: 29, preferredTimescale: 600))
    let temp = out.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".mp4")
    try await export.export(to: temp, as: .mp4)
    try keep(temp, as: out)
    return out
}
