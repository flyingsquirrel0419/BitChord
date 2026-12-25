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
                                canPrevious: value.canPrevious, artwork: value.artwork, hasSession: true)
    }
}

struct MediaWidgetView: View {
    var entry: MediaWidgetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        content
            .widgetURL(URL(string: "bitchord://open-player"))
            .containerBackground(.fill.tertiary, for: .widget)
    }

    @ViewBuilder
    private var content: some View {
        if entry.hasSession {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    artwork
                        .frame(width: 56, height: 56)
                        .clipShape(.rect(cornerRadius: 9, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.title)
                            .font(.callout.weight(.semibold))
                            .lineLimit(1)
                        Text(entry.artist)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        HStack(spacing: 6) {
                            Image(systemName: entry.playing ? "pause.fill" : "play.fill")
                                .font(.system(size: 10, weight: .bold))
                            Text(entry.playing ? LocalizedStringKey("Playing") : LocalizedStringKey("Ready to play"))
                                .font(.caption2.weight(.medium))
                        }
                        .foregroundStyle(entry.playing ? Color.accentColor : .secondary)
                    }
                    Spacer(minLength: 0)
                }
                if family != .systemSmall {
                    HStack(spacing: 16) {
                        Button(intent: WidgetTransportIntent(command: "previous")) {
                            Image(systemName: "backward.fill").accessibilityLabel(Text("Previous"))
                        }
                        .disabled(!entry.canPrevious)
                        Button(intent: WidgetTransportIntent(command: "toggle")) {
                            Image(systemName: entry.playing ? "pause.fill" : "play.fill")
                                .accessibilityLabel(entry.playing ? Text("Pause") : Text("Play"))
                        }
                        Button(intent: WidgetTransportIntent(command: "next")) {
                            Image(systemName: "forward.fill").accessibilityLabel(Text("Next"))
                        }
                        .disabled(!entry.canNext)
                        Spacer(minLength: 0)
                    }
                    .font(.title3)
                    .tint(.primary)
                }
            }
            .padding(4)
        } else {
            VStack(spacing: 6) {
                Image(systemName: "music.note")
                    .foregroundStyle(.secondary)
                Text(entry.title).font(.callout.weight(.semibold))
                Text(LocalizedStringKey(entry.artist)).font(.caption).foregroundStyle(.secondary)
                if entry.canNext {
                    HStack {
                        Button(intent: WidgetTransportIntent(command: "previous")) { Image(systemName: "backward.fill").accessibilityLabel(Text("Previous")) }
                        Button(intent: WidgetTransportIntent(command: "toggle")) { Image(systemName: "playpause.fill").accessibilityLabel(Text("Play or pause")) }
                        Button(intent: WidgetTransportIntent(command: "next")) { Image(systemName: "forward.fill").accessibilityLabel(Text("Next")) }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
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
        // systemSmall ~= upstream square, systemMedium ~= upstream wide (spec §9).
        .supportedFamilies([.systemSmall, .systemMedium])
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
                WidgetTrack(entry: entry).padding(14)
                    .foregroundStyle(.white)
                    .background(LinearGradient(colors: [.clear, .black.opacity(0.92)], startPoint: .top, endPoint: .bottom))
            }
            .background {
                GeometryReader { geo in
                    MediaWidgetView(entry: entry).artwork
                        .frame(width: geo.size.width, height: geo.size.height).clipped()
                }
            }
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

private struct TransportPanel: View {
    let entry: MediaWidgetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if family == .systemMedium {
                    MediaWidgetView(entry: entry).artwork.frame(width: 48, height: 48).clipShape(.rect(cornerRadius: 10))
                }
                WidgetTrack(entry: entry)
            }
            HStack(spacing: 0) {
                control("previous", icon: "backward.fill", label: "Previous").disabled(!entry.canPrevious)
                control("toggle", icon: entry.hasSession ? (entry.playing ? "pause.fill" : "play.fill") : "playpause.fill",
                        label: "Play or pause")
                    .disabled(!entry.hasSession && !entry.canNext)
                control("next", icon: "forward.fill", label: "Next").disabled(!entry.canNext)
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(.white)
        .containerBackground(for: .widget) {
            LinearGradient(colors: [Color(red: 0.11, green: 0.11, blue: 0.25), Color(red: 0.21, green: 0.25, blue: 0.44)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .widgetURL(URL(string: "bitchord://open-player"))
    }

    private func control(_ command: String, icon: String, label: LocalizedStringKey) -> some View {
        Button(intent: WidgetTransportIntent(command: command)) {
            Image(systemName: icon).font(.headline)
                .frame(maxWidth: .infinity, minHeight: 42)
                .background(.white.opacity(command == "toggle" ? 0.24 : 0), in: Capsule())
                .contentShape(Rectangle())
        }.accessibilityLabel(Text(label))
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
