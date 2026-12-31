import ActivityKit
import SwiftUI
import WidgetKit

@main
struct UNRWidgets: WidgetBundle {
    var body: some Widget {
        LyricWidget()
        PickWidget()
        EraWidget()
        WordsWidget()
        LyricLive()
    }
}

struct Entry: TimelineEntry {
    let date: Date
    let state: NowState?
}

struct Provider: TimelineProvider {
    private static let sample = NowState(title: "UNR #rr", artist: "Yeat", playing: false, time: 1, duration: 100, lines: [.init(t: 0, s: "Il testo, a tempo"), .init(t: 5, s: "e la riga dopo")])

    func placeholder(in context: Context) -> Entry { Entry(date: Date(), state: Self.sample) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: Date(), state: Shared.load() ?? (context.isPreview ? Self.sample : nil)))
    }

    /// Le righe della canzone sono gia' tutte in programma: non serve svegliare l'app a ogni riga.
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let now = Date()
        guard var s = Shared.load() else { completion(Timeline(entries: [Entry(date: now, state: nil)], policy: .never)); return }
        var out = [Entry(date: now, state: s)]
        if s.playing {
            for l in s.lines {
                let d = s.start.addingTimeInterval(l.t)
                if d > now, d < s.end { out.append(Entry(date: d, state: s)) }
            }
            // Se l'app viene chiusa, a fine canzone il widget torna fermo.
            let end = max(s.end.addingTimeInterval(3), now.addingTimeInterval(1))
            s.playing = false
            s.time = 0
            s.lines = []
            out.append(Entry(date: end, state: s))
        }
        completion(Timeline(entries: out, policy: .never))
    }
}

struct WidgetFace: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry
    var body: some View {
        NowWidgetView(state: entry.state, date: entry.date, shape: family == .accessoryRectangular ? .lock : family == .systemMedium ? .wide : .square)
            .containerBackground(for: .widget) { LinearGradient(colors: [tinta(entry.state?.hex ?? "30D158").opacity(0.35), .black], startPoint: .topLeading, endPoint: .bottomTrailing).background(.black) }
    }
}

struct LyricWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "testo", provider: Provider()) { WidgetFace(entry: $0) }
            .configurationDisplayName("Canzone e testo")
            .description("La canzone in riproduzione con la riga del testo. Va anche in CarPlay.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

/// Solo testo, il piu' grande possibile.
struct WordsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "testone", provider: Provider()) { e in
            NowWidgetView(state: e.state, date: e.date, shape: .words)
                .containerBackground(for: .widget) { LinearGradient(colors: [tinta(e.state?.hex ?? "30D158").opacity(0.35), .black], startPoint: .topLeading, endPoint: .bottomTrailing).background(.black) }
        }
        .configurationDisplayName("Testo grande")
        .description("Solo la riga cantata, grande. Pensato per CarPlay.")
        .supportedFamilies([.systemSmall])
    }
}

struct EraEntry: TimelineEntry { let date: Date; let era: Shared.Era? }

struct EraProvider: TimelineProvider {
    func placeholder(in context: Context) -> EraEntry { EraEntry(date: Date(), era: .init(name: "LYFESTYLE", hex: "B9521A")) }
    func getSnapshot(in context: Context, completion: @escaping (EraEntry) -> Void) { completion(EraEntry(date: Date(), era: Shared.era ?? (context.isPreview ? .init(name: "LYFESTYLE", hex: "B9521A") : nil))) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<EraEntry>) -> Void) { completion(Timeline(entries: [EraEntry(date: Date(), era: Shared.era)], policy: .never)) }
}

struct PickWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "scegli", provider: EraProvider()) { _ in
            PickView().containerBackground(for: .widget) { Color.black }
        }
        .configurationDisplayName("Scegli")
        .description("Riprendi, preferiti, casuale e mai sentite, con un tocco. Va anche in CarPlay.")
        .supportedFamilies([.systemSmall])
    }
}

struct EraWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ere", provider: EraProvider()) { e in
            EraPickView(era: e.era).containerBackground(for: .widget) { LinearGradient(colors: [tinta(e.era?.hex ?? "30D158").opacity(0.7), .black], startPoint: .topLeading, endPoint: .bottomTrailing).background(.black) }
        }
        .configurationDisplayName("Ere")
        .description("Scorri le ere e falle partire. Va anche in CarPlay.")
        .supportedFamilies([.systemSmall])
    }
}

struct LiveFace: View {
    @Environment(\.activityFamily) private var family
    let state: LyricActivity.ContentState
    let stale: Bool

    private var shown: LyricActivity.ContentState {
        var s = state
        if stale { s.line = ""; s.next = ""; s.playing = false }
        return s
    }
    var body: some View { if family == .small { SmallLyrics(s: shown) } else { LockLyrics(s: shown) } }
}

struct LyricLive: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LyricActivity.self) { c in
            LiveFace(state: c.state, stale: c.isStale)
                .activityBackgroundTint(.black.opacity(0.55))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { c in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { NowCover(name: c.state.cover, mini: c.state.mini, hex: c.state.hex, side: 44) }
                DynamicIslandExpandedRegion(.center) { Text(c.state.title).font(.subheadline.weight(.semibold)).lineLimit(1) }
                DynamicIslandExpandedRegion(.trailing) { NowButtons(playing: c.state.playing, hex: c.state.hex, size: 18) }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(c.state.line.isEmpty ? "♪" : c.state.line).font(.headline).foregroundStyle(tinta(c.state.hex)).lineLimit(2)
                        if !c.state.next.isEmpty { Text(c.state.next).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                NowCover(name: c.state.cover, mini: c.state.mini, hex: c.state.hex, side: 22)
            } compactTrailing: {
                Image(systemName: c.state.playing ? "waveform" : "pause.fill").foregroundStyle(tinta(c.state.hex))
            } minimal: {
                Image(systemName: "music.note").foregroundStyle(tinta(c.state.hex))
            }
        }
        .supplementalActivityFamilies([.small])
    }
}
