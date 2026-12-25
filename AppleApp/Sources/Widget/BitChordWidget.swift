import Foundation
import SwiftUI
import WidgetKit
import AppIntents

extension View {
    func widgetLanguage() -> some View {
        let saved = MediaWidgetSnapshot.languageStore?.string(forKey: "app_language") ?? ""
        return environment(\.locale, AppLanguage.locale(saved))
            .environment(\.layoutDirection, AppLanguage.isRightToLeft(saved) ? .rightToLeft : .leftToRight)
    }
}

struct MediaWidgetEntry: TimelineEntry {
    let date: Date
    let title: String
    let artist: String
    let playing: Bool
    let canNext: Bool
    let canPrevious: Bool
    let artwork: Data?
    let hasSession: Bool
    var upcoming: [String]? = nil

    /// A new install or an empty queue still offers a link to the player.
    static let empty = MediaWidgetEntry(
        date: .now, title: "BitChord", artist: "Nothing queued",
        playing: false, canNext: false, canPrevious: false,
        artwork: nil, hasSession: false
    )
}

struct MediaWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> MediaWidgetEntry { snapshot() }

    func getSnapshot(in context: Context, completion: @escaping (MediaWidgetEntry) -> Void) {
        completion(snapshot())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MediaWidgetEntry>) -> Void) {
        // Recover if a reload was deferred or a first read raced app launch.
        completion(Timeline(entries: [snapshot()], policy: .after(Date().addingTimeInterval(900))))
    }

    private func snapshot() -> MediaWidgetEntry {
        guard let file = MediaWidgetSnapshot.file() else {
            // A signer can omit App Groups. Keep the host controls reachable.
            return MediaWidgetEntry(date: .now, title: "BitChord", artist: "Shared storage unavailable",
                                    playing: false, canNext: true, canPrevious: true,
                                    artwork: nil, hasSession: false)
        }
        guard let value = MediaWidgetSnapshot.read(file) else { return .empty }
        return MediaWidgetEntry(date: .now, title: value.title, artist: value.artist,
                                playing: value.playing, canNext: value.canNext,
                                canPrevious: value.canPrevious, artwork: value.artwork, hasSession: true, upcoming: value.upcoming)
    }
}

struct MediaWidgetView: View {
    var entry: MediaWidgetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if family == .systemSmall {
                HStack {
                    Spacer()
                    TransportKey(entry: entry, command: "toggle")
                    if entry.canNext { TransportKey(entry: entry, command: "next") }
                }
                Spacer(minLength: 0)
                WidgetTrack(entry: entry)
            } else {
                HStack(spacing: 14) {
                    artwork
                        .frame(width: family == .systemLarge ? 124 : 98, height: family == .systemLarge ? 124 : 98)
                        .clipShape(.rect(cornerRadius: 18, style: .continuous))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 10) {
                        WidgetTrack(entry: entry)
                        TransportBar(entry: entry)
                    }
                }
                if family == .systemLarge, let titles = entry.upcoming, !titles.isEmpty {
                    Divider().overlay(.white.opacity(0.24)).padding(.vertical, 5)
                    Label("Up next", systemImage: "text.line.first.and.arrowtriangle.forward")
                        .font(.subheadline.bold())
                    ForEach(titles.prefix(3).indices, id: \.self) { index in
                        HStack(spacing: 12) {
                            Text(verbatim: String(index + 1)).font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary).frame(width: 22)
                            Text(verbatim: titles[index]).font(.subheadline.weight(.medium)).lineLimit(1)
                        }
                        .frame(maxHeight: 36)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .privacySensitive()
        .containerBackground(for: .widget) {
            GeometryReader { geo in
                artwork.frame(width: geo.size.width, height: geo.size.height).clipped()
                    .blur(radius: family == .systemSmall ? 0 : 14, opaque: true)
                    .overlay(LinearGradient(
                        colors: [.black.opacity(family == .systemSmall ? 0.1 : 0.62), .black.opacity(0.93)],
                        startPoint: .top, endPoint: .bottom))
            }
        }
        .widgetURL(URL(string: "bitchord://open-player"))
    }

    @ViewBuilder
    fileprivate var artwork: some View {
        if let data = entry.artwork, let image = platformImage(data) {
            Image(platform: image)
                .resizable()
                .scaledToFill()
        } else {
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.12, green: 0.10, blue: 0.16),
                             Color(red: 0.05, green: 0.05, blue: 0.08)],
                    startPoint: .top, endPoint: .bottom
                )
                Image(systemName: "music.note")
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
    }
}

#if os(macOS)
private func platformImage(_ data: Data) -> NSImage? { NSImage(data: data) }
private extension Image {
    init(platform image: NSImage) { self.init(nsImage: image) }
}
#else
private func platformImage(_ data: Data) -> UIImage? { UIImage(data: data) }
private extension Image {
    init(platform image: UIImage) { self.init(uiImage: image) }
}
#endif

struct BitChordMediaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: MediaWidgetSnapshot.kind, provider: MediaWidgetProvider()) { entry in
            MediaWidgetView(entry: entry).widgetLanguage()
        }
        .configurationDisplayName("BitChord")
        .description("Now-playing state, transport controls, and a tap back into the player.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

private struct WidgetTrack: View {
    let entry: MediaWidgetEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: entry.title).font(.headline).lineLimit(1)
            Group {
                if entry.hasSession { Text(verbatim: entry.artist) }
                else { Text(LocalizedStringKey(entry.artist)) }
            }
            .font(.caption).lineLimit(1).opacity(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct CoverWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: MediaWidgetSnapshot.coverKind, provider: MediaWidgetProvider()) { entry in
            VStack {
                Spacer(minLength: 0)
                WidgetTrack(entry: entry).padding(.top, 26).padding(14)
                    .foregroundStyle(.white)
                    .background(LinearGradient(colors: [.clear, .black.opacity(0.92)], startPoint: .top, endPoint: .bottom))
            }
            .background {
                GeometryReader { geo in
                    MediaWidgetView(entry: entry).artwork
                        .frame(width: geo.size.width, height: geo.size.height).clipped()
                }
            }
            .privacySensitive()
            .containerBackground(.black, for: .widget)
            .widgetURL(URL(string: "bitchord://open-player"))
            .widgetLanguage()
        }
        .configurationDisplayName("Album cover")
        .description("Tap the cover to open the player.")
        .contentMarginsDisabled()
        .supportedFamilies([.systemSmall, .systemLarge])
    }
}

private struct TransportKey: View {
    let entry: MediaWidgetEntry
    let command: String

    private var symbol: String {
        switch command {
        case "next": return "forward.fill"
        case "previous": return "backward.fill"
        default: return entry.hasSession ? (entry.playing ? "pause.fill" : "play.fill") : "playpause.fill"
        }
    }

    private var label: Text {
        switch command {
        case "next": return Text("Next")
        case "previous": return Text("Previous")
        default: return entry.hasSession ? (entry.playing ? Text("Pause") : Text("Play")) : Text("Play or pause")
        }
    }

    private var enabled: Bool {
        switch command {
        case "next": return entry.canNext
        case "previous": return entry.canPrevious
        default: return entry.hasSession || entry.canNext
        }
    }

    var body: some View {
        Button(intent: WidgetTransportIntent(command: command)) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .bold))
                .frame(minWidth: 40, maxWidth: 60, minHeight: 44)
                .foregroundStyle(command == "toggle" ? Color.black : Color.white)
                .background(command == "toggle" ? Color.white : Color.black.opacity(0.48), in: Capsule())
                .contentShape(Capsule())
        }
        .accessibilityLabel(label)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.38)
    }
}

private struct TransportBar: View {
    let entry: MediaWidgetEntry

    var body: some View {
        HStack(spacing: 3) {
            TransportKey(entry: entry, command: "previous")
            TransportKey(entry: entry, command: "toggle")
            TransportKey(entry: entry, command: "next")
        }
        .buttonStyle(.plain)
    }
}

private struct TransportPanel: View {
    let entry: MediaWidgetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        HStack(spacing: 12) {
            if family == .systemMedium {
                MediaWidgetView(entry: entry).artwork.frame(width: 86, height: 86)
                    .clipShape(Circle()).overlay(Circle().stroke(.white.opacity(0.22)))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 12) {
                WidgetTrack(entry: entry)
                TransportBar(entry: entry)
            }
        }
        .foregroundStyle(.white)
        .privacySensitive()
        .containerBackground(for: .widget) {
            LinearGradient(colors: [Color(red: 0.36, green: 0.08, blue: 0.17), .black],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .widgetURL(URL(string: "bitchord://open-player"))
    }
}

private struct ControlsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: MediaWidgetSnapshot.controlsKind, provider: MediaWidgetProvider()) { entry in
            TransportPanel(entry: entry).widgetLanguage()
        }
        .configurationDisplayName("Playback controls")
        .description("Play, pause or skip tracks.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

#if os(iOS)
private struct LockTrackView: View {
    let entry: MediaWidgetEntry
    @Environment(\.widgetFamily) private var family
    var body: some View {
        Group {
            if family == .accessoryInline {
                Label { Text(verbatim: entry.title) } icon: { Image(systemName: "music.note") }
            } else {
                HStack {
                    Image(systemName: entry.playing ? "waveform" : "music.note")
                    WidgetTrack(entry: entry)
                }
            }
        }
        .privacySensitive()
        .containerBackground(.clear, for: .widget)
        .widgetURL(URL(string: "bitchord://open-player"))
    }
}

private struct LockTrackWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: MediaWidgetSnapshot.lockKind, provider: MediaWidgetProvider()) { entry in
            LockTrackView(entry: entry).widgetLanguage()
        }
        .configurationDisplayName("Current track")
        .description("Show the current track on the Lock Screen.")
        .supportedFamilies([.accessoryInline, .accessoryRectangular])
    }
}
#endif

@main
struct BitChordWidgetBundle: WidgetBundle {
    var body: some Widget {
        BitChordMediaWidget()
        CoverWidget()
        ControlsWidget()
        #if os(iOS)
        LockTrackWidget()
        #endif
        LiveLyricsWidget()
    }
}
