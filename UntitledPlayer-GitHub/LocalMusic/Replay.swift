import SwiftUI

// A stretch of time Replay can show. Months are kept as "2026-12", so a year is their first four characters.
enum Period: Hashable {
    case month(String), year(String), all

    static func key(_ date: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }

    var title: String {
        switch self {
        case .month(let key): return Period.monthName(key) + " " + key.prefix(4)
        case .year(let key): return key
        case .all: return "All Time"
        }
    }

    static func monthName(_ key: String) -> String {
        let names = DateFormatter().standaloneMonthSymbols ?? []
        let i = (Int(key.suffix(2)) ?? 0) - 1
        return names.indices.contains(i) ? names[i] : key
    }
}

extension Play {
    func count(in period: Period) -> Int {
        switch period {
        case .all: return count
        case .month(let key): return months?[key] ?? 0
        case .year(let key): return (months ?? [:]).reduce(0) { $0 + ($1.key.hasPrefix(key) ? $1.value : 0) }
        }
    }

    // Plays from before months were saved only have a last date, so that one play is all that can be placed
    var dated: Play {
        guard months == nil, count > 0, last > .distantPast else { return self }
        var p = self
        p.months = [Period.key(last): 1]
        return p
    }
}

extension History {
    func count(_ t: Track, in period: Period) -> Int { plays[t.key]?.count(in: period) ?? 0 }

    func total(_ tracks: [Track], in period: Period) -> Int { tracks.reduce(0) { $0 + count($1, in: period) } }

    func most(_ tracks: [Track], in period: Period, limit: Int) -> [Track] {
        tracks.map { (track: $0, plays: count($0, in: period)) }
            .filter { $0.plays > 0 }
            .sorted { $0.plays == $1.plays ? last($0.track) > last($1.track) : $0.plays > $1.plays }
            .prefix(limit).map(\.track)
    }

    // Newest first, always including this month
    func months(_ tracks: [Track]) -> [String] {
        var found: Set<String> = [Period.key(Date())]
        for t in tracks { found.formUnion((plays[t.key]?.months ?? [:]).keys) }
        return found.sorted(by: >)
    }
}

struct ReplayPage: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var history: History
    @State private var span = 0
    @State private var month = Period.key(Date())
    @State private var year = String(Period.key(Date()).prefix(4))
    @State private var saved = false

    struct Rank: Identifiable {
        let id: String
        let plays: Int
        let art: UIImage?
    }

    var period: Period { span == 0 ? .month(month) : span == 1 ? .year(year) : .all }

    func rank(_ path: KeyPath<Track, String>, _ period: Period) -> [Rank] {
        Dictionary(grouping: library.tracks, by: { $0[keyPath: path] })
            .map { name, songs in
                Rank(id: name, plays: history.total(songs, in: period),
                     art: songs.max { history.count($0, in: period) < history.count($1, in: period) }?.art)
            }
            .filter { $0.plays > 0 && !$0.id.isEmpty }
            .sorted { $0.plays == $1.plays ? $0.id < $1.id : $0.plays > $1.plays }
            .prefix(5).map { $0 }
    }

    var body: some View {
        let period = self.period
        let months = history.months(library.tracks)
        let years = Array(Set(months.map { String($0.prefix(4)) })).sorted(by: >)
        let top = history.most(library.tracks, in: period, limit: 25)
        let minutes = Int(library.tracks.reduce(0.0) { $0 + Double(history.count($1, in: period)) * $1.seconds } / 60)
        let plays = history.total(library.tracks, in: period)
        List {
            VStack(spacing: 16) {
                Picker("Time", selection: $span) {
                    Text("Month").tag(0)
                    Text("Year").tag(1)
                    Text("All Time").tag(2)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                if span == 0 { chooser(months, $month) { Period.month($0).title } }
                if span == 1 { chooser(years, $year) { $0 } }
                HStack {
                    stat("\(plays)", plays == 1 ? "play" : "plays")
                    stat("~\(minutes.formatted())", minutes == 1 ? "minute" : "minutes")
                    stat("\(library.tracks.filter { history.count($0, in: period) > 0 }.count)", "songs heard")
                }
            }
            .padding(.vertical, 14).plainRow()
            if top.isEmpty {
                ContentUnavailableView("Nothing played yet", systemImage: "chart.bar.xaxis",
                                       description: Text("Songs you play in \(period.title) show up here."))
                    .plainRow()
            } else {
                PlayButtons(tracks: top, tint: top.first?.tint ?? .darkGray, icon: "text.badge.plus") {
                    library.newPlaylist(top, name: "My Replay, \(period.title)")
                    saved = true
                }
            }
            section("Top artists", rank(\.filedUnder, period), round: true) { .artist($0) }
            section("Top albums", rank(\.album, period)) { .album($0) }
            if !top.isEmpty {
                Section("Top songs") {
                    ForEach(Array(top.enumerated()), id: \.element.id) { i, t in
                        TrackRow(track: t, number: i + 1) { player.play(top, at: i, shuffling: false) }
                    }
                }
            }
            if span == 1 {
                breakdown("Month by month", months.filter { $0.hasPrefix(year) }, name: Period.monthName,
                          plays: { history.total(library.tracks, in: .month($0)) }) { month = $0; span = 0 }
            }
            if span == 2 {
                breakdown("Year by year", years, name: { $0 },
                          plays: { history.total(library.tracks, in: .year($0)) }) { year = $0; span = 1 }
            }
            if span != 2 {
                Text("Plays from before this update only count in All Time, apart from each song's latest play.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.vertical, 10).plainRow()
            }
        }
        .page(top.first?.tint ?? .darkGray)
        .navigationTitle("Your Replay").navigationBarTitleDisplayMode(.inline)
        .alert("Saved as a playlist", isPresented: $saved) { Button("OK") {} } message: { Text("It's in your Library.") }
    }

    // Arrows step through time; tapping the name lists everything
    func chooser(_ keys: [String], _ pick: Binding<String>, _ name: @escaping (String) -> String) -> some View {
        let i = keys.firstIndex(of: pick.wrappedValue) ?? 0
        return HStack {
            arrow("chevron.left", "Earlier", i + 1 < keys.count) { pick.wrappedValue = keys[i + 1] }
            Spacer()
            Menu {
                Picker("Time", selection: pick) { ForEach(keys, id: \.self) { Text(name($0)).tag($0) } }
            } label: {
                Text(name(pick.wrappedValue)).font(.title2.bold()).foregroundStyle(.white)
            }
            Spacer()
            arrow("chevron.right", "Later", i > 0) { pick.wrappedValue = keys[i - 1] }
        }
        .buttonStyle(.borderless)
    }

    func arrow(_ icon: String, _ label: String, _ on: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            Image(systemName: icon).font(.body.bold()).foregroundStyle(.white)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .disabled(!on).opacity(on ? 1 : 0.25).accessibilityLabel(label)
    }

    func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title.weight(.heavy)).minimumScaleFactor(0.6).lineLimit(1)
            Text(label).font(.footnote).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }

    func playsText(_ n: Int) -> some View {
        Text("\(n) \(n == 1 ? "play" : "plays")").font(.subheadline).foregroundStyle(.secondary)
    }

    func breakdown(_ title: String, _ keys: [String], name: @escaping (String) -> String,
                   plays: @escaping (String) -> Int, open: @escaping (String) -> Void) -> some View {
        Section(title) {
            ForEach(keys, id: \.self) { key in
                Button { open(key) } label: {
                    HStack {
                        Text(name(key)).foregroundStyle(.white)
                        Spacer()
                        playsText(plays(key))
                        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
                    }.contentShape(Rectangle())
                }.listRowBackground(Color.clear)
            }
        }
    }

    @ViewBuilder func section(_ title: String, _ ranks: [Rank], round: Bool = false, _ place: @escaping (String) -> Place) -> some View {
        if !ranks.isEmpty {
            Section(title) {
                ForEach(ranks) { r in
                    NavigationLink(value: place(r.id)) {
                        HStack(spacing: 12) {
                            Art(image: r.art, round: round).frame(width: 48)
                            Text(r.id).lineLimit(1)
                            Spacer()
                            playsText(r.plays)
                        }
                    }.listRowBackground(Color.clear)
                }
            }
        }
    }
}
