import AVFoundation
import Combine
import SwiftUI

extension Player {
    // Automatic lets iOS spread any song around you, "only" leaves stereo songs alone, and "off" plays everything as stereo
    var spatialFormats: AVAudioSpatializationFormats {
        switch atmosMode {
        case "only": return .multichannel
        case "off": return []
        default: return .monoStereoAndMultichannel
        }
    }
}

// Shown in Settings once Advanced options is on
struct AtmosPage: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var library: Library
    @State private var playing = ""
    @State private var output = ""
    @State private var spatial = false

    var body: some View {
        Form {
            Section {
                Picker("Dolby Atmos", selection: $player.atmosMode) {
                    Text("Automatic").tag("auto")
                    Text("Atmos songs only").tag("only")
                    Text("Off").tag("off")
                }
            } footer: { Text(about) }
            Section("Right now") {
                LabeledContent("Song", value: songKind)
                LabeledContent("Playing as", value: playing)
                LabeledContent("Playing on", value: output)
                LabeledContent("Spatial Audio", value: spatial ? "Available" : "Not available")
                LabeledContent("Atmos songs in library", value: "\(library.tracks.count { $0.badge == "Dolby Atmos" })")
            }
            SurroundRows()
        }
        .navigationTitle("Dolby Atmos").navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: read)
        .onChange(of: player.isPlaying) { read() }
        .onChange(of: player.current?.id) { read() }
        .onReceive(changes(AVAudioSession.renderingModeChangeNotification)) { _ in read() }
        .onReceive(changes(AVAudioSession.routeChangeNotification)) { _ in read() }
        .onReceive(changes(AVAudioSession.spatialPlaybackCapabilitiesChangedNotification)) { _ in read() }
    }

    private var about: String {
        switch player.atmosMode {
        case "only": return "Atmos songs play around you. Stereo songs stay stereo."
        case "off": return "Atmos songs play as stereo on your iPhone and headphones."
        default: return "Atmos plays whenever your speakers or headphones can. With Spatial Audio on, stereo songs can surround you too."
        }
    }

    private var songKind: String {
        guard let song = player.current else { return "Nothing playing" }
        return song.badge.isEmpty ? "Stereo" : song.badge
    }

    private func changes(_ name: Notification.Name) -> some Publisher<Notification, Never> {
        NotificationCenter.default.publisher(for: name).receive(on: DispatchQueue.main)
    }

    private func read() {
        let session = AVAudioSession.sharedInstance()
        let port = session.currentRoute.outputs.first
        output = port.map { $0.portType == .builtInSpeaker ? "iPhone speakers" : $0.portName } ?? "Unknown"
        spatial = port?.isSpatialAudioEnabled ?? false
        if !player.isPlaying { playing = "Not playing"; return }
        switch session.renderingMode {
        case .monoStereo: playing = "Stereo"
        case .surround: playing = "Surround"
        case .spatialAudio: playing = "Spatial Audio"
        case .dolbyAudio: playing = "Dolby Audio"
        case .dolbyAtmos: playing = "Dolby Atmos"
        default: playing = "iPhone doesn't say"
        }
    }
}
