import AVFoundation
import ImageIO
import UIKit

let movieTypes = ["mp4", "mov", "m4v"]
let movingTypes = movieTypes + ["gif"]

// Finds GIF and video covers, and turns GIFs into video once so they can play anywhere.
// An actor, because many songs from the same album ask at the same time.
actor Moving {
    static let shared = Moving()
    private var making: [String: Task<URL?, Never>] = [:]
    private var posters: [URL: UIImage] = [:]

    // Kept out of the caches folder, which can be emptied while the app is running
    private static let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("GIFs")

    func playable(_ url: URL) async -> URL? {
        guard url.pathExtension.lowercased() == "gif" else { return url }
        let facts = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        let place = url.path.components(separatedBy: "/Documents/").last ?? url.path
        let id = String(stableHash("\(place)|\(facts?.contentModificationDate?.timeIntervalSince1970 ?? 0)|\(facts?.fileSize ?? 0)"), radix: 16)
        let out = Moving.dir.appendingPathComponent(id + ".mp4")
        if FileManager.default.fileExists(atPath: out.path) { return out }
        if let task = making[id] { return await task.value }
        let task = Task<URL?, Never>.detached {
            try? FileManager.default.createDirectory(at: Moving.dir, withIntermediateDirectories: true)
            let temp = Moving.dir.appendingPathComponent(UUID().uuidString + ".mp4")
            do {
                try await gifToVideo(url, temp)
                try keep(temp, as: out)
                return out
            } catch {
                try? FileManager.default.removeItem(at: temp)
                return nil
            }
        }
        making[id] = task
        let made = await task.value
        making[id] = nil
        return made
    }

    func poster(_ url: URL) async -> UIImage? {
        if let done = posters[url] { return done }
        guard let made = await firstFrame(url).map(smaller) else { return nil }
        posters[url] = made
        return made
    }

    // The cover chosen in the app
    func chosen(_ key: String) async -> URL? {
        if let video = Covers.video(key) { return video }
        guard let gif = Covers.files(key).first(where: { $0.pathExtension.lowercased() == "gif" }) else { return nil }
        return await playable(gif)
    }

    // Files kept beside the songs: cover.gif, Album.cover.mp4, Song.cover.mp4, banner.mp4, Album.banner.gif and so on
    func beside(_ song: URL, album: String, kind: String) async -> URL? {
        let dir = song.deletingLastPathComponent()
        var names = [song.deletingPathExtension().lastPathComponent + "." + kind]
        if !album.isEmpty { names.append(Covers.name(album) + "." + kind) }
        // Loose in the main folder, a plain "banner" could belong to any album
        if kind == "cover" || dir.standardizedFileURL.path != docs.standardizedFileURL.path { names += [kind, kind.capitalized] }
        for name in names {
            for type in movingTypes {
                let file = dir.appendingPathComponent(name + "." + type)
                if FileManager.default.fileExists(atPath: file.path), let found = await playable(file) { return found }
            }
        }
        return nil
    }
}

// True for the cover and banner files above, so they are never listed as songs
func isCoverFile(_ url: URL) -> Bool {
    guard movingTypes.contains(url.pathExtension.lowercased()) else { return false }
    let name = url.deletingPathExtension().lastPathComponent.lowercased()
    return ["cover", "banner"].contains { name == $0 || name.hasSuffix("." + $0) }
}

extension Album {
    // The song whose cover moves: a moving banner first, then a moving square cover
    var mover: Track? { tracks.first { $0.bannerVideo != nil } ?? tracks.first { $0.video != nil } }
    var squareVideo: URL? { tracks.first { $0.video != nil }?.video }
}
