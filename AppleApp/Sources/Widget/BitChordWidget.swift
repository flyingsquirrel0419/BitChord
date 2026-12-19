import Foundation
import SwiftUI
import WidgetKit
import AppIntents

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
    private var artwork: some View {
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
            MediaWidgetView(entry: entry)
        }
        .configurationDisplayName("BitChord")
        .description("Now-playing state, transport controls, and a tap back into the player.")
        // systemSmall ~= upstream square, systemMedium ~= upstream wide (spec §9).
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct BitChordWidgetBundle: WidgetBundle {
    var body: some Widget {
        BitChordMediaWidget()
        LiveLyricsWidget()
    }
}
