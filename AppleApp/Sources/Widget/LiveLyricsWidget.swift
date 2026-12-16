import ActivityKit
import SwiftUI
import UIKit
import WidgetKit

struct LiveLyricsWidget: Widget {
    private let link = URL(string: "bitchord://open-player?screen=lyrics")

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LiveLyricsAttributes.self) { context in
            let state = context.state
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 9) {
                    LyricsCover(state: state, side: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(state.title).font(.subheadline.weight(.semibold))
                        Text(state.artist).font(.caption).foregroundStyle(.white.opacity(0.75))
                    }
                    .lineLimit(1)
                    Spacer(minLength: 4)
                    LyricsSignal(playing: state.playing && !context.isStale)
                }
                LiveLines(state: state, stale: context.isStale)
                if let interval = state.progress, !context.isStale {
                    ProgressView(timerInterval: interval, countsDown: false)
                        .labelsHidden().tint(.white).frame(height: 4).clipped()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(.white)
            .background {
                if state.tint, let data = state.cover, let image = UIImage(data: data) {
                    GeometryReader { geometry in
                        Image(uiImage: image).resizable().scaledToFill()
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .blur(radius: 22).overlay(.black.opacity(0.6)).clipped()
                    }
                }
            }
            .activityBackgroundTint(Color(red: 0.07, green: 0.08, blue: 0.12))
            .activitySystemActionForegroundColor(.white)
            .widgetURL(link)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    LyricsCover(state: state, side: 32)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    LyricsSignal(playing: state.playing && !context.isStale)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(state.title).font(.subheadline.bold()).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    LiveLines(state: state, stale: context.isStale)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 6)
                }
            } compactLeading: {
                LyricsCover(state: state, side: 20)
            } compactTrailing: {
                LyricsSignal(playing: state.playing && !context.isStale)
            } minimal: {
                LyricsSignal(playing: state.playing && !context.isStale)
            }
            .widgetURL(link)
        }
    }
}

private struct LyricsSignal: View {
    let playing: Bool
    var body: some View {
        Image(systemName: playing ? "waveform" : "pause.fill")
            .foregroundStyle(.mint)
            .accessibilityLabel(playing ? "Playing" : "Paused")
    }
}

private struct LyricsCover: View {
    let state: LiveLyricsState
    let side: CGFloat
    var body: some View {
        Group {
            if let data = state.cover, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note").foregroundStyle(.mint)
            }
        }
        .frame(width: side, height: side)
        .clipShape(.rect(cornerRadius: side / 4))
        .accessibilityHidden(true)
    }
}

private struct LiveLines: View {
    let state: LiveLyricsState
    let stale: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if stale {
                Text("Open BitChord to refresh lyrics").font(.subheadline)
            } else {
                Text(state.line ?? (state.playing ? "♪" : "Paused"))
                    .font(.headline).lineLimit(2).minimumScaleFactor(0.8)
                if let translation = state.translation {
                    Text(translation).font(.subheadline).lineLimit(1).foregroundStyle(.mint)
                }
                if let next = state.next {
                    Text(next).font(.subheadline).lineLimit(1).foregroundStyle(.white.opacity(0.72))
                }
            }
        }
        .privacySensitive()
    }
}
