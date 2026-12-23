import AVFoundation
import CryptoKit
import ImageIO
import UIKit

// Turns a GIF into a looping-friendly MP4 so it works everywhere video covers do
func gifToVideo(_ src: URL, _ out: URL) async throws {
    guard let source = CGImageSourceCreateWithURL(src as CFURL, nil) else { throw CocoaError(.fileReadCorruptFile) }
    try await writeVideo(out, count: CGImageSourceGetCount(source)) { i in
        guard let frame = CGImageSourceCreateImageAtIndex(source, i, nil) else { return nil }
        let info = CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [CFString: Any]
        let gif = info?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        let delay = gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double ?? 0.1
        return (frame, delay < 0.02 ? 0.1 : delay)
    }
}

// The full-screen Lock Screen only takes video, so a photo becomes a 2 second still clip
func stillVideo(_ art: UIImage) async throws -> URL {
    let w = art.size.width * art.scale, h = art.size.height * art.scale
    let scale = min(1, 1440 / max(w, h))
    let size = CGSize(width: (w * scale / 2).rounded(.down) * 2, height: (h * scale / 2).rounded(.down) * 2)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    let flat = UIGraphicsImageRenderer(size: size, format: format).image { _ in art.draw(in: CGRect(origin: .zero, size: size)) }
    guard let data = flat.jpegData(compressionQuality: 0.9), let image = flat.cgImage else { throw CocoaError(.fileReadCorruptFile) }
    let hash = SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
    let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    let out = caches.appendingPathComponent("still-\(hash).mp4")
    if FileManager.default.fileExists(atPath: out.path) { return out }
    let temp = caches.appendingPathComponent(UUID().uuidString + ".mp4")
    try await writeVideo(temp, count: 4) { _ in (image, 0.5) }
    try keep(temp, as: out)
    return out
}

func writeVideo(_ out: URL, count: Int, frame: (Int) -> (CGImage, Double)?) async throws {
    guard let first = frame(0)?.0 else { throw CocoaError(.fileReadCorruptFile) }
    let width = first.width / 2 * 2, height = first.height / 2 * 2
    let writer = try AVAssetWriter(outputURL: out, fileType: .mp4)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height])
    writer.add(input)
    guard writer.startWriting() else { throw CocoaError(.fileWriteUnknown) }
    writer.startSession(atSourceTime: .zero)
    var time = 0.0
    for i in 0..<count {
        guard let (picture, delay) = frame(i), let pool = adaptor.pixelBufferPool else { continue }
        var made: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
        guard let buffer = made else { continue }
        CVPixelBufferLockBaseAddress(buffer, [])
        let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        // See-through GIFs would otherwise show leftovers from earlier frames
        context?.setFillColor(CGColor(gray: 0, alpha: 1))
        context?.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context?.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        CVPixelBufferUnlockBaseAddress(buffer, [])
        while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(10)) }
        adaptor.append(buffer, withPresentationTime: CMTime(seconds: time, preferredTimescale: 600))
        time += delay
    }
    input.markAsFinished()
    writer.endSession(atSourceTime: CMTime(seconds: time, preferredTimescale: 600))
    await writer.finishWriting()
    if writer.status != .completed { throw CocoaError(.fileWriteUnknown) }
}
